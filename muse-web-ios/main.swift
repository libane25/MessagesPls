import UIKit
import AVFoundation
import UserNotifications
import WebKit
import ObjectiveC

// Muse native shell v1.4.0 — anti-hang smooth native chrome around muse.ai.
// Native: solid fixed tab bar, haptics, splash, menu/share sheets,
// keyboard-aware layout, real file downloads
// (blob:/data:/download-attribute/attachment links -> Files + share sheet).
// Web content stays muse.ai. WKDownload needs iOS 14.5+ SDK; this builds
// with the iOS 14.4 SDK, so downloads run through URLSession + cookies.

private let bg = UIColor(red: 0.04, green: 0.04, blue: 0.06, alpha: 1)
private let accent = UIColor(red: 0.55, green: 0.70, blue: 1.0, alpha: 1)

final class TabButton: UIButton {
    let key: String
    private var iconView: UIImageView!
    private var labelView: UILabel!
    private let pill = UIView()
    init(key: String, title: String, symbol: String) {
        self.key = key
        super.init(frame: .zero)
        tintColor = UIColor(white: 1, alpha: 0.55)
        translatesAutoresizingMaskIntoConstraints = false
        accessibilityLabel = title
        pill.backgroundColor = accent.withAlphaComponent(0.16)
        pill.layer.cornerRadius = 19
        pill.layer.cornerCurve = .continuous
        pill.alpha = 0
        pill.isUserInteractionEnabled = false
        pill.translatesAutoresizingMaskIntoConstraints = false
        addSubview(pill)
        let cfg = UIImage.SymbolConfiguration(pointSize: 19, weight: .semibold)
        let icon = UIImageView(image: UIImage(systemName: symbol, withConfiguration: cfg))
        icon.contentMode = .scaleAspectFit
        icon.tintColor = UIColor(white: 1, alpha: 0.55)
        icon.isUserInteractionEnabled = false
        let label = UILabel()
        label.text = title
        label.font = .systemFont(ofSize: 10, weight: .semibold)
        label.textColor = UIColor(white: 1, alpha: 0.55)
        label.textAlignment = .center
        label.isUserInteractionEnabled = false
        let stack = UIStackView(arrangedSubviews: [icon, label])
        stack.axis = .vertical
        stack.alignment = .center
        stack.spacing = 3
        stack.isUserInteractionEnabled = false
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            pill.topAnchor.constraint(equalTo: topAnchor, constant: 1),
            pill.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -1),
            pill.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 3),
            pill.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -3),
            stack.centerXAnchor.constraint(equalTo: centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: centerYAnchor),
            icon.heightAnchor.constraint(equalToConstant: 22),
            icon.widthAnchor.constraint(equalToConstant: 26)
        ])
        self.iconView = icon
        self.labelView = label
    }
    required init?(coder: NSCoder) { fatalError() }
    func setActive(_ on: Bool) {
        let c = on ? accent : UIColor(white: 1, alpha: 0.55)
        iconView.tintColor = c
        labelView.textColor = c
        accessibilityTraits = on ? [.button, .selected] : [.button]
        pill.alpha = on ? 1 : 0
    }
    override var isHighlighted: Bool {
        didSet {
            // Instant alpha only: no animation, no transform compositing.
            alpha = isHighlighted ? 0.55 : 1
        }
    }
}

/// WKUserContentController retains its handlers; route through a weak proxy.
final class WeakScriptHandler: NSObject, WKScriptMessageHandler {
    weak var target: WKScriptMessageHandler?
    init(_ target: WKScriptMessageHandler) { self.target = target }
    func userContentController(_ c: WKUserContentController, didReceive message: WKScriptMessage) {
        target?.userContentController(c, didReceive: message)
    }
}

