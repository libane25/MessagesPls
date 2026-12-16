import UIKit
import AVFoundation
import UserNotifications
import WebKit
import ObjectiveC

// ChatGPT native shell v1.0.2 — native chrome around chatgpt.com.
// Native: glass tab bar, pull-to-refresh, haptics, splash, menu/share sheets,
// keyboard-aware layout, scroll-aware tab bar, real file downloads
// (blob:/data:/download-attribute/attachment links -> Files + share sheet).
// Web content stays chatgpt.com. WKDownload needs iOS 14.5+ SDK; this builds
// with the iOS 14.4 SDK, so downloads run through URLSession + cookies.

private let bg = UIColor(red: 0.09, green: 0.09, blue: 0.09, alpha: 1)
private let accent = UIColor(red: 0.06, green: 0.64, blue: 0.50, alpha: 1)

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
        UIView.animate(withDuration: 0.22) { self.pill.alpha = on ? 1 : 0 }
    }
    override var isHighlighted: Bool {
        didSet {
            UIView.animate(withDuration: 0.14, delay: 0,
                           options: [.allowUserInteraction, .beginFromCurrentState]) {
                self.transform = self.isHighlighted
                    ? CGAffineTransform(scaleX: 0.92, y: 0.92) : .identity
            }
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
                            UIScrollViewDelegate, WKScriptMessageHandler,
                            URLSessionDownloadDelegate {
    private var webView: WKWebView!
    private let progress = UIProgressView(progressViewStyle: .bar)
    private var observation: NSKeyValueObservation?
    private let home = URL(string: "https://chatgpt.com")!
    private var retryButton: UIButton?
    private var splash: UIView?
    private var tabBar: UIView!
    private var tabBarBottom: NSLayoutConstraint!
    private var webViewBottom: NSLayoutConstraint!
    private var keyboardHeight: CGFloat = 0
    private var tabs: [TabButton] = []
    private var scrollAnchorY: CGFloat = 0
    private var tabHidden = false
    private let haptic = UIImpactFeedbackGenerator(style: .light)
    private var hasLoadedOnce = false
    private lazy var downloadSession: URLSession = {
        let cfg = URLSessionConfiguration.background(withIdentifier: "com.libane25.chatgptweb.downloads")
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
        haptic.prepare()

        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        config.preferences.javaScriptCanOpenWindowsAutomatically = true
        config.defaultWebpagePreferences.allowsContentJavaScript = true
        config.applicationNameForUserAgent = "Version/17.0 Mobile/15E148 Safari/604.1"

        // Native-feel CSS: no tap flash, no scrollbars, smooth momentum.
        let css = """
        html,body{-webkit-tap-highlight-color:transparent}
        ::-webkit-scrollbar{display:none!important;width:0!important;height:0!important}
        html{scrollbar-width:none!important;overscroll-behavior-y:none}
        body{-webkit-text-size-adjust:100%}
        /* v1.0.1: grey tab peeking under the composer centre was ChatGPT's
           own composer background/shadow layer showing below the pill in
           the shortened web view. Kill that layer and composer shadows. */
        #composer-background{display:none!important}
        form[data-type="unified-composer"],#thread-bottom-container,
        [data-testid="composer"]{box-shadow:none!important;filter:none!important}
        /* Gift/referral button floats top-right over the battery — hide it.
           CSS only (no polling/observer) so it costs no frames. */
        button[aria-label*="gift" i],a[aria-label*="gift" i],
        [role="button"][aria-label*="gift" i],
        button[aria-label*="referral" i],a[aria-label*="referral" i],
        button[aria-label*="invite" i],a[aria-label*="invite" i],
        button[title*="gift" i],a[title*="gift" i],
        button[aria-label*="gåva" i],button[aria-label*="bjud in" i],
        button[aria-label*="värva" i],
        [data-testid*="gift" i],[data-testid*="referral" i],
        a[href*="referral" i],
        button:has(svg[class*="gift" i]),a:has(svg[class*="gift" i]),
        [role="button"]:has(svg[class*="gift" i]){display:none!important}
        """
        let js = """
        var s=document.createElement('style');s.textContent=`\(css)`;document.documentElement.appendChild(s);
        """
        config.userContentController.addUserScript(
            WKUserScript(source: js, injectionTime: .atDocumentEnd, forMainFrameOnly: true))

        // Download interception. WKWebView silently drops downloads on its
        // own: blob:/data: links, <a download>, and file links do nothing.
        // Catch those clicks and hand them to native code, which saves the
        // file and opens the share sheet (Save to Files / Filza / etc.).
        config.userContentController.add(WeakScriptHandler(self), name: "chatgptDownload")
        let dlJS = """
        (function(){
          if (window.__chatgptDL) return; window.__chatgptDL = true;
          var EXT = /\\.(zip|deb|ipa|apk|dmg|pkg|tar|gz|tgz|bz2|xz|7z|rar|pdf|docx?|xlsx?|pptx?|csv|txt|md|json|epub|ics|vcf)(\\?|#|$)/i;
          function post(m){ try{ window.webkit.messageHandlers.chatgptDownload.postMessage(m); }catch(e){} }
          window.__chatgptDownloadBlob = function(url, name){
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
          document.addEventListener('play', function(){ post({kind:'media-play'}); }, true);
          document.addEventListener('pause', function(){ post({kind:'media-pause'}); }, true);
          document.addEventListener('click', function(e){
            var a = e.target && e.target.closest ? e.target.closest('a[href]') : null;
            if (!a) return;
            var href = a.href || '';
            var isBlob = href.indexOf('blob:') === 0 || href.indexOf('data:') === 0;
            if (!isBlob && !a.hasAttribute('download') && !EXT.test(href)) return;
            e.preventDefault(); e.stopPropagation();
            var name = a.getAttribute('download') || '';
            if (isBlob){ window.__chatgptDownloadBlob(href, name); }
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
        webView.allowsLinkPreview = true
        webView.isOpaque = true
        webView.backgroundColor = bg
        webView.scrollView.backgroundColor = bg
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        webView.scrollView.decelerationRate = .normal
        webView.scrollView.showsVerticalScrollIndicator = false
        webView.scrollView.showsHorizontalScrollIndicator = false
        webView.scrollView.delegate = self
        webView.scrollView.keyboardDismissMode = .interactive
        webView.customUserAgent = "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1"
        view.addSubview(webView)

        // Native pull-to-refresh
        let refresh = UIRefreshControl()
        refresh.tintColor = accent
        refresh.addTarget(self, action: #selector(pullRefresh(_:)), for: .valueChanged)
        webView.scrollView.refreshControl = refresh

        buildTabBar()

        // The web view's bottom is managed explicitly (see updateWebViewBottom).
        // Anchoring it to the tab bar was the keyboard bug: hiding the tab bar
        // for the keyboard stretched the web view down behind the keyboard, so
        // ChatGPT's composer sat under the keyboard/accessory bar and the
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

        observation = webView.observe(\.estimatedProgress, options: [.new]) { [weak self] wv, _ in
            guard let self = self else { return }
            let p = Float(wv.estimatedProgress)
            self.progress.setProgress(p, animated: false)
            let show: CGFloat = (p > 0.02 && p < 0.99) ? 1 : 0
            if self.progress.alpha != show {
                UIView.animate(withDuration: 0.2) { self.progress.alpha = show }
            }
            if p >= 0.99 { self.progress.setProgress(0, animated: false) }
        }

        buildSplash()

        NotificationCenter.default.addObserver(self, selector: #selector(keyboardWillChangeFrame(_:)),
            name: UIResponder.keyboardWillChangeFrameNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(keyboardWillHide(_:)),
            name: UIResponder.keyboardWillHideNotification, object: nil)

        var start = home
        if let saved = UserDefaults.standard.string(forKey: "lastURL"),
           let u = URL(string: saved), u.host?.hasSuffix("chatgpt.com") == true {
            start = u
        }
        webView.load(URLRequest(url: start, cachePolicy: .useProtocolCachePolicy, timeoutInterval: 60))
    }

    override var preferredStatusBarStyle: UIStatusBarStyle { .lightContent }

    // MARK: Native tab bar (glass pill)
    private func buildTabBar() {
        // Solid dark glass (no live blur): a blur view re-samples the
        // scrolling web view every frame and is a classic stutter source.
        tabBar = UIView()
        tabBar.translatesAutoresizingMaskIntoConstraints = false
        tabBar.backgroundColor = UIColor(white: 0.07, alpha: 0.97)
        tabBar.layer.cornerRadius = 28
        tabBar.layer.cornerCurve = .continuous
        tabBar.layer.borderWidth = 0.5
        tabBar.layer.borderColor = UIColor(white: 1, alpha: 0.16).cgColor
        tabBar.layer.shadowColor = UIColor.black.cgColor
        tabBar.layer.shadowOpacity = 0.25
        tabBar.layer.shadowRadius = 8
        tabBar.layer.shadowOffset = CGSize(width: 0, height: 3)
        tabBar.layer.shouldRasterize = true
        tabBar.layer.rasterizationScale = UIScreen.main.scale
        view.addSubview(tabBar)

        // Only working actions: History (native menu of your chats),
        // New, Search chats, Files (downloads menu), Menu (native menu).
        let defs: [(String, String, String)] = [
            ("library", "Library", "square.grid.2x2.fill"),
            ("new", "New", "square.and.pencil"),
            ("search", "Search", "magnifyingglass"),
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
        attachMenus()

        tabBarBottom = tabBar.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -6)
        NSLayoutConstraint.activate([
            tabBar.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 14),
            tabBar.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -14),
            tabBar.heightAnchor.constraint(equalToConstant: 58),
            tabBarBottom,
            stack.topAnchor.constraint(equalTo: tabBar.topAnchor, constant: 6),
            stack.bottomAnchor.constraint(equalTo: tabBar.bottomAnchor, constant: -6),
            stack.leadingAnchor.constraint(equalTo: tabBar.leadingAnchor, constant: 8),
            stack.trailingAnchor.constraint(equalTo: tabBar.trailingAnchor, constant: -8)
        ])
    }

    private func setTabBarHidden(_ hidden: Bool, animated: Bool = true) {
        guard hidden != tabHidden else { return }
        tabHidden = hidden
        // Transform only (GPU): never resize the web view while scrolling —
        // resizing WKWebView forces a page reflow every frame = stutter.
        UIView.animate(withDuration: animated ? 0.28 : 0, delay: 0,
                       options: [.curveEaseOut, .allowUserInteraction,
                                 .beginFromCurrentState]) {
            self.tabBar.transform = hidden
                ? CGAffineTransform(translationX: 0, y: 96) : .identity
            self.tabBar.alpha = hidden ? 0 : 1
        }
    }

    /// Keep the web view (and ChatGPT's bottom composer) fully above
    /// whatever occupies the bottom of the screen: the keyboard when it is
    /// up, otherwise the tab bar (or the safe area when the bar is hidden
    /// by scrolling).
    private func updateWebViewBottom() {
        guard webViewBottom != nil else { return }
        let target: CGFloat = keyboardHeight > 0
            ? -keyboardHeight
            : -(58 + 6 + 8 + view.safeAreaInsets.bottom)
        if abs(webViewBottom.constant - target) > 0.5 {
            webViewBottom.constant = target
        }
    }

    override func viewWillTransition(to size: CGSize,
                                     with coordinator: UIViewControllerTransitionCoordinator) {
        super.viewWillTransition(to: size, with: coordinator)
        coordinator.animate(alongsideTransition: { _ in self.updateWebViewBottom() })
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        // Safe-area inset is 0 until first layout; recompute once known.
        if keyboardHeight == 0 { updateWebViewBottom() }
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

    // MARK: Tab actions — every button does something real.
    // History/Search present native menus built from the page's own chat
    // links; Files/Menu are native UIMenus (see attachMenus).
    @objc private func tabTapped(_ sender: TabButton) {
        haptic.impactOccurred()
        switch sender.key {
        case "new": newChat()
        case "search": searchChats()
        default: break   // library/menu open their UIMenu as primary action
        }
    }

    private func evalJS(_ js: String, _ done: @escaping (Any?) -> Void) {
        webView.evaluateJavaScript(js) { result, _ in done(result) }
    }

    /// Click a visible in-page control matching a testid or label (EN/SV).
    private func clickInPage(testIDs: [String] = [], labels: [String],
                             completion: @escaping (Bool) -> Void) {
        let ids = testIDs.map { "'\($0)'" }.joined(separator: ",")
        let labs = labels.map { "'\($0)'" }.joined(separator: ",")
        let js = """
        (function(){var ids=[\(ids)],labs=[\(labs)];
        for(var i=0;i<ids.length;i++){
          var e=document.querySelector('[data-testid="'+ids[i]+'"]');
          if(e){e.click();return true;}
        }
        var els=document.querySelectorAll('a,button,[role="button"]');
        for(var i=0;i<els.length;i++){var e=els[i];
          var t=((e.getAttribute('aria-label')||'')+' '+(e.innerText||''))
            .trim().toLowerCase();
          if(!t) continue;
          for(var j=0;j<labs.length;j++){
            if(t===labs[j]||t.indexOf(labs[j])===0){e.click();return true;}
          }
        } return false;})()
        """
        evalJS(js) { completion(($0 as? Bool) == true) }
    }

    /// Open ChatGPT's own sidebar/history drawer reliably: testid, then
    /// aria-label (EN/SV), then the top-left hamburger by position.
    /// Verifies the drawer actually appeared; retries once.
    private func openSidebar(_ done: @escaping (Bool) -> Void) {
        let clickJS = """
        (function(){
          var e=document.querySelector('[data-testid="open-sidebar-button"]');
          if(e){e.click();return true;}
          var els=document.querySelectorAll('button,[role="button"]');
          var corner=null;
          for(var i=0;i<els.length;i++){var b=els[i];
            var t=(b.getAttribute('aria-label')||'').toLowerCase();
            var r=b.getBoundingClientRect();
            if(r.width<8||r.height<8) continue;
            if(/sidebar|sidofält|open menu|öppna meny|history|historik/.test(t)
               && r.left<110 && r.top<180){b.click();return true;}
            if(!corner && r.left<70 && r.top<90 && r.width<64 && r.height<64)
              corner=b;
          }
          if(corner){corner.click();return true;}
          return false;})()
        """
        let checkJS = """
        (function(){
          if(document.querySelector('[data-testid="close-sidebar-button"]'))
            return true;
          var as=document.querySelectorAll('a[href*="/c/"]');
          for(var i=0;i<as.length;i++){var r=as[i].getBoundingClientRect();
            if(r.width>60 && r.height>10 && r.left>-10 && r.top>0 &&
               r.top<innerHeight) return true;}
          var nav=document.querySelector('nav');
          if(nav){var r=nav.getBoundingClientRect();
            if(r.width>140 && r.left>-10 && r.top<innerHeight) return true;}
          return false;})()
        """
        evalJS(clickJS) { [weak self] clicked in
            guard let self = self else { done(false); return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                self.evalJS(checkJS) { open in
                    if (open as? Bool) == true { done(true); return }
                    if (clicked as? Bool) != true { done(false); return }
                    // One retry — drawer animation/state can eat first tap.
                    self.evalJS(clickJS) { _ in
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                            self.evalJS(checkJS) { done(($0 as? Bool) == true) }
                        }
                    }
                }
            }
        }
    }

    private struct ChatLink { let title: String; let url: URL }

    private func scrapeChats(_ done: @escaping ([ChatLink]) -> Void) {
        let js = """
        (function(){var seen={},out=[];
          var as=document.querySelectorAll('a[href*="/c/"]');
          for(var i=0;i<as.length && out.length<30;i++){
            var href=as[i].href, t=(as[i].innerText||'').trim()
              .replace(/\\s+/g,' ');
            if(!t||seen[href]) continue; seen[href]=1;
            out.push({t:t.slice(0,80),u:href});
          } return JSON.stringify(out);})()
        """
        evalJS(js) { result in
            guard let str = result as? String,
                  let data = str.data(using: .utf8),
                  let arr = (try? JSONSerialization.jsonObject(with: data))
                    as? [[String: String]] else { done([]); return }
            done(arr.compactMap { d in
                guard let t = d["t"], let u = d["u"], let url = URL(string: u)
                else { return nil }
                return ChatLink(title: t, url: url)
            })
        }
    }

    private func presentChatList(_ chats: [ChatLink], title: String) {
        let sheet = UIAlertController(title: title, message: nil,
                                      preferredStyle: .actionSheet)
        for chat in chats.prefix(15) {
            sheet.addAction(UIAlertAction(title: chat.title, style: .default) {
                [weak self] _ in
                self?.webView.load(URLRequest(url: chat.url))
            })
        }
        sheet.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        sheet.popoverPresentationController?.sourceView = view
        sheet.popoverPresentationController?.sourceRect = CGRect(
            x: 60, y: view.bounds.height - 80, width: 40, height: 40)
        present(sheet, animated: true)
    }

    private func showHistoryMenu() {
        openSidebar { [weak self] open in
            guard let self = self, !open else { return }
            // Drawer didn't open — native list of chats as fallback.
            self.scrapeChats { chats in
                if chats.isEmpty { self.toast("Log in to see history") }
                else { self.presentChatList(chats, title: "History") }
            }
        }
    }

    private func newChat() {
        clickInPage(testIDs: ["create-new-chat-button"],
                    labels: ["new chat", "ny chatt"]) { [weak self] ok in
            guard let self = self else { return }
            if ok { return }
            // Root is a fresh chat; if already there, focus the composer.
            if self.webView.url?.path == "/" || self.webView.url?.path == "" {
                self.evalJS("""
                (function(){var t=document.querySelector(
                  '#prompt-textarea,textarea,[contenteditable="true"]');
                  if(t){t.focus();return true;} return false;})()
                """) { _ in }
            } else {
                self.webView.load(URLRequest(url: self.home))
            }
        }
    }

    private func searchChats() {
        let trySearch: (@escaping (Bool) -> Void) -> Void = { [weak self] done in
            guard let self = self else { done(false); return }
            self.clickInPage(labels: ["search chats", "sök i chattar",
                                      "search", "sök"]) { ok in
                if ok { done(true); return }
                // ChatGPT's search modal also opens with Ctrl/Cmd+K.
                self.evalJS("""
                (function(){['keydown','keyup'].forEach(function(type){
                  document.dispatchEvent(new KeyboardEvent(type,
                    {key:'k',code:'KeyK',ctrlKey:true,metaKey:true,
                     bubbles:true}));
                }); return true;})()
                """) { _ in
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) {
                        self.evalJS("""
                        (function(){return !!document.querySelector(
                          'input[placeholder*="earch" i],' +
                          'input[placeholder*="ök" i],[role="dialog"] input');})()
                        """) { done(($0 as? Bool) == true) }
                    }
                }
            }
        }
        trySearch { [weak self] ok in
            guard let self = self, !ok else { return }
            self.openSidebar { _ in
                trySearch { ok2 in
                    if !ok2 { self.nativeChatSearch() }
                }
            }
        }
    }

    /// Fallback that always works: type a word, pick from matching chats.
    private func nativeChatSearch() {
        let alert = UIAlertController(title: "Search chats", message: nil,
                                      preferredStyle: .alert)
        alert.addTextField { $0.placeholder = "Chat title…" }
        alert.addAction(UIAlertAction(title: "Search", style: .default) {
            [weak self] _ in
            guard let self = self else { return }
            let q = (alert.textFields?.first?.text ?? "")
                .trimmingCharacters(in: .whitespaces).lowercased()
            self.scrapeChats { chats in
                let hits = q.isEmpty ? chats
                    : chats.filter { $0.title.lowercased().contains(q) }
                if hits.isEmpty { self.toast("No matching chats") }
                else { self.presentChatList(hits, title: "Search") }
            }
        })
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        present(alert, animated: true)
    }

    // MARK: Native menus (Files / Menu buttons)
    private func attachMenus() {
        for tab in tabs where tab.key == "library" || tab.key == "menu" {
            tab.showsMenuAsPrimaryAction = true
            tab.menu = tab.key == "library" ? libraryMenu() : mainMenu()
        }
    }

    private func libraryMenu() -> UIMenu {
        let history = UIAction(title: "Chat history",
            image: UIImage(systemName: "clock.arrow.circlepath")) {
            [weak self] _ in self?.showHistoryMenu()
        }
        return UIMenu(title: "Library",
                      children: [history, downloadsSubmenu()])
    }

    private func downloadsSubmenu() -> UIMenu {
        let deferred = UIDeferredMenuElement { [weak self] completion in
            guard let self = self else { completion([]); return }
            let files = self.downloadedFiles()
            if files.isEmpty {
                completion([UIAction(title: "No downloads yet",
                                     image: UIImage(systemName: "tray"),
                                     attributes: [.disabled]) { _ in }])
                return
            }
            let items: [UIMenuElement] = files.prefix(8).map { f in
                UIAction(title: f.lastPathComponent,
                         image: UIImage(systemName: "doc")) { [weak self] _ in
                    self?.presentDownloadedFile(f)
                }
            }
            completion(items)
        }
        return UIMenu(title: "Downloads", image: UIImage(systemName: "arrow.down.circle"), children: [deferred])
    }

    private func downloadedFiles() -> [URL] {
        let fm = FileManager.default
        return ((try? fm.contentsOfDirectory(
            at: downloadsDir(), includingPropertiesForKeys: [.contentModificationDateKey],
            options: [.skipsHiddenFiles])) ?? [])
            .sorted {
                let a = (try? $0.resourceValues(forKeys: [.contentModificationDateKey]))?
                    .contentModificationDate ?? .distantPast
                let b = (try? $1.resourceValues(forKeys: [.contentModificationDateKey]))?
                    .contentModificationDate ?? .distantPast
                return a > b
            }
    }

    private func mainMenu() -> UIMenu {
        let deferred = UIDeferredMenuElement { [weak self] completion in
            guard let self = self else { completion([]); return }
            var items: [UIMenuElement] = [
                UIAction(title: "New chat",
                         image: UIImage(systemName: "square.and.pencil")) {
                    [weak self] _ in self?.newChat()
                },
                UIAction(title: "History",
                         image: UIImage(systemName: "clock.arrow.circlepath")) {
                    [weak self] _ in self?.showHistoryMenu()
                },
                UIAction(title: "Search chats",
                         image: UIImage(systemName: "magnifyingglass")) {
                    [weak self] _ in self?.searchChats()
                },
                UIAction(title: "Reload",
                         image: UIImage(systemName: "arrow.clockwise")) {
                    [weak self] _ in self?.webView.reload()
                }
            ]
            if self.webView.canGoBack {
                items.append(UIAction(title: "Back",
                    image: UIImage(systemName: "chevron.left")) {
                    [weak self] _ in self?.webView.goBack() })
            }
            if self.webView.canGoForward {
                items.append(UIAction(title: "Forward",
                    image: UIImage(systemName: "chevron.right")) {
                    [weak self] _ in self?.webView.goForward() })
            }
            items.append(UIAction(title: "Share page",
                image: UIImage(systemName: "square.and.arrow.up")) {
                [weak self] _ in
                guard let self = self, let url = self.webView.url else { return }
                let vc = UIActivityViewController(activityItems: [url],
                                                  applicationActivities: nil)
                vc.popoverPresentationController?.sourceView = self.view
                self.present(vc, animated: true)
            })
            items.append(UIAction(title: "Open in Safari",
                image: UIImage(systemName: "safari")) { [weak self] _ in
                if let url = self?.webView.url { UIApplication.shared.open(url) }
            })
            items.append(UIAction(title: "Clear cache (keeps login)",
                image: UIImage(systemName: "trash"),
                attributes: [.destructive]) { [weak self] _ in
                let types: Set<String> = [WKWebsiteDataTypeDiskCache,
                    WKWebsiteDataTypeMemoryCache,
                    WKWebsiteDataTypeOfflineWebApplicationCache]
                WKWebsiteDataStore.default().removeData(
                    ofTypes: types, modifiedSince: .distantPast) {
                    self?.webView.reload()
                    self?.toast("Cache cleared")
                }
            })
            completion(items)
        }
        return UIMenu(title: "ChatGPT v1.0.2", children: [deferred])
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
        label.alpha = 0
        label.transform = CGAffineTransform(translationX: 0, y: 8)
        UIView.animate(withDuration: 0.28, delay: 0,
                       usingSpringWithDamping: 0.85, initialSpringVelocity: 0.4,
                       options: [.curveEaseOut]) {
            label.alpha = 1
            label.transform = .identity
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.2) { [weak self, weak label] in
            guard let label = label, self?.currentToast === label else { return }
            UIView.animate(withDuration: 0.3, animations: { label.alpha = 0 }) { _ in
                label.removeFromSuperview()
                if self?.currentToast === label { self?.currentToast = nil }
            }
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
        DispatchQueue.main.async { [weak self] in
            self?.progress.alpha = 1
            self?.progress.setProgress(max(0.02, p), animated: true)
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
        m.text = "C"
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
        UIView.animate(withDuration: 0.45, animations: {
            s.alpha = 0
            s.transform = CGAffineTransform(scaleX: 1.04, y: 1.04)
        }) { _ in s.removeFromSuperview() }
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
            tabBar.transform = CGAffineTransform(translationX: 0, y: 96)
            tabBar.alpha = 0
        }
        updateWebViewBottom()
        animateWithKeyboard(note)
    }

    @objc private func keyboardWillHide(_ note: Notification) {
        keyboardHeight = 0
        tabHidden = false
        tabBar.transform = .identity
        tabBar.alpha = 1
        updateWebViewBottom()
        animateWithKeyboard(note)
    }

    private func animateWithKeyboard(_ note: Notification) {
        let duration = (note.userInfo?[UIResponder.keyboardAnimationDurationUserInfoKey]
            as? NSNumber)?.doubleValue ?? 0.25
        let curveRaw = (note.userInfo?[UIResponder.keyboardAnimationCurveUserInfoKey]
            as? NSNumber)?.uintValue ?? UInt(UIView.AnimationCurve.easeInOut.rawValue)
        UIView.animate(withDuration: duration, delay: 0,
                       options: UIView.AnimationOptions(rawValue: curveRaw << 16)) {
            self.view.layoutIfNeeded()
        }
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        // Cheap: compare against an anchor, act at most once per 28pt of
        // travel, and only transform the bar (see setTabBarHidden).
        let y = scrollView.contentOffset.y
        if keyboardHeight > 0 { scrollAnchorY = y; return }
        if y < 40 {
            if tabHidden { setTabBarHidden(false) }
            scrollAnchorY = y
            return
        }
        if !tabHidden && y - scrollAnchorY > 28 {
            setTabBarHidden(true); scrollAnchorY = y
        } else if tabHidden && scrollAnchorY - y > 28 {
            setTabBarHidden(false); scrollAnchorY = y
        } else if (!tabHidden && y < scrollAnchorY) || (tabHidden && y > scrollAnchorY) {
            scrollAnchorY = y
        }
    }

    @objc private func pullRefresh(_ sender: UIRefreshControl) {
        haptic.impactOccurred()
        webView.reload()
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { sender.endRefreshing() }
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
                "window.__chatgptDownloadBlob && window.__chatgptDownloadBlob('\(escaped)','download')",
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
        // External sites (not ChatGPT / auth) open in Safari, like a native app.
        if navigationAction.navigationType == .linkActivated, let host = url.host?.lowercased() {
            let inApp = ["chatgpt.com", "openai.com", "google.com", "apple.com",
                         "microsoft.com", "live.com", "microsoftonline.com"]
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
        removeKeyboardAccessoryBar()
        retryButton?.removeFromSuperview(); retryButton = nil
        dismissSplash()
        if let u = webView.url, u.host?.hasSuffix("chatgpt.com") == true {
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
            toast("Connection problem — pull to refresh")
        }
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        handleLoadError(error)
    }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        handleLoadError(error)
    }
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { webView.reload() }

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
                    "window.__chatgptDownloadBlob && window.__chatgptDownloadBlob('\(escaped)','download')",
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