final class ViewController: UIViewController, WKNavigationDelegate, WKUIDelegate,
                            WKScriptMessageHandler,
                            URLSessionDownloadDelegate {
    private var webView: WKWebView!
    private let progress = UIProgressView(progressViewStyle: .bar)
    private let home = URL(string: "https://muse.ai")!
    private var retryButton: UIButton?
    private var splash: UIView?
    private var tabBar: UIView!
    private var tabBarBottom: NSLayoutConstraint!
    private var webViewBottom: NSLayoutConstraint!
    private var keyboardHeight: CGFloat = 0
    private var tabs: [TabButton] = []
    private var lastSafeAreaBottom: CGFloat = -1
    private var tabHidden = false
    private let haptic = UIImpactFeedbackGenerator(style: .light)
    private var hasLoadedOnce = false
    private var loadStartedAt: Date?
    private var watchdog: Timer?
    private var pingFailures = 0
    private var lastReloadAt = Date.distantPast
    private var backgroundedAt: Date?
    private static let sharedProcessPool = WKProcessPool()
    private var liteSmooth: Bool {
        get { UserDefaults.standard.object(forKey: "liteSmooth") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "liteSmooth") }
    }
    private var lastDownloadProgress: Float = -1
    private var lastDownloadProgressAt: TimeInterval = 0
    private lazy var downloadSession: URLSession = {
        let cfg = URLSessionConfiguration.background(withIdentifier: "com.libane25.museweb.downloads")
        cfg.isDiscretionary = false
        cfg.sessionSendsLaunchEvents = true
        cfg.httpCookieAcceptPolicy = .always
        cfg.timeoutIntervalForRequest = 120
        return URLSession(configuration: cfg, delegate: self, delegateQueue: nil)
    }()
    private var downloadNames: [Int: String] = [:]   // taskIdentifier -> suggested name
    private struct BlobDownload { var handle: FileHandle; var url: URL; var name: String }
    private var blobDownloads: [String: BlobDownload] = [:]

    /// Extensions that are files to save, not pages to browse. Images/video/
    /// audio stay inline (tap-to-enlarge/play) unless they carry a download
    /// attribute or arrive as an attachment.
    static let downloadExtensions: Set<String> = [
        "zip", "deb", "ipa", "apk", "dmg", "pkg", "tar", "gz", "tgz", "bz2",
        "xz", "7z", "rar", "pdf", "doc", "docx", "xls", "xlsx", "ppt",
        "pptx", "csv", "txt", "md", "json", "epub", "ics", "vcf"
    ]
    static func isDownloadURL(_ url: URL) -> Bool {
        downloadExtensions.contains(url.pathExtension.lowercased())
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = bg

        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        config.processPool = ViewController.sharedProcessPool
        config.allowsInlineMediaPlayback = true
        // No autoplay: animated previews/videos only run after a tap,
        // which keeps scrolling/streaming frames for the chat itself.
        config.mediaTypesRequiringUserActionForPlayback = .all
        config.preferences.javaScriptCanOpenWindowsAutomatically = true
        config.defaultWebpagePreferences.allowsContentJavaScript = true
        config.applicationNameForUserAgent = "Version/17.0 Mobile/15E148 Safari/604.1"

        // Lite smooth CSS v2 (default ON, toggle in Menu): animations are
        // the main jank source in WKWebView, so page animation/transition
        // work is removed outright instead of shortened. Layout, composer
        // and buttons stay untouched; loading spinners become static.
        let giftCSS = """
        button[aria-label*="gift" i],a[aria-label*="gift" i],
        [role="button"][aria-label*="gift" i],
        button[aria-label*="referral" i],a[aria-label*="referral" i],
        button[aria-label*="invite" i],a[aria-label*="invite" i],
        button[title*="gift" i],a[title*="gift" i],
        button[aria-label*="gåva" i],button[aria-label*="bjud in" i],
        button[aria-label*="värva" i],
        [data-testid*="gift" i],[data-testid*="referral" i],
        a[href*="referral" i]{display:none!important}
        """
        let baseCSS = """
        *{-webkit-tap-highlight-color:transparent!important}
        ::-webkit-scrollbar{display:none!important;width:0!important;height:0!important}
        html{scrollbar-width:none!important;overscroll-behavior-y:none;
          -webkit-text-size-adjust:100%}
        """ + giftCSS
        let liteCSS = baseCSS + """
        *,*::before,*::after{
          animation:none!important;transition:none!important;
          -webkit-backdrop-filter:none!important;backdrop-filter:none!important;
          box-shadow:none!important;text-shadow:none!important;
          will-change:auto!important;scroll-behavior:auto!important;
          background-attachment:scroll!important}
        body *:not(img):not(svg):not(video):not(canvas){
          filter:none!important}
        /* No content-visibility: intrinsic-size guesses made long-chat
           scrolling jump/hang on iOS 17 WebKit. */
        /* One simple spinner survives so loading still reads as loading. */
        .animate-spin,[role="progressbar"]{
          animation:muse-spin 0.9s linear infinite!important}
        @keyframes muse-spin{to{transform:rotate(360deg)}}
        """
        func jsString(_ value: String) -> String {
            let data = try! JSONSerialization.data(withJSONObject: [value])
            return String(String(data: data, encoding: .utf8)!.dropFirst().dropLast())
        }
        let cssJS = """
        (function(){var lite=\(jsString(liteCSS));var base=\(jsString(baseCSS));
        function apply(on){var s=document.getElementById('muse-lite');
          if(!s){s=document.createElement('style');s.id='muse-lite';
            (document.documentElement||document).appendChild(s);}
          s.textContent=on?lite:base;}
        window.__museLite=apply;apply(\(liteSmooth ? "true" : "false"));})();
        """
        config.userContentController.addUserScript(
            WKUserScript(source: cssJS, injectionTime: .atDocumentStart, forMainFrameOnly: true))

        // Download interception. WKWebView silently drops downloads on its
        // own: blob:/data: links, <a download>, and file links do nothing.
        // Catch those clicks and hand them to native code, which saves the
        // file and opens the share sheet (Save to Files / Filza / etc.).
        config.userContentController.add(WeakScriptHandler(self), name: "museDownload")
        let dlJS = """
        (function(){
          if (window.__museDL) return; window.__museDL = true;
          var EXT = /\\.(zip|deb|ipa|apk|dmg|pkg|tar|gz|tgz|bz2|xz|7z|rar|pdf|docx?|xlsx?|pptx?|csv|txt|md|json|epub|ics|vcf)(\\?|#|$)/i;
          function post(m){ try{ window.webkit.messageHandlers.museDownload.postMessage(m); }catch(e){} }
          window.__museDownloadBlob = function(url, name){
            fetch(url).then(function(r){ return r.blob(); }).then(function(blob){
              var id = 'b' + Date.now() + Math.random().toString(36).slice(2);
              post({kind:'blob-start', id:id, name:name||'download', type:blob.type||''});
              var CH = 256*1024, off = 0;
              function step(){
                if (off >= blob.size){ post({kind:'blob-end', id:id}); return; }
                var slice = blob.slice(off, off+CH); off += CH;
                var fr = new FileReader();
                fr.onload = function(){
                  var s = String(fr.result||'');
                  post({kind:'blob-chunk', id:id, data:s.slice(s.indexOf(',')+1)});
                  step();
                };
                fr.onerror = function(){ post({kind:'blob-error', id:id}); };
                fr.readAsDataURL(slice);
              }
              step();
            }).catch(function(){ post({kind:'blob-error', id:'', name:name||''}); });
          };
          var __mp=false;document.addEventListener('play', function(){ if(!__mp){__mp=true;post({kind:'media-play'});} }, {capture:true,passive:true});
          document.addEventListener('pause', function(){ if(__mp && !document.querySelector('video:not([paused]),audio:not([paused])')){__mp=false;post({kind:'media-pause'});} }, {capture:true,passive:true});
          document.addEventListener('click', function(e){
            var a = e.target && e.target.closest ? e.target.closest('a[href]') : null;
            if (!a) return;
            var href = a.href || '';
            var isBlob = href.indexOf('blob:') === 0 || href.indexOf('data:') === 0;
            if (!isBlob && !a.hasAttribute('download') && !EXT.test(href)) return;
            e.preventDefault(); e.stopPropagation();
            var name = a.getAttribute('download') || '';
            if (isBlob){ window.__museDownloadBlob(href, name); }
            else { post({kind:'url', url:href, name:name}); }
          }, true);
        })();
        """
        config.userContentController.addUserScript(
            WKUserScript(source: dlJS, injectionTime: .atDocumentStart, forMainFrameOnly: false))

        webView = WKWebView(frame: .zero, configuration: config)
        webView.translatesAutoresizingMaskIntoConstraints = false
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.allowsBackForwardNavigationGestures = true
        webView.allowsLinkPreview = false
        webView.isOpaque = true
        webView.backgroundColor = bg
        webView.scrollView.isOpaque = true
        webView.scrollView.backgroundColor = bg
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        webView.scrollView.decelerationRate = .normal
        webView.scrollView.showsVerticalScrollIndicator = false
        webView.scrollView.showsHorizontalScrollIndicator = false
        // No scroll delegate: fixed tab bar, zero per-scroll native callbacks.
        webView.scrollView.keyboardDismissMode = .interactive
        webView.scrollView.alwaysBounceVertical = false
        webView.scrollView.bouncesZoom = false
        webView.scrollView.minimumZoomScale = 1
        webView.scrollView.maximumZoomScale = 1
        webView.customUserAgent = "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1"
        view.addSubview(webView)

        // No pull-to-refresh: it fights chat scroll-to-top and adds scroll
        // cost. Menu > Reload and the retry button cover recovery.

        buildTabBar()

        // The web view's bottom is managed explicitly (see updateWebViewBottom).
        // Anchoring it to the tab bar was the keyboard bug: hiding the tab bar
        // for the keyboard stretched the web view down behind the keyboard, so
        // muse.ai's composer sat under the keyboard/accessory bar and the
        // typed text was invisible.
        webViewBottom = webView.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -100)
        NSLayoutConstraint.activate([
            webView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor), // below status bar: no header/gift under time+battery
            webView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            webView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            webViewBottom
        ])
        removeKeyboardAccessoryBar()

        progress.translatesAutoresizingMaskIntoConstraints = false
        progress.progressTintColor = accent
        progress.trackTintColor = .clear
        progress.alpha = 0
        view.addSubview(progress)
        NSLayoutConstraint.activate([
            progress.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            progress.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            progress.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            progress.heightAnchor.constraint(equalToConstant: 2.5)
        ])

        // No estimatedProgress KVO: it fires constantly during streaming
        // loads. The bar is download-only now, updated throttled below.

        buildSplash()

        NotificationCenter.default.addObserver(self, selector: #selector(keyboardWillChangeFrame(_:)),
            name: UIResponder.keyboardWillChangeFrameNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(keyboardWillHide(_:)),
            name: UIResponder.keyboardWillHideNotification, object: nil)

        NotificationCenter.default.addObserver(self, selector: #selector(appDidBackground),
            name: UIApplication.didEnterBackgroundNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(appWillForeground),
            name: UIApplication.willEnterForegroundNotification, object: nil)
        startWatchdog()
        var start = home
        if let saved = UserDefaults.standard.string(forKey: "lastURL"),
           let u = URL(string: saved), u.host?.hasSuffix("muse.ai") == true {
            start = u
        }
        loadStartedAt = Date()
        webView.load(URLRequest(url: start, cachePolicy: .useProtocolCachePolicy, timeoutInterval: 45))
    }

    override var preferredStatusBarStyle: UIStatusBarStyle { .lightContent }

    // MARK: Native tab bar (solid pill — no blur/shadow, cheaper to composite)
    private func buildTabBar() {
        tabBar = UIView()
        tabBar.isOpaque = true
        tabBar.backgroundColor = UIColor(red: 0.09, green: 0.09, blue: 0.12, alpha: 1)
        tabBar.translatesAutoresizingMaskIntoConstraints = false
        tabBar.layer.cornerRadius = 26
        tabBar.layer.cornerCurve = .continuous
        tabBar.clipsToBounds = true
        view.addSubview(tabBar)

        let defs: [(String, String, String)] = [
            ("home", "Chat", "bubble.left.and.bubble.right.fill"),
            ("search", "Search", "magnifyingglass"),
            ("feed", "Feed", "newspaper.fill"),
            ("library", "Library", "square.grid.2x2.fill"),
            ("menu", "Menu", "ellipsis.circle.fill")
        ]
        let stack = UIStackView()
        stack.axis = .horizontal
        stack.distribution = .fillEqually
        stack.translatesAutoresizingMaskIntoConstraints = false
        tabBar.addSubview(stack)
        for (key, title, symbol) in defs {
            let b = TabButton(key: key, title: title, symbol: symbol)
            b.addTarget(self, action: #selector(tabTapped(_:)), for: .touchUpInside)
            tabs.append(b)
            stack.addArrangedSubview(b)
        }
        tabs.first?.setActive(true)

        tabBarBottom = tabBar.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -6)
        NSLayoutConstraint.activate([
            tabBar.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 14),
            tabBar.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -14),
            tabBar.heightAnchor.constraint(equalToConstant: 54),
            tabBarBottom,
            stack.topAnchor.constraint(equalTo: tabBar.topAnchor, constant: 4),
            stack.bottomAnchor.constraint(equalTo: tabBar.bottomAnchor, constant: -4),
            stack.leadingAnchor.constraint(equalTo: tabBar.leadingAnchor, constant: 8),
            stack.trailingAnchor.constraint(equalTo: tabBar.trailingAnchor, constant: -8)
        ])
    }

    /// Keep the web view (and muse.ai's bottom composer) fully above
    /// whatever occupies the bottom of the screen: the keyboard when it is
    /// up, otherwise the fixed tab bar.
    private func updateWebViewBottom() {
        guard webViewBottom != nil else { return }
        if keyboardHeight > 0 {
            webViewBottom.constant = -keyboardHeight
        } else if tabHidden {
            webViewBottom.constant = -view.safeAreaInsets.bottom
        } else {
            // tab bar height 54 + 6 gap to safe area + 8 gap to web view
            webViewBottom.constant = -(54 + 6 + 8 + view.safeAreaInsets.bottom)
        }
    }

    override func viewWillTransition(to size: CGSize,
                                     with coordinator: UIViewControllerTransitionCoordinator) {
        super.viewWillTransition(to: size, with: coordinator)
        coordinator.animate(alongsideTransition: { _ in self.updateWebViewBottom() })
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        // Only recompute when the safe area actually changes (first layout,
        // rotation) — not on every layout pass.
        let bottom = view.safeAreaInsets.bottom
        if keyboardHeight == 0 && bottom != lastSafeAreaBottom {
            lastSafeAreaBottom = bottom
            updateWebViewBottom()
        }
    }

    /// WKWebView adds a form-navigation accessory bar (‹ › Done) above the
    /// keyboard. In a chat composer it only wastes height and covered the
    /// text field. Swap the internal content view to a subclass whose
    /// inputAccessoryView is nil (the standard no-accessory technique).
    private func removeKeyboardAccessoryBar() {
        guard let content = webView.scrollView.subviews.first(where: {
            String(describing: type(of: $0)).hasPrefix("WKContent")
        }) else { return }
        let currentName = String(describing: type(of: content))
        if currentName.hasSuffix("_NoInputAccessoryView") { return }
        let newClassName = currentName + "_NoInputAccessoryView"
        var newClass: AnyClass? = NSClassFromString(newClassName)
        if newClass == nil {
            newClass = objc_allocateClassPair(object_getClass(content), newClassName, 0)
            if let cls = newClass,
               let method = class_getInstanceMethod(
                   UIResponder.self, #selector(getter: UIResponder.inputAccessoryView)) {
                class_addMethod(cls, #selector(getter: UIResponder.inputAccessoryView),
                                method_getImplementation(method),
                                method_getTypeEncoding(method))
                objc_registerClassPair(cls)
            }
        }
        if let cls = newClass { object_setClass(content, cls) }
    }

    @objc private func tabTapped(_ sender: TabButton) {
        haptic.impactOccurred()
        if sender.key == "menu" { showMenu(); return }
        tabs.forEach { $0.setActive($0 === sender) }
        switch sender.key {
        case "home":
            clickInPage(keywords: ["chat", "chats", "home"]) { [weak self] ok in
                if !ok, let self = self { self.webView.load(URLRequest(url: self.home)) }
            }
        case "search":
            clickInPage(keywords: ["search"]) { [weak self] ok in
                if !ok { self?.focusSearchInput() }
            }
        case "feed":
            clickInPage(keywords: ["feed"]) { [weak self] ok in
                if !ok { self?.toast("Feed not found on this page") }
            }
        case "library":
            clickInPage(keywords: ["library", "spaces"]) { [weak self] ok in
                if !ok { self?.toast("Library not found on this page") }
            }
        default: break
        }
    }

    /// Click a visible in-page control whose label matches — adapts to muse.ai's own UI.
    private func clickInPage(keywords: [String], completion: @escaping (Bool) -> Void) {
        let list = keywords.map { "'\($0)'" }.joined(separator: ",")
        // textContent only (innerText forces layout) and the rect check
        // runs only after a label match — tab taps stay cheap in long chats.
        let js = """
        (function(){var ks=[\(list)];
        var els=document.querySelectorAll('a,button,[role="button"],[role="tab"]');
        for(var i=0;i<els.length && i<400;i++){var e=els[i];
          var t=((e.getAttribute('aria-label')||'')+' '+(e.textContent||''))
            .trim().toLowerCase().slice(0,48);
          for(var j=0;j<ks.length;j++){
            if(t===ks[j]||t.indexOf(ks[j])===0){
              var r=e.getBoundingClientRect();
              if(r.width>=8&&r.height>=8){ e.click(); return true; }
            }
          }
        } return false;})()
        """
        webView.evaluateJavaScript(js) { result, _ in
            completion((result as? Bool) == true)
        }
    }

    private func focusSearchInput() {
        let js = """
        (function(){var i=document.querySelector('input[type="search"],input[placeholder*="earch" i]');
        if(i){i.focus();return true;} return false;})()
        """
        webView.evaluateJavaScript(js) { [weak self] result, _ in
            if (result as? Bool) != true { self?.toast("Search not found on this page") }
        }
    }

    // MARK: Native menu / share
    private func showMenu() {
        let sheet = UIAlertController(title: "Muse", message: "v1.4.0", preferredStyle: .actionSheet)
        sheet.addAction(UIAlertAction(title: "New chat", style: .default) { [weak self] _ in
            guard let self = self else { return }
            self.clickInPage(keywords: ["new chat", "new"]) { ok in
                if !ok { self.webView.load(URLRequest(url: self.home)) }
            }
        })
        if webView.canGoBack {
            sheet.addAction(UIAlertAction(title: "Back", style: .default) { [weak self] _ in
                self?.webView.goBack()
            })
        }
        if webView.canGoForward {
            sheet.addAction(UIAlertAction(title: "Forward", style: .default) { [weak self] _ in
                self?.webView.goForward()
            })
        }
        sheet.addAction(UIAlertAction(title: "Reload", style: .default) { [weak self] _ in
            self?.webView.reload()
        })
        sheet.addAction(UIAlertAction(title: "Share page", style: .default) { [weak self] _ in
            guard let self = self, let url = self.webView.url else { return }
            let vc = UIActivityViewController(activityItems: [url], applicationActivities: nil)
            vc.popoverPresentationController?.sourceView = self.view
            self.present(vc, animated: true)
        })
        sheet.addAction(UIAlertAction(title: "Open in Safari", style: .default) { [weak self] _ in
            if let url = self?.webView.url { UIApplication.shared.open(url) }
        })
        sheet.addAction(UIAlertAction(title: "My downloads", style: .default) { [weak self] _ in
            guard let self = self else { return }
            let fm = FileManager.default
            let files = ((try? fm.contentsOfDirectory(
                at: self.downloadsDir(), includingPropertiesForKeys: [.contentModificationDateKey],
                options: [.skipsHiddenFiles])) ?? [])
                .sorted {
                    let a = (try? $0.resourceValues(forKeys: [.contentModificationDateKey]))?
                        .contentModificationDate ?? .distantPast
                    let b = (try? $1.resourceValues(forKeys: [.contentModificationDateKey]))?
                        .contentModificationDate ?? .distantPast
                    return a > b
                }
            if files.isEmpty { self.toast("No downloads yet"); return }
            let list = UIAlertController(title: "Downloads", message: nil,
                                         preferredStyle: .actionSheet)
            for f in files.prefix(8) {
                list.addAction(UIAlertAction(title: f.lastPathComponent, style: .default) { [weak self] _ in
                    self?.presentDownloadedFile(f)
                })
            }
            list.addAction(UIAlertAction(title: "Cancel", style: .cancel))
            list.popoverPresentationController?.sourceView = self.view
            self.present(list, animated: true)
        })
        sheet.addAction(UIAlertAction(
            title: "Lite smooth mode: \(liteSmooth ? "On" : "Off")",
            style: .default) { [weak self] _ in
            guard let self = self else { return }
            self.liteSmooth.toggle()
            self.webView.evaluateJavaScript(
                "window.__museLite && window.__museLite(\(self.liteSmooth))",
                completionHandler: nil)
            self.toast("Lite smooth \(self.liteSmooth ? "on" : "off")")
        })
        sheet.addAction(UIAlertAction(title: "Clear cache (keeps login)", style: .destructive) { [weak self] _ in
            let types: Set<String> = [WKWebsiteDataTypeDiskCache, WKWebsiteDataTypeMemoryCache,
                                      WKWebsiteDataTypeOfflineWebApplicationCache]
            WKWebsiteDataStore.default().removeData(ofTypes: types, modifiedSince: .distantPast) {
                self?.webView.reload()
                self?.toast("Cache cleared")
            }
        })
        sheet.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        sheet.popoverPresentationController?.sourceView = view
        sheet.popoverPresentationController?.sourceRect = CGRect(
            x: view.bounds.width - 60, y: view.bounds.height - 80, width: 40, height: 40)
        present(sheet, animated: true)
    }

    private var currentToast: UILabel?
    private func toast(_ text: String) {
        currentToast?.removeFromSuperview()
        let label = UILabel()
        currentToast = label
        label.numberOfLines = 2
        label.text = text
        label.font = .systemFont(ofSize: 14, weight: .semibold)
        label.textColor = .white
        label.textAlignment = .center
        label.backgroundColor = UIColor(white: 0.12, alpha: 0.92)
        label.layer.cornerRadius = 16
        label.layer.cornerCurve = .continuous
        label.clipsToBounds = true
        label.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(label)
        NSLayoutConstraint.activate([
            label.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            label.bottomAnchor.constraint(equalTo: webView.bottomAnchor, constant: -14),
            label.heightAnchor.constraint(greaterThanOrEqualToConstant: 36),
            label.widthAnchor.constraint(greaterThanOrEqualToConstant: 200),
            label.widthAnchor.constraint(lessThanOrEqualTo: view.widthAnchor, constant: -48)
        ])
        label.alpha = 1
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.2) { [weak self, weak label] in
            guard let label = label, self?.currentToast === label else { return }
            label.removeFromSuperview()
            if self?.currentToast === label { self?.currentToast = nil }
        }
    }

    // MARK: Downloads
    private func downloadsDir() -> URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: docs, withIntermediateDirectories: true)
        return docs
    }

    private func uniqueFileURL(name rawName: String) -> URL {
        var name = rawName.removingPercentEncoding ?? rawName
        name = name.components(separatedBy: CharacterSet(charactersIn: "/\\:")).joined(separator: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if name.isEmpty || name == "." || name == ".." { name = "download" }
        let dir = downloadsDir()
        var candidate = dir.appendingPathComponent(name)
        if !FileManager.default.fileExists(atPath: candidate.path) { return candidate }
        let ext = candidate.pathExtension
        let base = ext.isEmpty ? name : String(name.dropLast(ext.count + 1))
        var i = 2
        while FileManager.default.fileExists(atPath: candidate.path) {
            candidate = dir.appendingPathComponent(
                ext.isEmpty ? "\(base) \(i)" : "\(base) \(i).\(ext)")
            i += 1
        }
        return candidate
    }

    private func presentDownloadedFile(_ url: URL) {
        if UIApplication.shared.applicationState != .active {
            let content = UNMutableNotificationContent()
            content.title = "Download complete"
            content.body = url.lastPathComponent
            content.sound = .default
            UNUserNotificationCenter.current().add(
                UNNotificationRequest(identifier: UUID().uuidString,
                                      content: content, trigger: nil))
            return
        }
        toast("Downloaded \(url.lastPathComponent)")
        haptic.impactOccurred()
        let vc = UIActivityViewController(activityItems: [url], applicationActivities: nil)
        vc.popoverPresentationController?.sourceView = view
        vc.popoverPresentationController?.sourceRect = CGRect(
            x: view.bounds.width / 2, y: view.bounds.height - 90, width: 40, height: 40)
        // Don't stack on another sheet (menu/share already up).
        if presentedViewController == nil { present(vc, animated: true) }
    }

    /// Download with the web view's cookies so signed-in file links work.
    private func requestNotificationPermission() {
        UNUserNotificationCenter.current()
            .requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    private func startDownload(url: URL, suggestedName: String) {
        requestNotificationPermission()
        let name = suggestedName.isEmpty
            ? (url.lastPathComponent.isEmpty ? "download" : url.lastPathComponent)
            : suggestedName
        toast("Downloading \(name)…")
        progress.alpha = 1
        progress.setProgress(0.02, animated: false)
        webView.configuration.websiteDataStore.httpCookieStore.getAllCookies { [weak self] cookies in
            guard let self = self else { return }
            var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData,
                                 timeoutInterval: 120)
            req.setValue(self.webView.customUserAgent, forHTTPHeaderField: "User-Agent")
            if let ref = self.webView.url?.absoluteString {
                req.setValue(ref, forHTTPHeaderField: "Referer")
            }
            let host = url.host?.lowercased() ?? ""
            let matching = cookies.filter { c in
                let d = c.domain.lowercased().hasPrefix(".")
                    ? String(c.domain.lowercased().dropFirst()) : c.domain.lowercased()
                return host == d || host.hasSuffix("." + d)
            }
            if !matching.isEmpty {
                let header = matching.map { "\($0.name)=\($0.value)" }.joined(separator: "; ")
                req.setValue(header, forHTTPHeaderField: "Cookie")
            }
            let task = self.downloadSession.downloadTask(with: req)
            self.downloadNames[task.taskIdentifier] = name
            task.resume()
        }
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                    didWriteData bytesWritten: Int64, totalBytesWritten: Int64,
                    totalBytesExpectedToWrite: Int64) {
        guard totalBytesExpectedToWrite > 0 else { return }
        let p = Float(totalBytesWritten) / Float(totalBytesExpectedToWrite)
        let now = Date().timeIntervalSince1970
        // Throttle: at most ~4 updates/sec and only on visible change.
        guard p >= 0.99 || (now - lastDownloadProgressAt > 0.25
              && abs(p - lastDownloadProgress) > 0.01) else { return }
        lastDownloadProgress = p; lastDownloadProgressAt = now
        DispatchQueue.main.async { [weak self] in
            self?.progress.alpha = 1
            self?.progress.setProgress(max(0.02, p), animated: false)
        }
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                    didFinishDownloadingTo location: URL) {
        // `location` is deleted when this returns — move it synchronously.
        let suggested = downloadNames.removeValue(forKey: downloadTask.taskIdentifier) ?? ""
        if let http = downloadTask.response as? HTTPURLResponse, http.statusCode >= 400 {
            DispatchQueue.main.async { [weak self] in
                self?.progress.alpha = 0
                self?.toast("Download failed (\(http.statusCode))")
            }
            return
        }
        var name = suggested
        if name.isEmpty || !name.contains(".") {
            if let server = downloadTask.response?.suggestedFilename, !server.isEmpty {
                name = server
            }
        }
        let dest = uniqueFileURL(name: name.isEmpty ? "download" : name)
        do {
            try FileManager.default.moveItem(at: location, to: dest)
        } catch {
            DispatchQueue.main.async { [weak self] in
                self?.progress.alpha = 0
                self?.toast("Download failed — could not save file")
            }
            return
        }
        DispatchQueue.main.async { [weak self] in
            self?.progress.alpha = 0
            self?.presentDownloadedFile(dest)
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        downloadNames.removeValue(forKey: task.taskIdentifier)
        guard let error = error else { return }
        if (error as NSError).code == NSURLErrorCancelled { return }
        DispatchQueue.main.async { [weak self] in
            self?.progress.alpha = 0
            self?.toast("Download failed — check connection")
        }
    }

    // blob:/data: payloads arrive chunked (base64) from the injected script.
    func userContentController(_ c: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let body = message.body as? [String: Any],
              let kind = body["kind"] as? String else { return }
        switch kind {
        case "media-play":
            // Background audio only while media actually plays (no drain).
            try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
            try? AVAudioSession.sharedInstance().setActive(true)
        case "media-pause":
            try? AVAudioSession.sharedInstance()
                .setActive(false, options: .notifyOthersOnDeactivation)
        case "url":
            if let s = body["url"] as? String, let url = URL(string: s) {
                startDownload(url: url, suggestedName: body["name"] as? String ?? "")
            }
        case "blob-start":
            guard let id = body["id"] as? String else { return }
            var name = body["name"] as? String ?? ""
            if name.isEmpty { name = "download" }
            if !name.contains(".") {
                let type = body["type"] as? String ?? ""
                let exts = ["application/pdf": "pdf", "image/png": "png",
                            "image/jpeg": "jpg", "image/gif": "gif",
                            "video/mp4": "mp4", "audio/mpeg": "mp3",
                            "application/zip": "zip", "text/plain": "txt",
                            "text/csv": "csv", "application/json": "json"]
                if let ext = exts[type] { name += "." + ext }
            }
            let dest = uniqueFileURL(name: name)
            FileManager.default.createFile(atPath: dest.path, contents: nil)
            if let handle = try? FileHandle(forWritingTo: dest) {
                blobDownloads[id] = BlobDownload(handle: handle, url: dest, name: name)
                toast("Downloading \(name)…")
                progress.alpha = 1
                progress.setProgress(0.02, animated: false)
            }
        case "blob-chunk":
            guard let id = body["id"] as? String,
                  let dl = blobDownloads[id],
                  let b64 = body["data"] as? String,
                  let data = Data(base64Encoded: b64) else { return }
            dl.handle.write(data)
        case "blob-end":
            guard let id = body["id"] as? String,
                  let dl = blobDownloads.removeValue(forKey: id) else { return }
            try? dl.handle.close()
            progress.alpha = 0
            presentDownloadedFile(dl.url)
        case "blob-error":
            if let id = body["id"] as? String,
               let dl = blobDownloads.removeValue(forKey: id) {
                try? dl.handle.close()
                try? FileManager.default.removeItem(at: dl.url)
            }
            progress.alpha = 0
            toast("Download failed")
        default:
            break
        }
    }

    // MARK: Splash
    private func buildSplash() {
        let s = UIView()
        s.backgroundColor = bg
        s.translatesAutoresizingMaskIntoConstraints = false
        let badge = UIView()
        badge.backgroundColor = accent.withAlphaComponent(0.16)
        badge.layer.cornerRadius = 30
        badge.layer.cornerCurve = .continuous
        badge.layer.borderWidth = 0.5
        badge.layer.borderColor = accent.withAlphaComponent(0.35).cgColor
        badge.translatesAutoresizingMaskIntoConstraints = false
        s.addSubview(badge)
        let m = UILabel()
        m.text = "M"
        m.font = .systemFont(ofSize: 56, weight: .bold)
        m.textColor = accent
        m.textAlignment = .center
        m.translatesAutoresizingMaskIntoConstraints = false
        s.addSubview(m)
        view.addSubview(s)
        NSLayoutConstraint.activate([
            s.topAnchor.constraint(equalTo: view.topAnchor),
            s.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            s.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            s.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            m.centerXAnchor.constraint(equalTo: s.centerXAnchor),
            m.centerYAnchor.constraint(equalTo: s.centerYAnchor),
            badge.centerXAnchor.constraint(equalTo: s.centerXAnchor),
            badge.centerYAnchor.constraint(equalTo: s.centerYAnchor),
            badge.widthAnchor.constraint(equalToConstant: 104),
            badge.heightAnchor.constraint(equalToConstant: 104)
        ])
        splash = s
    }

    private func dismissSplash() {
        guard let s = splash else { return }
        splash = nil
        s.removeFromSuperview()   // instant: no fade competing with first paint
    }

    // MARK: Keyboard / scroll
    @objc private func keyboardWillChangeFrame(_ note: Notification) {
        guard let frame = note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect
        else { return }
        let local = view.convert(frame, from: nil)
        let overlap = max(0, view.bounds.height - local.minY)
        // A frame parked below the screen means the keyboard is going away;
        // keyboardWillHide handles restoring the tab bar.
        guard overlap > 0 else { return }
        keyboardHeight = overlap
        if !tabHidden {
            tabHidden = true
            tabBarBottom.constant = 90
        }
        updateWebViewBottom()
        animateWithKeyboard(note)
    }

    @objc private func keyboardWillHide(_ note: Notification) {
        keyboardHeight = 0
        tabHidden = false
        tabBarBottom.constant = -6
        updateWebViewBottom()
        animateWithKeyboard(note)
    }

    private func animateWithKeyboard(_ note: Notification) {
        // Instant resize: animating WKWebView bounds reflows the page every
        // frame and made keyboard open/close stutter. Keyboard slides over
        // an already-sized web view; composer stays visible.
        view.layoutIfNeeded()
    }

    // MARK: Hang watchdog
    private func startWatchdog() {
        watchdog?.invalidate()
        watchdog = Timer.scheduledTimer(withTimeInterval: 10, repeats: true) { [weak self] _ in
            self?.watchdogTick()
        }
    }
    @objc private func appDidBackground() { backgroundedAt = Date() }
    @objc private func appWillForeground() {
        // Long background = WebContent process often suspended/killed.
        if let b = backgroundedAt, Date().timeIntervalSince(b) > 300 {
            pingWebView(reloadOnFail: true)
        }
        backgroundedAt = nil
    }
    private func watchdogTick() {
        guard UIApplication.shared.applicationState == .active else { return }
        if webView.isLoading, let t = loadStartedAt,
           Date().timeIntervalSince(t) > 35,
           Date().timeIntervalSince(lastReloadAt) > 60 {
            lastReloadAt = Date(); loadStartedAt = Date()
            webView.stopLoading(); webView.reload()
            return
        }
        if hasLoadedOnce && !webView.isLoading { pingWebView(reloadOnFail: false) }
    }
    private func pingWebView(reloadOnFail: Bool) {
        var answered = false
        webView.evaluateJavaScript("1") { [weak self] _, _ in
            answered = true; self?.pingFailures = 0
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) { [weak self] in
            guard let self = self, !answered else { return }
            self.pingFailures += 1
            if (reloadOnFail || self.pingFailures >= 2),
               Date().timeIntervalSince(self.lastReloadAt) > 60 {
                self.lastReloadAt = Date(); self.pingFailures = 0
                self.loadStartedAt = Date()
                self.webView.reload()
                self.toast("Recovered frozen page")
            }
        }
    }
    override func didReceiveMemoryWarning() {
        super.didReceiveMemoryWarning()
        // Shed caches before WebContent gets jetsam-killed; login/cookies kept.
        WKWebsiteDataStore.default().removeData(
            ofTypes: [WKWebsiteDataTypeMemoryCache], modifiedSince: .distantPast) {}
    }

    private func showRetry() {
        retryButton?.removeFromSuperview()
        let b = UIButton(type: .system)
        b.setTitle("No connection — tap to retry", for: .normal)
        b.setTitleColor(.white, for: .normal)
        b.titleLabel?.font = .systemFont(ofSize: 17, weight: .semibold)
        b.backgroundColor = UIColor(white: 1, alpha: 0.12)
        b.layer.cornerRadius = 14
        b.layer.cornerCurve = .continuous
        b.translatesAutoresizingMaskIntoConstraints = false
        b.addTarget(self, action: #selector(retry), for: .touchUpInside)
        view.addSubview(b)
        view.bringSubviewToFront(b)   // never buried under splash/tab bar
        NSLayoutConstraint.activate([
            b.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            b.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            b.widthAnchor.constraint(equalToConstant: 280),
            b.heightAnchor.constraint(equalToConstant: 52)
        ])
        retryButton = b
    }

    @objc private func retry() {
        haptic.impactOccurred()
        retryButton?.removeFromSuperview(); retryButton = nil
        // webView.url can be set even when nothing ever loaded — reload()
        // would then do nothing. Load explicitly until first success.
        if hasLoadedOnce, webView.url != nil {
            webView.reload()
        } else if let saved = UserDefaults.standard.string(forKey: "lastURL"),
                  let u = URL(string: saved) {
            webView.load(URLRequest(url: u, cachePolicy: .reloadIgnoringLocalCacheData,
                                    timeoutInterval: 60))
        } else {
            webView.load(URLRequest(url: home, cachePolicy: .reloadIgnoringLocalCacheData,
                                    timeoutInterval: 60))
        }
    }

    // MARK: Navigation
    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard let url = navigationAction.request.url, let scheme = url.scheme?.lowercased() else {
            decisionHandler(.allow); return
        }
        if scheme == "blob" || scheme == "data" {
            // Only the page can read its own blob — ask it to stream it to us.
            let escaped = url.absoluteString
                .replacingOccurrences(of: "\\", with: "\\\\")
                .replacingOccurrences(of: "'", with: "\\'")
            webView.evaluateJavaScript(
                "window.__museDownloadBlob && window.__museDownloadBlob('\(escaped)','download')",
                completionHandler: nil)
            decisionHandler(.cancel); return
        }
        if !["http", "https", "about"].contains(scheme) {
            UIApplication.shared.open(url, options: [:], completionHandler: nil)
            decisionHandler(.cancel); return
        }
        // File links download in-app (even external ones like GitHub
        // releases) instead of bouncing to Safari / doing nothing.
        if ViewController.isDownloadURL(url) {
            startDownload(url: url, suggestedName: url.lastPathComponent)
            decisionHandler(.cancel); return
        }
        // External sites (not Muse / auth) open in Safari, like a native app.
        if navigationAction.navigationType == .linkActivated, let host = url.host?.lowercased() {
            let inApp = ["muse.ai", "facebook.com", "meta.com", "google.com",
                         "apple.com", "instagram.com", "threads.net"]
            if !inApp.contains(where: { host == $0 || host.hasSuffix("." + $0) }) {
                UIApplication.shared.open(url, options: [:], completionHandler: nil)
                decisionHandler(.cancel); return
            }
        }
        decisionHandler(.allow)
    }

    /// Server-driven downloads: Content-Disposition: attachment, or a MIME
    /// type the web view can't display. Without this they fail silently
    /// (and used to surface as a bogus "No connection" retry screen).
    func webView(_ webView: WKWebView, decidePolicyFor navigationResponse: WKNavigationResponse,
                 decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void) {
        let response = navigationResponse.response
        var disposition = ""
        if let http = response as? HTTPURLResponse {
            disposition = (http.value(forHTTPHeaderField: "Content-Disposition") ?? "")
                .lowercased()
        }
        let mime = (response.mimeType ?? "").lowercased()
        let displayable = mime.hasPrefix("text/") || mime.hasPrefix("image/")
            || mime.hasPrefix("video/") || mime.hasPrefix("audio/")
            || mime == "application/pdf" || mime == "application/xhtml+xml"
            || mime.isEmpty
        let isAttachment = disposition.contains("attachment")
        if (isAttachment || !displayable), let url = response.url,
           url.scheme == "http" || url.scheme == "https" {
            var name = ""
            if let range = disposition.range(of: "filename=") {
                name = String(disposition[range.upperBound...])
                    .trimmingCharacters(in: CharacterSet(charactersIn: "\"; "))
                if name.hasPrefix("utf-8''") { name = String(name.dropFirst(7)) }
                name = name.removingPercentEncoding ?? name
            }
            if name.isEmpty { name = response.suggestedFilename ?? url.lastPathComponent }
            decisionHandler(.cancel)
            startDownload(url: url, suggestedName: name)
            return
        }
        decisionHandler(.allow)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        hasLoadedOnce = true
        loadStartedAt = nil
        pingFailures = 0
        // One pass per page load: off-screen images decode lazily/async so
        // they do not block scroll frames. No observers, no polling.
        webView.evaluateJavaScript("""
        (function(){var imgs=document.querySelectorAll('img:not([loading])');
        for(var i=0;i<imgs.length;i++){var im=imgs[i];
          im.decoding='async';
          if(im.getBoundingClientRect().top>window.innerHeight)
            im.loading='lazy';}})()
        """, completionHandler: nil)
        removeKeyboardAccessoryBar()
        retryButton?.removeFromSuperview(); retryButton = nil
        dismissSplash()
        if let u = webView.url, u.host?.hasSuffix("muse.ai") == true {
            UserDefaults.standard.set(u.absoluteString, forKey: "lastURL")
        }
    }

    /// A download, a cancelled load, or opening an external app interrupts
    /// the frame load — none of those is "no connection". Only a genuine
    /// connectivity failure before anything has loaded gets the retry
    /// screen; after that, a toast, and the page stays usable.
    private func handleLoadError(_ error: Error) {
        let e = error as NSError
        if e.code == NSURLErrorCancelled { return }              // -999
        if e.domain == "WebKitErrorDomain" { return }            // 102 frame interrupted (downloads), 204 plugin, …
        if e.domain == NSURLErrorDomain && e.code == NSURLErrorUserCancelledAuthentication { return }
        dismissSplash()
        let connectivity: Set<Int> = [
            NSURLErrorNotConnectedToInternet, NSURLErrorNetworkConnectionLost,
            NSURLErrorTimedOut, NSURLErrorCannotConnectToHost,
            NSURLErrorCannotFindHost, NSURLErrorDNSLookupFailed,
            NSURLErrorInternationalRoamingOff, NSURLErrorDataNotAllowed
        ]
        if !hasLoadedOnce && connectivity.contains(e.code) {
            showRetry()
        } else if connectivity.contains(e.code) {
            toast("Connection problem — Menu > Reload")
        }
    }

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        loadStartedAt = Date()
    }
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        handleLoadError(error)
    }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        handleLoadError(error)
    }
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        guard Date().timeIntervalSince(lastReloadAt) > 20 else { return }
        lastReloadAt = Date(); loadStartedAt = Date(); webView.reload()
    }

    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if navigationAction.targetFrame == nil, let url = navigationAction.request.url {
            if ViewController.isDownloadURL(url) {
                startDownload(url: url, suggestedName: url.lastPathComponent)
            } else if url.scheme == "blob" || url.scheme == "data" {
                let escaped = url.absoluteString
                    .replacingOccurrences(of: "\\", with: "\\\\")
                    .replacingOccurrences(of: "'", with: "\\'")
                webView.evaluateJavaScript(
                    "window.__museDownloadBlob && window.__museDownloadBlob('\(escaped)','download')",
                    completionHandler: nil)
            } else {
                webView.load(URLRequest(url: url))
            }
        }
        return nil
    }

    func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping () -> Void) {
        let a = UIAlertController(title: nil, message: message, preferredStyle: .alert)
        a.addAction(UIAlertAction(title: "OK", style: .default) { _ in completionHandler() })
        present(a, animated: true)
    }
    func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (Bool) -> Void) {
        let a = UIAlertController(title: nil, message: message, preferredStyle: .alert)
        a.addAction(UIAlertAction(title: "Cancel", style: .cancel) { _ in completionHandler(false) })
        a.addAction(UIAlertAction(title: "OK", style: .default) { _ in completionHandler(true) })
        present(a, animated: true)
    }
    func webView(_ webView: WKWebView, runJavaScriptTextInputPanelWithPrompt prompt: String,
                 defaultText: String?, initiatedByFrame frame: WKFrameInfo,
                 completionHandler: @escaping (String?) -> Void) {
        let a = UIAlertController(title: nil, message: prompt, preferredStyle: .alert)
        a.addTextField { $0.text = defaultText }
        a.addAction(UIAlertAction(title: "Cancel", style: .cancel) { _ in completionHandler(nil) })
        a.addAction(UIAlertAction(title: "OK", style: .default) { _ in completionHandler(a.textFields?.first?.text) })
        present(a, animated: true)
    }
}

final class AppDelegate: UIResponder, UIApplicationDelegate {
    var window: UIWindow?
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        window = UIWindow(frame: UIScreen.main.bounds)
        window?.rootViewController = ViewController()
        window?.backgroundColor = bg
        window?.makeKeyAndVisible()
        return true
    }
}

UIApplicationMain(CommandLine.argc, CommandLine.unsafeArgv, nil, NSStringFromClass(AppDelegate.self))
