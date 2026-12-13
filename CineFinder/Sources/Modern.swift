import UIKit
import AVKit
import MediaPlayer
import UserNotifications
import UniformTypeIdentifiers
#if canImport(VLCKit)
import VLCKit
#endif

// MARK: - Shared modern UI helpers

final class GradientView: UIView {
    private let gradient = CAGradientLayer()
    init(colors: [UIColor], vertical: Bool = true) {
        super.init(frame: .zero)
        gradient.colors = colors.map { $0.cgColor }
        gradient.startPoint = vertical ? CGPoint(x: 0.5, y: 0) : CGPoint(x: 0, y: 0.5)
        gradient.endPoint = vertical ? CGPoint(x: 0.5, y: 1) : CGPoint(x: 1, y: 0.5)
        layer.addSublayer(gradient)
        isUserInteractionEnabled = false
    }
    required init?(coder: NSCoder) { fatalError() }
    override func layoutSubviews() { super.layoutSubviews(); gradient.frame = bounds }
}

func upgradedImageURL(_ s: String?) -> String? {
    guard var s = s else { return nil }
    s = s.replacingOccurrences(of: "/poster/small/", with: "/poster/medium/")
    s = s.replacingOccurrences(of: "/background/medium/", with: "/background/large/")
    s = s.replacingOccurrences(of: "/background/small/", with: "/background/large/")
    return s
}

func pillButton(_ title: String, icon: String?, filled: Bool) -> UIButton {
    let b = UIButton(type: .system)
    b.setTitle(title, for: .normal)
    if let icon = icon { b.setImage(UIImage(systemName: icon), for: .normal) }
    b.titleLabel?.font = .systemFont(ofSize: 15, weight: .bold)
    b.tintColor = filled ? .white : .white
    b.setTitleColor(.white, for: .normal)
    b.backgroundColor = filled ? Theme.accent : UIColor.white.withAlphaComponent(0.16)
    b.layer.cornerRadius = 12
    b.contentEdgeInsets = UIEdgeInsets(top: 11, left: 18, bottom: 11, right: 18)
    b.imageEdgeInsets = UIEdgeInsets(top: 0, left: -4, bottom: 0, right: 4)
    return b
}

// MARK: - Skeleton loading

final class SkeletonCell: UITableViewCell {
    static let reuse = "SkeletonCell"
    private var blocks: [UIView] = []
    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        backgroundColor = .clear; selectionStyle = .none
        let title = UIView(); title.backgroundColor = Theme.card; title.layer.cornerRadius = 6
        title.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(title)
        NSLayoutConstraint.activate([
            title.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 16),
            title.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 16),
            title.widthAnchor.constraint(equalToConstant: 170),
            title.heightAnchor.constraint(equalToConstant: 20)
        ])
        blocks.append(title)
        var prev: UIView? = nil
        for _ in 0..<4 {
            let card = UIView(); card.backgroundColor = Theme.card; card.layer.cornerRadius = 12
            card.translatesAutoresizingMaskIntoConstraints = false
            contentView.addSubview(card)
            NSLayoutConstraint.activate([
                card.topAnchor.constraint(equalTo: title.bottomAnchor, constant: 12),
                card.widthAnchor.constraint(equalToConstant: 132),
                card.heightAnchor.constraint(equalToConstant: 198),
                card.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -10)
            ])
            if let prev = prev {
                card.leadingAnchor.constraint(equalTo: prev.trailingAnchor, constant: 12).isActive = true
            } else {
                card.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 16).isActive = true
            }
            blocks.append(card); prev = card
        }
    }
    required init?(coder: NSCoder) { fatalError() }
    override func didMoveToWindow() {
        super.didMoveToWindow()
        guard window != nil else { return }
        for (i, b) in blocks.enumerated() {
            b.layer.removeAllAnimations()
            let anim = CABasicAnimation(keyPath: "opacity")
            anim.fromValue = 0.45; anim.toValue = 1.0
            anim.duration = 0.8; anim.autoreverses = true
            anim.repeatCount = .infinity
            anim.beginTime = CACurrentMediaTime() + Double(i) * 0.12
            b.layer.add(anim, forKey: "shimmer")
        }
    }
}

// MARK: - Hero carousel

final class HeroCarouselCell: UITableViewCell, UICollectionViewDataSource,
    UICollectionViewDelegateFlowLayout {
    static let reuse = "HeroCarouselCell"
    var items: [MediaItem] = []
    var onSelect: ((MediaItem) -> Void)?
    private var collection: UICollectionView!
    private let dots = UIPageControl()
    private var timer: Timer?
    private var page = 0

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        backgroundColor = .clear; selectionStyle = .none
        let layout = UICollectionViewFlowLayout()
        layout.scrollDirection = .horizontal
        layout.minimumLineSpacing = 0
        collection = UICollectionView(frame: .zero, collectionViewLayout: layout)
        collection.backgroundColor = .clear
        collection.isPagingEnabled = true
        collection.showsHorizontalScrollIndicator = false
        collection.dataSource = self; collection.delegate = self
        collection.register(HeroPageCell.self, forCellWithReuseIdentifier: HeroPageCell.reuse)
        dots.currentPageIndicatorTintColor = Theme.accent
        dots.pageIndicatorTintColor = UIColor.white.withAlphaComponent(0.35)
        dots.isUserInteractionEnabled = false
        [collection, dots].forEach {
            $0.translatesAutoresizingMaskIntoConstraints = false; contentView.addSubview($0)
        }
        NSLayoutConstraint.activate([
            collection.topAnchor.constraint(equalTo: contentView.topAnchor),
            collection.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            collection.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
            collection.heightAnchor.constraint(equalToConstant: 460),
            collection.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),
            dots.centerXAnchor.constraint(equalTo: contentView.centerXAnchor),
            dots.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -8)
        ])
    }
    required init?(coder: NSCoder) { fatalError() }
    func configure(_ newItems: [MediaItem]) {
        if items.map({ $0.id }) != newItems.map({ $0.id }) {
            items = newItems; page = 0
            collection.reloadData()
            collection.contentOffset = .zero
        }
        dots.numberOfPages = items.count
        dots.currentPage = page
        startTimer()
    }
    private func startTimer() {
        timer?.invalidate()
        guard items.count > 1 else { return }
        timer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in
            guard let self = self, self.window != nil, !self.items.isEmpty else { return }
            self.page = (self.page + 1) % self.items.count
            self.collection.scrollToItem(at: IndexPath(item: self.page, section: 0),
                                         at: .centeredHorizontally, animated: true)
            self.dots.currentPage = self.page
        }
    }
    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil { timer?.invalidate() } else { startTimer() }
    }
    func collectionView(_ cv: UICollectionView, numberOfItemsInSection s: Int) -> Int { items.count }
    func collectionView(_ cv: UICollectionView, cellForItemAt ip: IndexPath) -> UICollectionViewCell {
        let cell = cv.dequeueReusableCell(withReuseIdentifier: HeroPageCell.reuse, for: ip) as! HeroPageCell
        let item = items[ip.item]
        cell.configure(item)
        cell.onDetails = { [weak self] in self?.onSelect?(item) }
        return cell
    }
    func collectionView(_ cv: UICollectionView, layout l: UICollectionViewLayout,
                        sizeForItemAt ip: IndexPath) -> CGSize {
        CGSize(width: cv.bounds.width, height: 460)
    }
    func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) {
        guard scrollView.bounds.width > 0 else { return }
        page = Int(round(scrollView.contentOffset.x / scrollView.bounds.width))
        dots.currentPage = page
    }
    func scrollViewWillBeginDragging(_ scrollView: UIScrollView) { timer?.invalidate() }
    func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {
        startTimer()
    }
}

final class HeroPageCell: UICollectionViewCell {
    static let reuse = "HeroPageCell"
    var onDetails: (() -> Void)?
    private let backdrop = UIImageView()
    private let name = makeLabel("", size: 34, weight: .heavy)
    private let meta = makeLabel("", size: 14, weight: .semibold, color: Theme.secondary)
    private let overview = makeLabel("", size: 14, color: UIColor(white: 0.85, alpha: 1))
    private let detailsButton = pillButton("Details", icon: "info.circle.fill", filled: true)
    private let sourcesButton = pillButton("Watch", icon: "play.fill", filled: false)
    private let myListButton = pillButton("My List", icon: "plus", filled: false)
    private var currentItem: MediaItem?
    override init(frame: CGRect) {
        super.init(frame: frame)
        backdrop.contentMode = .scaleAspectFill; backdrop.clipsToBounds = true
        backdrop.backgroundColor = Theme.card
        let shade = GradientView(colors: [UIColor.black.withAlphaComponent(0.05),
                                          UIColor.black.withAlphaComponent(0.55),
                                          Theme.background])
        overview.numberOfLines = 3
        let buttons = UIStackView(arrangedSubviews: [sourcesButton, myListButton, detailsButton])
        buttons.axis = .horizontal; buttons.spacing = 10
        let stack = UIStackView(arrangedSubviews: [name, meta, overview, buttons])
        stack.axis = .vertical; stack.spacing = 8; stack.alignment = .leading
        [backdrop, shade, stack].forEach {
            $0.translatesAutoresizingMaskIntoConstraints = false; contentView.addSubview($0)
        }
        NSLayoutConstraint.activate([
            backdrop.topAnchor.constraint(equalTo: contentView.topAnchor),
            backdrop.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            backdrop.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
            backdrop.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),
            shade.topAnchor.constraint(equalTo: contentView.topAnchor),
            shade.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            shade.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
            shade.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 18),
            stack.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -18),
            stack.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -36)
        ])
        detailsButton.addAction(UIAction { [weak self] _ in self?.onDetails?() }, for: .touchUpInside)
        sourcesButton.addAction(UIAction { [weak self] _ in self?.onDetails?() }, for: .touchUpInside)
        myListButton.addAction(UIAction { [weak self] _ in
            guard let self = self, let item = self.currentItem else { return }
            _ = LibraryStore.shared.toggleFavorite(item)
            self.refreshMyList()
        }, for: .touchUpInside)
    }
    required init?(coder: NSCoder) { fatalError() }
    private func refreshMyList() {
        let saved = currentItem.map { LibraryStore.shared.isFavorite($0) } ?? false
        myListButton.setTitle(saved ? "✓ My List" : "My List", for: .normal)
    }
    func configure(_ item: MediaItem) {
        currentItem = item
        refreshMyList()
        ImageLoader.shared.load(item.background ?? item.poster, into: backdrop)
        name.text = item.name
        var parts = [String]()
        if let r = item.ratingText { parts.append("★ \(r)") }
        if let y = item.yearText { parts.append(y) }
        if !item.genres.isEmpty { parts.append(item.genres.prefix(3).joined(separator: " · ")) }
        meta.text = parts.joined(separator: "   ")
        overview.text = item.description
        overview.isHidden = (item.description ?? "").isEmpty
    }
}

// MARK: - Profiles / PIN / Kids

struct Profile: Codable, Equatable {
    let id: String
    var name: String
    var colorIndex: Int
}

enum AppSettings {
    static let profileColors: [UIColor] = [
        UIColor(red: 0.85, green: 0.15, blue: 0.25, alpha: 1),
        UIColor(red: 0.45, green: 0.35, blue: 1.0, alpha: 1),
        UIColor(red: 0.1, green: 0.65, blue: 0.55, alpha: 1),
        UIColor(red: 0.95, green: 0.55, blue: 0.1, alpha: 1),
        UIColor(red: 0.2, green: 0.5, blue: 0.95, alpha: 1)
    ]
    static var profiles: [Profile] {
        get {
            if let d = UserDefaults.standard.data(forKey: "CineFinder.profiles"),
               let v = try? JSONDecoder().decode([Profile].self, from: d), !v.isEmpty { return v }
            return [Profile(id: "main", name: "Main", colorIndex: 1)]
        }
        set {
            if let d = try? JSONEncoder().encode(newValue) {
                UserDefaults.standard.set(d, forKey: "CineFinder.profiles")
            }
        }
    }
    static var currentProfile: Profile {
        let id = UserDefaults.standard.string(forKey: "CineFinder.currentProfile") ?? "main"
        return profiles.first { $0.id == id } ?? profiles[0]
    }
    static func selectProfile(_ p: Profile) {
        UserDefaults.standard.set(p.id, forKey: "CineFinder.currentProfile")
    }
    static func addProfile(name: String) {
        var list = profiles
        list.append(Profile(id: UUID().uuidString, name: name,
                            colorIndex: list.count % profileColors.count))
        profiles = list
    }
    static var kidsMode: Bool {
        get { UserDefaults.standard.bool(forKey: "CineFinder.kidsMode") }
        set {
            UserDefaults.standard.set(newValue, forKey: "CineFinder.kidsMode")
            NotificationCenter.default.post(name: .cineTabsChanged, object: nil)
        }
    }
    static var notificationsOn: Bool {
        get { UserDefaults.standard.bool(forKey: "CineFinder.episodeNotifications") }
        set { UserDefaults.standard.set(newValue, forKey: "CineFinder.episodeNotifications") }
    }
    // PIN stored as salted FNV-1a hash (obfuscation-grade, not Keychain).
    private static func pinHash(_ pin: String) -> String {
        var hash: UInt64 = 1469598103934665603
        for byte in ("cinefinder:\(pin)").utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 1099511628211
        }
        return String(hash, radix: 16)
    }
    static var hasPIN: Bool {
        UserDefaults.standard.string(forKey: "CineFinder.pinHash") != nil
    }
    static func setPIN(_ pin: String?) {
        if let pin = pin {
            UserDefaults.standard.set(pinHash(pin), forKey: "CineFinder.pinHash")
        } else {
            UserDefaults.standard.removeObject(forKey: "CineFinder.pinHash")
        }
    }
    static func checkPIN(_ pin: String) -> Bool {
        UserDefaults.standard.string(forKey: "CineFinder.pinHash") == pinHash(pin)
    }
}

extension Notification.Name {
    static let cineTabsChanged = Notification.Name("CineFinder.tabsChanged")
}

final class PINLockViewController: UIViewController {
    var onUnlock: (() -> Void)?
    private let field = UITextField()
    private let error = makeLabel("", size: 14, color: .systemRed)
    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.background
        let title = makeLabel("Enter PIN", size: 28, weight: .heavy)
        title.textAlignment = .center
        field.placeholder = "4-digit PIN"
        field.keyboardType = .numberPad
        field.isSecureTextEntry = true
        field.textAlignment = .center
        field.font = .systemFont(ofSize: 28, weight: .bold)
        field.textColor = .white
        field.backgroundColor = Theme.card
        field.layer.cornerRadius = 14
        field.delegate = self
        error.textAlignment = .center
        let unlock = pillButton("Unlock", icon: "lock.open.fill", filled: true)
        unlock.addAction(UIAction { [weak self] _ in self?.tryUnlock() }, for: .touchUpInside)
        let stack = UIStackView(arrangedSubviews: [title, field, error, unlock])
        stack.axis = .vertical; stack.spacing = 16; stack.alignment = .fill
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            stack.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 48),
            stack.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -48),
            field.heightAnchor.constraint(equalToConstant: 60)
        ])
    }
    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        field.becomeFirstResponder()
    }
    private func tryUnlock() {
        if AppSettings.checkPIN(field.text ?? "") {
            dismiss(animated: true) { [weak self] in self?.onUnlock?() }
        } else {
            error.text = "Wrong PIN"
            field.text = ""
        }
    }
}
extension PINLockViewController: UITextFieldDelegate {
    func textField(_ textField: UITextField, shouldChangeCharactersIn range: NSRange,
                   replacementString string: String) -> Bool {
        let new = ((textField.text ?? "") as NSString)
            .replacingCharacters(in: range, with: string)
        if new.count == 4 {
            textField.text = new
            DispatchQueue.main.async { [weak self] in self?.tryUnlock() }
            return false
        }
        return new.count <= 4
    }
}

// MARK: - iCloud sync (guarded; TrollStore may lack entitlement)

enum CloudSync {
    private static let keys = ["CineFinder.favorites", "CineFinder.history",
                               "CineFinder.installedAddons", "CineFinder.profiles"]
    static func pull() {
        let store = NSUbiquitousKeyValueStore.default
        guard store.synchronize() else { return }
        for key in keys {
            if let data = store.data(forKey: key), !data.isEmpty {
                UserDefaults.standard.set(data, forKey: key)
            }
        }
    }
    static func push() {
        let store = NSUbiquitousKeyValueStore.default
        for key in keys {
            if let data = UserDefaults.standard.data(forKey: key) {
                store.set(data, forKey: key)
            }
        }
        store.synchronize()
    }
}

// MARK: - New episode notifications

enum EpisodeNotifier {
    static func requestPermission() {
        UNUserNotificationCenter.current()
            .requestAuthorization(options: [.alert, .badge, .sound]) { _, _ in }
    }
    static func checkFavorites() {
        guard AppSettings.notificationsOn else { return }
        let series = LibraryStore.shared.favorites.filter { ($0.type ?? "") == "series" }
        guard !series.isEmpty else { return }
        var counts = UserDefaults.standard.dictionary(forKey: "CineFinder.episodeCounts")
            as? [String: Int] ?? [:]
        for item in series {
            StremioClient.shared.metadata(type: "series", id: item.id) { r in
                guard case .success(let meta) = r else { return }
                let count = (meta.videos ?? []).filter { ($0.season ?? 0) > 0 }.count
                let old = counts[item.id]
                counts[item.id] = count
                UserDefaults.standard.set(counts, forKey: "CineFinder.episodeCounts")
                if let old = old, count > old {
                    let content = UNMutableNotificationContent()
                    content.title = "New episode"
                    content.body = "\(item.name) has \(count - old) new episode(s)."
                    content.sound = .default
                    let req = UNNotificationRequest(
                        identifier: "ep-\(item.id)-\(count)", content: content, trigger: nil)
                    UNUserNotificationCenter.current().add(req)
                }
            }
        }
    }
}

// MARK: - External subtitle file loading (shared by both players)

protocol SubtitleFileLoading: AnyObject {
    func subtitleFileLoaded(_ ok: Bool, name: String)
}
func presentSubtitlePicker(from vc: UIViewController) {
    var types: [UTType] = [.item]
    if let srt = UTType(filenameExtension: "srt") { types.insert(srt, at: 0) }
    if let vtt = UTType(filenameExtension: "vtt") { types.insert(vtt, at: 0) }
    let picker = UIDocumentPickerViewController(forOpeningContentTypes: types, asCopy: true)
    picker.delegate = vc as? UIDocumentPickerDelegate
    picker.allowsMultipleSelection = false
    vc.present(picker, animated: true)
}
func handleSubtitlePick(_ urls: [URL], owner: SubtitleFileLoading?) {
    guard let url = urls.first else { return }
    let scoped = url.startAccessingSecurityScopedResource()
    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
    let content = (try? String(contentsOf: url, encoding: .utf8))
        ?? (try? String(contentsOf: url, encoding: .isoLatin1)) ?? ""
    let ok = SubtitleStore.shared.load(content: content, label: url.lastPathComponent)
    owner?.subtitleFileLoaded(ok, name: url.lastPathComponent)
}


// MARK: - Who's watching profile picker

final class ProfilePickerViewController: UIViewController {
    private let emojis = ["😺", "🦊", "🐼", "🦁", "🐸", "🦉", "🐙", "🦄"]
    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        let title = makeLabel("Who's watching?", size: 30, weight: .bold)
        title.textAlignment = .center
        let scroll = UIScrollView()
        scroll.translatesAutoresizingMaskIntoConstraints = false
        let grid = UIStackView()
        grid.axis = .vertical; grid.spacing = 28; grid.alignment = .center
        grid.translatesAutoresizingMaskIntoConstraints = false
        let profiles = AppSettings.profiles
        var index = 0
        while index < profiles.count {
            let row = UIStackView()
            row.axis = .horizontal; row.spacing = 36; row.alignment = .top
            for _ in 0..<2 where index < profiles.count {
                row.addArrangedSubview(profileView(profiles[index], isMain: index == 0))
                index += 1
            }
            grid.addArrangedSubview(row)
        }
        scroll.addSubview(grid)
        let downloads = bottomButton("arrow.down.circle", "Downloads") { [weak self] in
            self?.dismiss(animated: true) {
                guard let tabs = UIApplication.shared.windows.first?.rootViewController
                        as? UITabBarController else { return }
                for (i, vc) in (tabs.viewControllers ?? []).enumerated() {
                    let inner = (vc as? UINavigationController)?.viewControllers.first
                    if inner is Library2ViewController { tabs.selectedIndex = i; break }
                }
            }
        }
        let switchBtn = bottomButton("arrow.left.arrow.right", "Switch") { [weak self] in
            self?.dismiss(animated: true)
        }
        let bottomRow = UIStackView(arrangedSubviews: [downloads, switchBtn])
        bottomRow.axis = .horizontal; bottomRow.spacing = 60
        bottomRow.distribution = .equalSpacing
        title.translatesAutoresizingMaskIntoConstraints = false
        bottomRow.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(title); view.addSubview(scroll); view.addSubview(bottomRow)
        NSLayoutConstraint.activate([
            title.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 36),
            title.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 20),
            title.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -20),
            scroll.topAnchor.constraint(equalTo: title.bottomAnchor, constant: 36),
            scroll.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            scroll.bottomAnchor.constraint(equalTo: bottomRow.topAnchor, constant: -24),
            grid.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor, constant: 8),
            grid.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor, constant: -8),
            grid.centerXAnchor.constraint(equalTo: scroll.frameLayoutGuide.centerXAnchor),
            bottomRow.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 48),
            bottomRow.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -48),
            bottomRow.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -28)
        ])
    }
    private func bottomButton(_ icon: String, _ text: String,
                              action: @escaping () -> Void) -> UIButton {
        var config = UIButton.Configuration.plain()
        config.image = UIImage(systemName: icon)
        config.title = text
        config.imagePlacement = .top
        config.imagePadding = 6
        config.baseForegroundColor = .white
        let b = UIButton(configuration: config)
        b.addAction(UIAction { _ in action() }, for: .touchUpInside)
        return b
    }
    private func profileView(_ profile: Profile, isMain: Bool) -> UIView {
        let selected = profile.id == AppSettings.currentProfile.id
        let purple = UIColor(red: 0.55, green: 0.35, blue: 1.0, alpha: 1)
        let avatar = UILabel()
        avatar.text = emojis[abs(profile.colorIndex) % emojis.count]
        avatar.font = .systemFont(ofSize: 56)
        avatar.textAlignment = .center
        avatar.backgroundColor = AppSettings.profileColors[
            abs(profile.colorIndex) % AppSettings.profileColors.count]
        avatar.layer.cornerRadius = 55
        avatar.clipsToBounds = true
        avatar.layer.borderWidth = selected ? 4 : 0
        avatar.layer.borderColor = purple.cgColor
        avatar.translatesAutoresizingMaskIntoConstraints = false
        avatar.widthAnchor.constraint(equalToConstant: 110).isActive = true
        avatar.heightAnchor.constraint(equalToConstant: 110).isActive = true
        let name = makeLabel(profile.name, size: 17, weight: .semibold,
                             color: selected ? purple : .white)
        name.textAlignment = .center
        name.numberOfLines = 1
        var views: [UIView] = [avatar, name]
        if isMain {
            let badge = makeLabel("  Admin  ", size: 12, weight: .bold)
            badge.textAlignment = .center
            badge.backgroundColor = purple
            badge.layer.cornerRadius = 10
            badge.clipsToBounds = true
            views.append(badge)
        }
        let stack = UIStackView(arrangedSubviews: views)
        stack.axis = .vertical; stack.spacing = 8; stack.alignment = .center
        let tap = UIButton(type: .custom)
        tap.translatesAutoresizingMaskIntoConstraints = false
        stack.addSubview(tap)
        NSLayoutConstraint.activate([
            tap.topAnchor.constraint(equalTo: stack.topAnchor),
            tap.leadingAnchor.constraint(equalTo: stack.leadingAnchor),
            tap.trailingAnchor.constraint(equalTo: stack.trailingAnchor),
            tap.bottomAnchor.constraint(equalTo: stack.bottomAnchor)
        ])
        tap.addAction(UIAction { [weak self] _ in
            AppSettings.selectProfile(profile)
            NotificationCenter.default.post(name: .cineTabsChanged, object: nil)
            self?.dismiss(animated: true)
        }, for: .touchUpInside)
        return stack
    }
}

/// Container whose empty areas pass touches through to the view below
/// (the touch overlay), while buttons/slider inside still get touches.
final class PassThroughView: UIView {
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        let hit = super.hitTest(point, with: event)
        return hit === self ? nil : hit
    }
}

// MARK: - Custom player (gestures, PiP, AirPlay, speed, aspect, subtitles)

final class CinePlayerViewController: UIViewController,
    AVPictureInPictureControllerDelegate, UIGestureRecognizerDelegate,
    UIDocumentPickerDelegate, SubtitleFileLoading {
    private let url: URL
    private let titleText: String
    private let resumeKey: String
    private var player: AVPlayer!
    private var playerLayer: AVPlayerLayer!
    private var pipController: AVPictureInPictureController?
    private var timeObserver: Any?
    private var controlsVisible = true
    private var hideWork: DispatchWorkItem?
    private var isSeeking = false
    private enum AspectMode: String, CaseIterable { case fit = "Fit", fill = "Fill", stretch = "Stretch", original = "Original", ratio169 = "16:9", ratio43 = "4:3" }
    private var aspectMode: AspectMode = AspectMode(rawValue: UserDefaults.standard.string(forKey: "CineFinder.aspectMode") ?? "") ?? .fit
    private var aspectAppliedAfterStart = false
    private var rates: [Float] = [0.5, 0.75, 1.0, 1.25, 1.5, 2.0]
    private var rateIndex = 2

    private let controls = PassThroughView()
    private let touchOverlay = UIView()
    private let posterURL: String?
    private let topBar = UIStackView()
    private let bottomBar = UIStackView()
    private let centerBar = UIStackView()
    private let playButton = UIButton(type: .system)
    private let aspectButton = UIButton(type: .system)
    private let seekSlider = UISlider()
    private let timeLabel = makeLabel("0:00 / 0:00", size: 12, weight: .semibold)
    private let subtitleLabel = UILabel()
    private let indicator = makeLabel("", size: 15, weight: .bold)
    private let spinner = UIActivityIndicatorView(style: .large)
    private var volumeSlider: UISlider?

    init(url: URL, title: String, resumeKey: String, posterURL: String? = nil) {
        self.url = url; self.titleText = title; self.resumeKey = resumeKey
        self.posterURL = posterURL
        super.init(nibName: nil, bundle: nil)
        modalPresentationStyle = .fullScreen
    }
    required init?(coder: NSCoder) { fatalError() }
    override var prefersStatusBarHidden: Bool { true }
    override var supportedInterfaceOrientations: UIInterfaceOrientationMask { .allButUpsideDown }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
        try? AVAudioSession.sharedInstance().setActive(true)

        let item = AVPlayerItem(url: url)
        player = AVPlayer(playerItem: item)
        player.allowsExternalPlayback = true
        player.usesExternalPlaybackWhileExternalScreenIsActive = true
        playerLayer = AVPlayerLayer(player: player)
        playerLayer.videoGravity = .resizeAspect
        playerLayer.frame = view.bounds
        view.layer.addSublayer(playerLayer)

        if let pos = ProgressStore.shared.position(for: resumeKey), pos > 10 {
            player.seek(to: CMTime(seconds: pos, preferredTimescale: 600))
        }
        buildControls()
        buildGestures()
        if AVPictureInPictureController.isPictureInPictureSupported() {
            pipController = AVPictureInPictureController(playerLayer: playerLayer)
            pipController?.delegate = self
            if #available(iOS 14.2, *) {
                pipController?.canStartPictureInPictureAutomaticallyFromInline = true
            }
        }
        timeObserver = player.addPeriodicTimeObserver(
            forInterval: CMTime(seconds: 0.5, preferredTimescale: 2), queue: .main) { [weak self] time in
            guard let self = self else { return }
            let seconds = time.seconds
            guard seconds.isFinite else { return }
            let dur = self.player.currentItem?.duration.seconds ?? 0
            if dur.isFinite, dur > 0 {
                if !self.aspectAppliedAfterStart {
                    self.aspectAppliedAfterStart = true
                    self.applyAspect(self.aspectMode, announce: false)
                }
                if !self.isSeeking {
                    self.seekSlider.value = Float(seconds / dur)
                }
                self.timeLabel.text = "\(self.fmt(seconds)) / \(self.fmt(dur))"
                self.spinner.stopAnimating()
                ProgressStore.shared.save(key: self.resumeKey, title: self.titleText,
                                          seconds: seconds, duration: dur,
                                          posterURL: self.posterURL)
            }
            let subTime = seconds - SubtitleStore.shared.delay
            self.subtitleLabel.text = SubtitleStore.shared.enabled
                ? SubtitleStore.shared.text(at: subTime) : nil
            self.subtitleLabel.isHidden = (self.subtitleLabel.text ?? "").isEmpty
            self.updatePlayIcon()
        }
        applyAspect(aspectMode, announce: false)
        spinner.startAnimating()
        player.play()
        scheduleHide()
    }
    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        layoutPlayerLayer()
    }
    private func layoutPlayerLayer() {
        guard let layer = playerLayer else { return }
        let bounds = view.bounds
        switch aspectMode {
        case .fit, .fill, .stretch:
            layer.frame = bounds
        case .original:
            let natural = player?.currentItem?.presentationSize ?? .zero
            if natural.width > 0, natural.height > 0 {
                // Native size, capped to the screen (never upscaled past 1:1
                // unless the video is larger than the screen).
                let w = min(natural.width, bounds.width)
                let h = w * natural.height / natural.width
                let hh = min(h, bounds.height)
                let ww = hh * natural.width / natural.height
                layer.frame = CGRect(x: (bounds.width - ww) / 2,
                                     y: (bounds.height - hh) / 2, width: ww, height: hh)
            } else { layer.frame = bounds }
        case .ratio169, .ratio43:
            let ratio: CGFloat = aspectMode == .ratio169 ? 16.0 / 9.0 : 4.0 / 3.0
            var w = bounds.width
            var h = w / ratio
            if h > bounds.height { h = bounds.height; w = h * ratio }
            layer.frame = CGRect(x: (bounds.width - w) / 2,
                                 y: (bounds.height - h) / 2, width: w, height: h)
        }
    }
    deinit {
        if let observer = timeObserver { player?.removeTimeObserver(observer) }
    }
    private func fmt(_ s: Double) -> String {
        let total = max(0, Int(s))
        if total >= 3600 {
            return String(format: "%d:%02d:%02d", total / 3600, (total % 3600) / 60, total % 60)
        }
        return String(format: "%d:%02d", total / 60, total % 60)
    }
    private func iconButton(_ name: String, size: CGFloat = 22) -> UIButton {
        let b = UIButton(type: .system)
        b.setImage(UIImage(systemName: name,
                           withConfiguration: UIImage.SymbolConfiguration(pointSize: size)),
                   for: .normal)
        b.tintColor = .white
        b.widthAnchor.constraint(equalToConstant: 44).isActive = true
        b.heightAnchor.constraint(equalToConstant: 44).isActive = true
        return b
    }
    private func buildControls() {
        // Touch overlay sits above the video layer, below controls.
        // All tap/pan gestures live here; controls pass empty-area
        // touches through to it, buttons hit-test first.
        touchOverlay.backgroundColor = .clear
        touchOverlay.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(touchOverlay)
        NSLayoutConstraint.activate([
            touchOverlay.topAnchor.constraint(equalTo: view.topAnchor),
            touchOverlay.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            touchOverlay.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            touchOverlay.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
        controls.backgroundColor = UIColor.black.withAlphaComponent(0.12)
        controls.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(controls)
        NSLayoutConstraint.activate([
            controls.topAnchor.constraint(equalTo: view.topAnchor),
            controls.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            controls.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            controls.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])

        // Compact top navigation, matching the portrait reference.
        let close = iconButton("chevron.left", size: 19)
        close.addAction(UIAction { [weak self] _ in self?.close() }, for: .touchUpInside)
        let titleLabel = makeLabel(titleText, size: 14, weight: .semibold)
        titleLabel.numberOfLines = 1
        titleLabel.lineBreakMode = .byTruncatingTail
        let airplay = AVRoutePickerView()
        airplay.tintColor = .white
        airplay.activeTintColor = Theme.accent
        airplay.widthAnchor.constraint(equalToConstant: 34).isActive = true
        airplay.heightAnchor.constraint(equalToConstant: 40).isActive = true
        let pip = iconButton("pip.enter", size: 18)
        pip.addAction(UIAction { [weak self] _ in
            if self?.pipController?.isPictureInPictureActive == true {
                self?.pipController?.stopPictureInPicture()
            } else {
                self?.pipController?.startPictureInPicture()
            }
        }, for: .touchUpInside)
        let aspect = aspectButton
        aspect.setTitle(aspectMode.rawValue, for: .normal)
        aspect.setTitleColor(.white, for: .normal)
        aspect.titleLabel?.font = .systemFont(ofSize: 12, weight: .semibold)
        aspect.widthAnchor.constraint(equalToConstant: 62).isActive = true
        aspect.heightAnchor.constraint(equalToConstant: 44).isActive = true
        aspect.accessibilityLabel = "Aspect ratio"
        aspect.addAction(UIAction { [weak self] _ in self?.aspectMenu(source: aspect) }, for: .touchUpInside)
        let speed = UIButton(type: .system)
        speed.setTitle("1×", for: .normal)
        speed.setTitleColor(.white, for: .normal)
        speed.titleLabel?.font = .systemFont(ofSize: 13, weight: .bold)
        speed.widthAnchor.constraint(equalToConstant: 34).isActive = true
        speed.heightAnchor.constraint(equalToConstant: 40).isActive = true
        speed.addAction(UIAction { [weak self, weak speed] _ in
            guard let self = self else { return }
            self.rateIndex = (self.rateIndex + 1) % self.rates.count
            let rate = self.rates[self.rateIndex]
            self.player.rate = rate
            speed?.setTitle(rate == 1 ? "1×" : "\(rate)×", for: .normal)
            self.showIndicator("Speed \(rate)×")
        }, for: .touchUpInside)

        topBar.axis = .horizontal
        topBar.spacing = 3
        topBar.alignment = .center
        [close, titleLabel, UIView(), airplay, aspect, speed, pip]
            .forEach { topBar.addArrangedSubview($0) }

        // Large, simple centre transport controls.
        let back = iconButton("gobackward.10", size: 27)
        back.addAction(UIAction { [weak self] _ in self?.seek(by: -10); self?.showIndicator("−10s") }, for: .touchUpInside)
        let forward = iconButton("goforward.10", size: 27)
        forward.addAction(UIAction { [weak self] _ in self?.seek(by: 10); self?.showIndicator("+10s") }, for: .touchUpInside)
        playButton.setImage(UIImage(systemName: "pause.fill",
            withConfiguration: UIImage.SymbolConfiguration(pointSize: 27, weight: .medium)), for: .normal)
        playButton.tintColor = .white
        playButton.widthAnchor.constraint(equalToConstant: 58).isActive = true
        playButton.heightAnchor.constraint(equalToConstant: 58).isActive = true
        playButton.addAction(UIAction { [weak self] _ in self?.togglePlay() }, for: .touchUpInside)
        centerBar.axis = .horizontal
        centerBar.spacing = 27
        centerBar.alignment = .center
        [back, playButton, forward].forEach { centerBar.addArrangedSubview($0) }

        // Timeline sits above the compact bottom toolbar.
        seekSlider.minimumValue = 0
        seekSlider.maximumValue = 1
        seekSlider.minimumTrackTintColor = UIColor(red: 0.35, green: 0.62, blue: 1, alpha: 1)
        seekSlider.maximumTrackTintColor = UIColor.white.withAlphaComponent(0.28)
        seekSlider.addTarget(self, action: #selector(sliderChanged), for: .valueChanged)
        seekSlider.addTarget(self, action: #selector(sliderEnded),
                             for: [.touchUpInside, .touchUpOutside, .touchCancel])
        timeLabel.textColor = UIColor.white.withAlphaComponent(0.82)
        let timeline = UIStackView(arrangedSubviews: [seekSlider, timeLabel])
        timeline.axis = .horizontal
        timeline.spacing = 9
        timeline.alignment = .center

        // Bottom controls: quality, subtitles and settings.
        let quality = UIButton(type: .system)
        quality.setImage(UIImage(systemName: "4k.tv"), for: .normal)
        quality.setTitle(" 1080P", for: .normal)
        quality.tintColor = .white
        quality.setTitleColor(.white, for: .normal)
        quality.titleLabel?.font = .systemFont(ofSize: 13, weight: .bold)
        quality.addAction(UIAction { [weak self] _ in self?.showIndicator("Quality is selected by the stream") }, for: .touchUpInside)

        let subs = iconButton("captions.bubble", size: 19)
        subs.addAction(UIAction { [weak self] _ in self?.subtitleMenu() }, for: .touchUpInside)

        let settings = iconButton("gearshape", size: 19)
        settings.addAction(UIAction { [weak self] _ in self?.playerSettingsMenu() }, for: .touchUpInside)

        bottomBar.axis = .horizontal
        bottomBar.spacing = 18
        bottomBar.alignment = .center
        [quality, subs, settings].forEach { bottomBar.addArrangedSubview($0) }

        subtitleLabel.numberOfLines = 0
        subtitleLabel.textAlignment = .center
        subtitleLabel.textColor = .white
        subtitleLabel.font = .systemFont(ofSize: SubtitleStore.shared.fontSize, weight: .semibold)
        subtitleLabel.backgroundColor = UIColor.black.withAlphaComponent(0.55)
        subtitleLabel.layer.cornerRadius = 6
        subtitleLabel.clipsToBounds = true

        indicator.textAlignment = .center
        indicator.backgroundColor = UIColor.black.withAlphaComponent(0.68)
        indicator.layer.cornerRadius = 10
        indicator.clipsToBounds = true
        indicator.alpha = 0

        let volumeView = MPVolumeView(frame: CGRect(x: -100, y: -100, width: 10, height: 10))
        volumeView.alpha = 0.01
        view.addSubview(volumeView)
        DispatchQueue.main.async { [weak self] in
            self?.volumeSlider = volumeView.subviews.compactMap { $0 as? UISlider }.first
        }

        [topBar, centerBar, timeline, bottomBar, spinner].forEach {
            $0.translatesAutoresizingMaskIntoConstraints = false
            controls.addSubview($0)
        }
        // Subtitles + indicator live OUTSIDE controls so they stay visible
        // when the menus auto-hide.
        subtitleLabel.isUserInteractionEnabled = false
        indicator.isUserInteractionEnabled = false
        [subtitleLabel, indicator].forEach {
            $0.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview($0)
        }
        NSLayoutConstraint.activate([
            topBar.topAnchor.constraint(equalTo: controls.safeAreaLayoutGuide.topAnchor, constant: 3),
            topBar.leadingAnchor.constraint(equalTo: controls.leadingAnchor, constant: 7),
            topBar.trailingAnchor.constraint(equalTo: controls.trailingAnchor, constant: -7),
            centerBar.centerXAnchor.constraint(equalTo: controls.centerXAnchor),
            centerBar.centerYAnchor.constraint(equalTo: controls.centerYAnchor),
            timeline.leadingAnchor.constraint(equalTo: controls.leadingAnchor, constant: 14),
            timeline.trailingAnchor.constraint(equalTo: controls.trailingAnchor, constant: -14),
            timeline.bottomAnchor.constraint(equalTo: bottomBar.topAnchor, constant: -7),
            bottomBar.leadingAnchor.constraint(equalTo: controls.leadingAnchor, constant: 18),
            bottomBar.bottomAnchor.constraint(equalTo: controls.safeAreaLayoutGuide.bottomAnchor, constant: -7),
            subtitleLabel.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 24),
            subtitleLabel.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -24),
            subtitleLabel.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -64),
            indicator.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            indicator.centerYAnchor.constraint(equalTo: view.centerYAnchor, constant: 65),
            indicator.widthAnchor.constraint(greaterThanOrEqualToConstant: 150),
            indicator.heightAnchor.constraint(equalToConstant: 40),
            spinner.centerXAnchor.constraint(equalTo: controls.centerXAnchor),
            spinner.centerYAnchor.constraint(equalTo: controls.centerYAnchor)
        ])
    }

    // Semantics match VLC player: Fit=whole video, Fill=crop to screen,
    // Stretch=distort, Original=native size (capped), 16:9/4:3=crop to ratio.
    private func applyAspect(_ mode: AspectMode, announce: Bool = true) {
        aspectMode = mode
        UserDefaults.standard.set(mode.rawValue, forKey: "CineFinder.aspectMode")
        aspectButton.setTitle(mode.rawValue, for: .normal)
        switch mode {
        case .fit, .original: playerLayer.videoGravity = .resizeAspect
        case .fill, .ratio169, .ratio43: playerLayer.videoGravity = .resizeAspectFill
        case .stretch: playerLayer.videoGravity = .resize
        }
        layoutPlayerLayer()
        if announce { showIndicator("Aspect: \(mode.rawValue)") }
        scheduleHide()
    }
    private func aspectMenu(source: UIView?) {
        let sheet = UIAlertController(title: "Aspect ratio", message: "Fit = whole video · Fill/16:9/4:3 = crop · Stretch = distort · Original = native size.", preferredStyle: .actionSheet)
        for mode in AspectMode.allCases {
            let label = (mode == .fill || mode == .ratio169 || mode == .ratio43) ? "\(mode.rawValue) (crop)" : mode.rawValue
            let title = mode == aspectMode ? "✓ \(label)" : label
            sheet.addAction(UIAlertAction(title: title, style: .default) { [weak self] _ in
                self?.applyAspect(mode)
            })
        }
        sheet.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        sheet.popoverPresentationController?.sourceView = source ?? view
        sheet.popoverPresentationController?.sourceRect = source?.bounds ?? view.bounds
        present(sheet, animated: true)
    }
    private func playerSettingsMenu() {
        let sheet = UIAlertController(title: "Player settings", message: "Swipe vertically on the left side to adjust brightness, or on the right side to adjust volume.", preferredStyle: .actionSheet)
        sheet.addAction(UIAlertAction(title: "Subtitles", style: .default) { [weak self] _ in self?.subtitleMenu() })
        sheet.addAction(UIAlertAction(title: "Aspect ratio", style: .default) { [weak self] _ in
            self?.aspectMenu(source: self?.view)
        })
        sheet.addAction(UIAlertAction(title: "Playback speed", style: .default) { [weak self] _ in
            guard let self = self else { return }
            self.rateIndex = (self.rateIndex + 1) % self.rates.count
            self.player.rate = self.rates[self.rateIndex]
            self.showIndicator("Speed \(self.rates[self.rateIndex])×")
        })
        sheet.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        sheet.popoverPresentationController?.sourceView = view
        present(sheet, animated: true)
    }
    private func buildGestures() {
        let tap = UITapGestureRecognizer(target: self, action: #selector(singleTap))
        tap.numberOfTapsRequired = 1
        let doubleTap = UITapGestureRecognizer(target: self, action: #selector(doubleTap(_:)))
        doubleTap.numberOfTapsRequired = 2
        // No require(toFail:): single tap toggles instantly; a double
        // tap toggles twice (net no change) and seeks.
        tap.cancelsTouchesInView = false
        doubleTap.cancelsTouchesInView = false
        touchOverlay.addGestureRecognizer(doubleTap)
        touchOverlay.addGestureRecognizer(tap)
        let pan = UIPanGestureRecognizer(target: self, action: #selector(panGesture(_:)))
        pan.delegate = self
        pan.cancelsTouchesInView = false
        pan.delaysTouchesBegan = false
        pan.maximumNumberOfTouches = 1
        touchOverlay.addGestureRecognizer(pan)
    }
    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        // Pan only begins for vertical-dominant movement, so taps and
        // button presses are never stolen.
        if let pan = gestureRecognizer as? UIPanGestureRecognizer {
            let v = pan.velocity(in: view)
            return abs(v.y) > abs(v.x)
        }
        return true
    }
    private func setControlsVisible(_ visible: Bool) {
        controlsVisible = visible
        controls.isUserInteractionEnabled = visible
        UIView.animate(withDuration: 0.25) { self.controls.alpha = visible ? 1 : 0 }
        if visible { scheduleHide() } else { hideWork?.cancel() }
    }
    @objc private func singleTap() {
        setControlsVisible(!controlsVisible)
    }
    @objc private func doubleTap(_ gesture: UITapGestureRecognizer) {
        let x = gesture.location(in: view).x
        if x < view.bounds.width / 2 { seek(by: -10); showIndicator("−10s") }
        else { seek(by: 10); showIndicator("+10s") }
    }
    private var panStartValue: Float = 0
    private var panIsBrightness = true
    @objc private func panGesture(_ gesture: UIPanGestureRecognizer) {
        let location = gesture.location(in: view)
        switch gesture.state {
        case .began:
            panIsBrightness = location.x < view.bounds.width / 2
            panStartValue = panIsBrightness
                ? Float(UIScreen.main.brightness)
                : (volumeSlider?.value ?? AVAudioSession.sharedInstance().outputVolume)
        case .changed:
            let translation = gesture.translation(in: view)
            // Only vertical-dominant pans adjust brightness/volume; anything
            // else (taps, button presses, horizontal moves) is left alone.
            guard abs(translation.y) > 12, abs(translation.y) > abs(translation.x) else { return }
            let delta = Float(-translation.y / max(view.bounds.height, 1)) * 1.2
            let value = min(1, max(0, panStartValue + delta))
            if panIsBrightness {
                UIScreen.main.brightness = CGFloat(value)
                showIndicator("☀ \(Int(value * 100))%")
            } else {
                volumeSlider?.value = value
                volumeSlider?.sendActions(for: .valueChanged)
                showIndicator("🔊 \(Int(value * 100))%")
            }
        default:
            break
        }
    }
    private func showIndicator(_ text: String) {
        indicator.text = text
        indicator.alpha = 1
        UIView.animate(withDuration: 0.6, delay: 0.7, options: []) {
            self.indicator.alpha = 0
        }
    }
    private func scheduleHide() {
        hideWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self = self, self.player.rate > 0, !self.isSeeking,
                  self.presentedViewController == nil else { return }
            self.setControlsVisible(false)
        }
        hideWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 4, execute: work)
    }
    private func updatePlayIcon() {
        let name = player.rate > 0 ? "pause.fill" : "play.fill"
        playButton.setImage(UIImage(systemName: name,
            withConfiguration: UIImage.SymbolConfiguration(pointSize: 30)), for: .normal)
    }
    private func togglePlay() {
        if player.rate > 0 { player.pause() }
        else { player.rate = rates[rateIndex] }
        updatePlayIcon()
        scheduleHide()
    }
    private func seek(by delta: Double) {
        let current = player.currentTime().seconds
        guard current.isFinite else { return }
        player.seek(to: CMTime(seconds: max(0, current + delta), preferredTimescale: 600))
    }
    @objc private func sliderChanged() {
        isSeeking = true
        let dur = player.currentItem?.duration.seconds ?? 0
        if dur.isFinite, dur > 0 {
            timeLabel.text = "\(fmt(Double(seekSlider.value) * dur)) / \(fmt(dur))"
        }
    }
    @objc private func sliderEnded() {
        let dur = player.currentItem?.duration.seconds ?? 0
        if dur.isFinite, dur > 0 {
            player.seek(to: CMTime(seconds: Double(seekSlider.value) * dur,
                                   preferredTimescale: 600))
        }
        isSeeking = false
        scheduleHide()
    }
    private func subtitleMenu() {
        let store = SubtitleStore.shared
        let sheet = UIAlertController(
            title: "Subtitles",
            message: store.cues.isEmpty
                ? "No subtitles loaded. Load an .srt/.vtt file, or pick a language on the title page."
                : "\(store.label ?? "Loaded") · Size \(Int(store.fontSize)) · Delay \(String(format: "%.1f", store.delay))s",
            preferredStyle: .actionSheet)
        sheet.addAction(UIAlertAction(title: "Load subtitle file (.srt/.vtt)…", style: .default) { [weak self] _ in
            guard let self = self else { return }
            presentSubtitlePicker(from: self)
        })
        if !store.cues.isEmpty {
            sheet.addAction(UIAlertAction(
                title: store.enabled ? "Turn subtitles off" : "Turn subtitles on",
                style: .default) { _ in store.enabled.toggle() })
        }
        sheet.addAction(UIAlertAction(title: "Bigger text", style: .default) { [weak self] _ in
            store.fontSize = min(30, store.fontSize + 2)
            self?.subtitleLabel.font = .systemFont(ofSize: store.fontSize, weight: .semibold)
        })
        sheet.addAction(UIAlertAction(title: "Smaller text", style: .default) { [weak self] _ in
            store.fontSize = max(12, store.fontSize - 2)
            self?.subtitleLabel.font = .systemFont(ofSize: store.fontSize, weight: .semibold)
        })
        sheet.addAction(UIAlertAction(title: "Delay +0.5s", style: .default) { _ in
            store.delay += 0.5
        })
        sheet.addAction(UIAlertAction(title: "Delay −0.5s", style: .default) { _ in
            store.delay -= 0.5
        })
        sheet.addAction(UIAlertAction(title: "Reset delay", style: .default) { _ in
            store.delay = 0
        })
        sheet.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        sheet.popoverPresentationController?.sourceView = view
        present(sheet, animated: true)
    }
    func documentPicker(_ controller: UIDocumentPickerViewController,
                        didPickDocumentsAt urls: [URL]) {
        handleSubtitlePick(urls, owner: self)
    }
    func subtitleFileLoaded(_ ok: Bool, name: String) {
        showIndicator(ok ? "Subtitles: \(name)" : "Could not read that subtitle file")
        scheduleHide()
    }
    private func close() {
        if pipController?.isPictureInPictureActive == true {
            pipController?.stopPictureInPicture()
        }
        player.pause()
        dismiss(animated: true)
    }
    func pictureInPictureControllerWillStartPictureInPicture(
        _ controller: AVPictureInPictureController) {
        setControlsVisible(false)
    }
    func pictureInPictureControllerDidStopPictureInPicture(
        _ controller: AVPictureInPictureController) {
        setControlsVisible(true)
    }
}

#if canImport(VLCKit)
// MARK: - VLC player for MKV/AVI etc.

final class VLCPlayerViewController: UIViewController, UIGestureRecognizerDelegate,
    UIDocumentPickerDelegate, SubtitleFileLoading {
    private let url: URL
    private let titleText: String
    private let resumeKey: String
    private var mediaPlayer: VLCMediaPlayer?
    private var timer: Timer?
    private let videoView = UIView()
    private let playButton = UIButton(type: .system)
    private let aspectButton = UIButton(type: .system)
    private var aspectMode = UserDefaults.standard.string(forKey: "CineFinder.aspectMode") ?? "Fit"
    private var lastAspectBounds = CGSize.zero
    private var aspectAppliedAfterStart = false
    private let seekSlider = UISlider()
    private let timeLabel = makeLabel("0:00 / 0:00", size: 12, weight: .semibold)
    private let indicator = makeLabel("", size: 15, weight: .bold)
    private var isSeeking = false
    private var volumeSlider: UISlider?
    private let topBar = UIStackView()
    private let bottomBar = UIStackView()
    private let subtitleLabel = UILabel()
    private var controlsVisible = true
    private var hideWork: DispatchWorkItem?
    private var externalSubsActive = false
    private let touchOverlay = UIView()
    private let centerPlayButton = UIButton(type: .system)
    private let posterURL: String?

    init(url: URL, title: String, resumeKey: String, posterURL: String? = nil) {
        self.url = url; self.titleText = title; self.resumeKey = resumeKey
        self.posterURL = posterURL
        super.init(nibName: nil, bundle: nil)
        modalPresentationStyle = .fullScreen
    }
    required init?(coder: NSCoder) { fatalError() }
    override var prefersStatusBarHidden: Bool { true }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
        try? AVAudioSession.sharedInstance().setActive(true)
        videoView.backgroundColor = .black
        videoView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(videoView)
        NSLayoutConstraint.activate([
            videoView.topAnchor.constraint(equalTo: view.topAnchor),
            videoView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            videoView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            videoView.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
        // VLCKit's drawable must never eat touches.
        videoView.isUserInteractionEnabled = false
        touchOverlay.backgroundColor = .clear
        touchOverlay.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(touchOverlay)
        NSLayoutConstraint.activate([
            touchOverlay.topAnchor.constraint(equalTo: view.topAnchor),
            touchOverlay.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            touchOverlay.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            touchOverlay.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
        let player = VLCMediaPlayer()
        player.drawable = videoView
        player.media = VLCMedia(url: url)
        mediaPlayer = player

        let close = UIButton(type: .system)
        close.setImage(UIImage(systemName: "xmark",
            withConfiguration: UIImage.SymbolConfiguration(pointSize: 22)), for: .normal)
        close.tintColor = .white
        close.addAction(UIAction { [weak self] _ in
            self?.mediaPlayer?.stop()
            self?.timer?.invalidate()
            self?.dismiss(animated: true)
        }, for: .touchUpInside)
        let titleLabel = makeLabel(titleText, size: 15, weight: .bold)
        titleLabel.numberOfLines = 1
        titleLabel.lineBreakMode = .byTruncatingTail
        aspectButton.setTitle(aspectMode, for: .normal)
        aspectButton.setImage(UIImage(systemName: "aspectratio"), for: .normal)
        aspectButton.tintColor = .white
        aspectButton.setTitleColor(.white, for: .normal)
        aspectButton.titleLabel?.font = .systemFont(ofSize: 13, weight: .semibold)
        aspectButton.addTarget(self, action: #selector(chooseAspect), for: .touchUpInside)
        let top = topBar
        [close, titleLabel, UIView(), aspectButton].forEach { top.addArrangedSubview($0) }
        top.axis = .horizontal; top.spacing = 10; top.alignment = .center
        top.backgroundColor = UIColor.black.withAlphaComponent(0.58)
        top.layer.cornerRadius = 14
        top.isLayoutMarginsRelativeArrangement = true
        top.layoutMargins = UIEdgeInsets(top: 7, left: 10, bottom: 7, right: 10)

        playButton.setImage(UIImage(systemName: "pause.fill",
            withConfiguration: UIImage.SymbolConfiguration(pointSize: 30)), for: .normal)
        playButton.tintColor = .white
        playButton.addAction(UIAction { [weak self] _ in
            guard let self = self, let p = self.mediaPlayer else { return }
            if p.isPlaying { p.pause() } else { p.play() }
            self.updateIcon()
            self.scheduleHide()
        }, for: .touchUpInside)
        seekSlider.minimumValue = 0; seekSlider.maximumValue = 1
        seekSlider.minimumTrackTintColor = Theme.accent
        seekSlider.addTarget(self, action: #selector(sliderChanged), for: .valueChanged)
        seekSlider.addTarget(self, action: #selector(sliderEnded),
                             for: [.touchUpInside, .touchUpOutside, .touchCancel])
        let rewind = UIButton(type: .system)
        rewind.setImage(UIImage(systemName: "gobackward.10", withConfiguration: UIImage.SymbolConfiguration(pointSize: 21)), for: .normal)
        rewind.tintColor = .white
        rewind.addAction(UIAction { [weak self] _ in
            guard let self = self, let p = self.mediaPlayer else { return }
            p.time = VLCTime(int: max(0, p.time.intValue - 10000))
        }, for: .touchUpInside)
        let forward = UIButton(type: .system)
        forward.setImage(UIImage(systemName: "goforward.10", withConfiguration: UIImage.SymbolConfiguration(pointSize: 21)), for: .normal)
        forward.tintColor = .white
        forward.addAction(UIAction { [weak self] _ in
            guard let self = self, let p = self.mediaPlayer else { return }
            p.time = VLCTime(int: p.time.intValue + 10000)
        }, for: .touchUpInside)
        let subsButton = UIButton(type: .system)
        subsButton.setImage(UIImage(systemName: "captions.bubble",
            withConfiguration: UIImage.SymbolConfiguration(pointSize: 20)), for: .normal)
        subsButton.tintColor = .white
        subsButton.accessibilityLabel = "Subtitles"
        subsButton.addAction(UIAction { [weak self] _ in self?.subtitleMenu() },
                             for: .touchUpInside)
        let bottom = bottomBar
        [rewind, playButton, forward, seekSlider, timeLabel, subsButton].forEach { bottom.addArrangedSubview($0) }
        bottom.axis = .horizontal; bottom.spacing = 12; bottom.alignment = .center
        bottom.backgroundColor = UIColor.black.withAlphaComponent(0.62)
        bottom.layer.cornerRadius = 16
        bottom.isLayoutMarginsRelativeArrangement = true
        bottom.layoutMargins = UIEdgeInsets(top: 9, left: 12, bottom: 9, right: 12)
        indicator.textAlignment = .center
        indicator.backgroundColor = UIColor.black.withAlphaComponent(0.6)
        indicator.layer.cornerRadius = 10; indicator.clipsToBounds = true
        indicator.alpha = 0
        let volumeView = MPVolumeView(frame: CGRect(x: -100, y: -100, width: 10, height: 10))
        volumeView.alpha = 0.01
        view.addSubview(volumeView)
        DispatchQueue.main.async { [weak self] in
            self?.volumeSlider = volumeView.subviews.compactMap { $0 as? UISlider }.first
        }
        subtitleLabel.numberOfLines = 0
        subtitleLabel.textAlignment = .center
        subtitleLabel.textColor = .white
        subtitleLabel.font = .systemFont(ofSize: SubtitleStore.shared.fontSize, weight: .semibold)
        subtitleLabel.backgroundColor = UIColor.black.withAlphaComponent(0.55)
        subtitleLabel.layer.cornerRadius = 6
        subtitleLabel.clipsToBounds = true
        subtitleLabel.isUserInteractionEnabled = false
        indicator.isUserInteractionEnabled = false
        centerPlayButton.setImage(UIImage(systemName: "pause.fill",
            withConfiguration: UIImage.SymbolConfiguration(pointSize: 34)), for: .normal)
        centerPlayButton.tintColor = .white
        centerPlayButton.backgroundColor = UIColor.black.withAlphaComponent(0.45)
        centerPlayButton.layer.cornerRadius = 36
        centerPlayButton.addAction(UIAction { [weak self] _ in
            guard let self = self, let p = self.mediaPlayer else { return }
            if p.isPlaying { p.pause() } else { p.play() }
            self.updateIcon()
            self.scheduleHide()
        }, for: .touchUpInside)
        [top, bottom, indicator, subtitleLabel, centerPlayButton].forEach {
            $0.translatesAutoresizingMaskIntoConstraints = false; view.addSubview($0)
        }
        NSLayoutConstraint.activate([
            top.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 4),
            top.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 12),
            top.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -12),
            bottom.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 10),
            bottom.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -10),
            bottom.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -8),
            indicator.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            indicator.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            indicator.widthAnchor.constraint(greaterThanOrEqualToConstant: 150),
            indicator.heightAnchor.constraint(equalToConstant: 44),
            subtitleLabel.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 24),
            subtitleLabel.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -24),
            subtitleLabel.bottomAnchor.constraint(equalTo: bottom.topAnchor, constant: -14),
            centerPlayButton.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            centerPlayButton.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            centerPlayButton.widthAnchor.constraint(equalToConstant: 72),
            centerPlayButton.heightAnchor.constraint(equalToConstant: 72)
        ])
        let pan = UIPanGestureRecognizer(target: self, action: #selector(panGesture(_:)))
        pan.delegate = self
        pan.cancelsTouchesInView = false
        pan.delaysTouchesBegan = false
        pan.maximumNumberOfTouches = 1
        touchOverlay.addGestureRecognizer(pan)
        let tap = UITapGestureRecognizer(target: self, action: #selector(singleTap))
        tap.cancelsTouchesInView = false
        let doubleTap = UITapGestureRecognizer(target: self, action: #selector(doubleTap(_:)))
        doubleTap.numberOfTapsRequired = 2
        doubleTap.cancelsTouchesInView = false
        touchOverlay.addGestureRecognizer(doubleTap)
        touchOverlay.addGestureRecognizer(tap)
        applyAspect(aspectMode, announce: false)
        player.play()
        scheduleHide()
        if let pos = ProgressStore.shared.position(for: resumeKey), pos > 10 {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
                self?.mediaPlayer?.time = VLCTime(int: Int32(pos * 1000))
            }
        }
        timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            guard let self = self, let p = self.mediaPlayer else { return }
            let seconds = Double(p.time.intValue) / 1000.0
            let dur = Double(p.media?.length.intValue ?? 0) / 1000.0
            if dur > 0 {
                if !self.aspectAppliedAfterStart {
                    self.aspectAppliedAfterStart = true
                    self.applyAspect(self.aspectMode, announce: false)
                }
                if !self.isSeeking { self.seekSlider.value = Float(p.position) }
                self.timeLabel.text = "\(self.fmt(seconds)) / \(self.fmt(dur))"
                ProgressStore.shared.save(key: self.resumeKey, title: self.titleText,
                                          seconds: seconds, duration: dur,
                                          posterURL: self.posterURL)
            }
            if self.externalSubsActive, SubtitleStore.shared.enabled {
                let t = seconds - SubtitleStore.shared.delay
                self.subtitleLabel.text = SubtitleStore.shared.text(at: t)
            } else {
                self.subtitleLabel.text = nil
            }
            self.subtitleLabel.isHidden = (self.subtitleLabel.text ?? "").isEmpty
            self.updateIcon()
        }
    }
    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        if view.bounds.size != lastAspectBounds {
            lastAspectBounds = view.bounds.size
            applyAspect(aspectMode, announce: false)
        }
    }
    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        if let pan = gestureRecognizer as? UIPanGestureRecognizer {
            let v = pan.velocity(in: view)
            return abs(v.y) > abs(v.x)
        }
        return true
    }
    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        // Strip any recognizers VLCKit installed on its drawable and
        // make sure overlay + bars stay on top.
        func strip(_ v: UIView) {
            v.gestureRecognizers?.forEach { v.removeGestureRecognizer($0) }
            v.isUserInteractionEnabled = false
            v.subviews.forEach(strip)
        }
        strip(videoView)
        view.bringSubviewToFront(touchOverlay)
        view.bringSubviewToFront(topBar)
        view.bringSubviewToFront(bottomBar)
        view.bringSubviewToFront(centerPlayButton)
        view.bringSubviewToFront(subtitleLabel)
        view.bringSubviewToFront(indicator)
    }
    private func setControlsVisible(_ visible: Bool) {
        controlsVisible = visible
        [topBar, bottomBar, centerPlayButton].forEach {
            $0.isUserInteractionEnabled = visible
        }
        UIView.animate(withDuration: 0.25) {
            self.topBar.alpha = visible ? 1 : 0
            self.bottomBar.alpha = visible ? 1 : 0
            self.centerPlayButton.alpha = visible ? 1 : 0
        }
        if visible { scheduleHide() } else { hideWork?.cancel() }
    }
    private func scheduleHide() {
        hideWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self = self, self.mediaPlayer?.isPlaying == true,
                  !self.isSeeking, self.presentedViewController == nil else { return }
            self.setControlsVisible(false)
        }
        hideWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 4, execute: work)
    }
    @objc private func singleTap() { setControlsVisible(!controlsVisible) }
    @objc private func doubleTap(_ gesture: UITapGestureRecognizer) {
        guard let p = mediaPlayer else { return }
        let delta: Int32 = gesture.location(in: view).x < view.bounds.width / 2 ? -10000 : 10000
        p.time = VLCTime(int: max(0, p.time.intValue + delta))
        showIndicator(delta < 0 ? "−10s" : "+10s")
    }
    private func screenRatioString() -> String {
        let w = Int(view.bounds.width.rounded()), h = Int(view.bounds.height.rounded())
        guard w > 0, h > 0 else { return "16:9" }
        var a = w, b = h
        while b != 0 { let r = a % b; a = b; b = r }
        return "\(w / max(a, 1)):\(h / max(a, 1))"
    }
    private func screenRatioParts() -> (Int, Int) {
        let w = Int(view.bounds.width.rounded()), h = Int(view.bounds.height.rounded())
        guard w > 0, h > 0 else { return (16, 9) }
        var a = w, b = h
        while b != 0 { let r = a % b; a = b; b = r }
        return (w / max(a, 1), h / max(a, 1))
    }
    // Deterministic per mode via videoFitMode + crop + aspect + scale:
    // Fit=smaller/no crop, Fill=larger+crop screen, Stretch=larger+aspect
    // screen (distort), Original=none+scale 1, 16:9/4:3=smaller+crop ratio.
    private func applyAspect(_ option: String, announce: Bool = true) {
        aspectMode = option
        UserDefaults.standard.set(option, forKey: "CineFinder.aspectMode")
        aspectButton.setTitle(option, for: .normal)
        guard let p = mediaPlayer else { return }
        switch option {
        case "Fill":
            p.videoFitMode = .larger
            p.videoAspectRatio = nil
            let r = screenRatioParts()
            p.setCropRatioWithNumerator(UInt32(r.0), denominator: UInt32(r.1))
            p.scaleFactor = 0
        case "Stretch":
            p.videoFitMode = .larger
            p.setCropRatioWithNumerator(0, denominator: 0)
            p.videoAspectRatio = screenRatioString()
            p.scaleFactor = 0
        case "16:9":
            p.videoFitMode = .smaller
            p.videoAspectRatio = nil
            p.setCropRatioWithNumerator(16, denominator: 9)
            p.scaleFactor = 0
        case "4:3":
            p.videoFitMode = .smaller
            p.videoAspectRatio = nil
            p.setCropRatioWithNumerator(4, denominator: 3)
            p.scaleFactor = 0
        case "Original":
            p.videoFitMode = VLCMediaPlayer.VideoFitMode.none
            p.setCropRatioWithNumerator(0, denominator: 0)
            p.videoAspectRatio = nil
            p.scaleFactor = 1
        default: // Fit
            aspectMode = "Fit"
            p.videoFitMode = .smaller
            p.setCropRatioWithNumerator(0, denominator: 0)
            p.videoAspectRatio = nil
            p.scaleFactor = 0
        }
        aspectButton.setTitle(aspectMode, for: .normal)
        if announce { showIndicator("Aspect: " + aspectMode) }
    }
    private func subtitleMenu() {
        let store = SubtitleStore.shared
        let sheet = UIAlertController(
            title: "Subtitles",
            message: store.cues.isEmpty
                ? "No subtitles loaded. Load an .srt/.vtt file, or pick a language on the title page."
                : "\(store.label ?? "Loaded") · Size \(Int(store.fontSize)) · Delay \(String(format: "%.1f", store.delay))s",
            preferredStyle: .actionSheet)
        sheet.addAction(UIAlertAction(title: "Load subtitle file (.srt/.vtt)…", style: .default) { [weak self] _ in
            guard let self = self else { return }
            presentSubtitlePicker(from: self)
        })
        if !store.cues.isEmpty {
            sheet.addAction(UIAlertAction(
                title: store.enabled ? "Turn subtitles off" : "Turn subtitles on",
                style: .default) { _ in store.enabled.toggle() })
        }
        sheet.addAction(UIAlertAction(title: "Bigger text", style: .default) { [weak self] _ in
            store.fontSize = min(30, store.fontSize + 2)
            self?.subtitleLabel.font = .systemFont(ofSize: store.fontSize, weight: .semibold)
        })
        sheet.addAction(UIAlertAction(title: "Smaller text", style: .default) { [weak self] _ in
            store.fontSize = max(12, store.fontSize - 2)
            self?.subtitleLabel.font = .systemFont(ofSize: store.fontSize, weight: .semibold)
        })
        sheet.addAction(UIAlertAction(title: "Delay +0.5s", style: .default) { _ in
            store.delay += 0.5
        })
        sheet.addAction(UIAlertAction(title: "Delay −0.5s", style: .default) { _ in
            store.delay -= 0.5
        })
        sheet.addAction(UIAlertAction(title: "Reset delay", style: .default) { _ in
            store.delay = 0
        })
        sheet.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        sheet.popoverPresentationController?.sourceView = view
        present(sheet, animated: true)
    }
    func documentPicker(_ controller: UIDocumentPickerViewController,
                        didPickDocumentsAt urls: [URL]) {
        handleSubtitlePick(urls, owner: self)
    }
    func subtitleFileLoaded(_ ok: Bool, name: String) {
        showIndicator(ok ? "Subtitles: \(name)" : "Could not read that subtitle file")
        scheduleHide()
    }
    private func close() {
        if pipController?.isPictureInPictureActive == true {
            pipController?.stopPictureInPicture()
        }
        player.pause()
        dismiss(animated: true)
    }
    func pictureInPictureControllerWillStartPictureInPicture(
        _ controller: AVPictureInPictureController) {
        setControlsVisible(false)
    }
    func pictureInPictureControllerDidStopPictureInPicture(
        _ controller: AVPictureInPictureController) {
        setControlsVisible(true)
    }
}

#if canImport(VLCKit)
// MARK: - VLC player for MKV/AVI etc.

final class VLCPlayerViewController: UIViewController, UIGestureRecognizerDelegate,
    UIDocumentPickerDelegate, SubtitleFileLoading {
    private let url: URL
    private let titleText: String
    private let resumeKey: String
    private var mediaPlayer: VLCMediaPlayer?
    private var timer: Timer?
    private let videoView = UIView()
    private let playButton = UIButton(type: .system)
    private let aspectButton = UIButton(type: .system)
    private var aspectMode = UserDefaults.standard.string(forKey: "CineFinder.aspectMode") ?? "Fit"
    private var lastAspectBounds = CGSize.zero
    private var aspectAppliedAfterStart = false
    private let seekSlider = UISlider()
    private let timeLabel = makeLabel("0:00 / 0:00", size: 12, weight: .semibold)
    private let indicator = makeLabel("", size: 15, weight: .bold)
    private var isSeeking = false
    private var volumeSlider: UISlider?
    private let topBar = UIStackView()
    private let bottomBar = UIStackView()
    private let subtitleLabel = UILabel()
    private var controlsVisible = true
    private var hideWork: DispatchWorkItem?
    private var externalSubsActive = false
    private let touchOverlay = UIView()
    private let centerPlayButton = UIButton(type: .system)
    private let posterURL: String?

    init(url: URL, title: String, resumeKey: String, posterURL: String? = nil) {
        self.url = url; self.titleText = title; self.resumeKey = resumeKey
        self.posterURL = posterURL
        super.init(nibName: nil, bundle: nil)
        modalPresentationStyle = .fullScreen
    }
    required init?(coder: NSCoder) { fatalError() }
    override var prefersStatusBarHidden: Bool { true }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
        try? AVAudioSession.sharedInstance().setActive(true)
        videoView.backgroundColor = .black
        videoView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(videoView)
        NSLayoutConstraint.activate([
            videoView.topAnchor.constraint(equalTo: view.topAnchor),
            videoView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            videoView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            videoView.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
        // VLCKit's drawable must never eat touches.
        videoView.isUserInteractionEnabled = false
        touchOverlay.backgroundColor = .clear
        touchOverlay.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(touchOverlay)
        NSLayoutConstraint.activate([
            touchOverlay.topAnchor.constraint(equalTo: view.topAnchor),
            touchOverlay.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            touchOverlay.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            touchOverlay.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
        let player = VLCMediaPlayer()
        player.drawable = videoView
        player.media = VLCMedia(url: url)
        mediaPlayer = player

        let close = UIButton(type: .system)
        close.setImage(UIImage(systemName: "xmark",
            withConfiguration: UIImage.SymbolConfiguration(pointSize: 22)), for: .normal)
        close.tintColor = .white
        close.addAction(UIAction { [weak self] _ in
            self?.mediaPlayer?.stop()
            self?.timer?.invalidate()
            self?.dismiss(animated: true)
        }, for: .touchUpInside)
        let titleLabel = makeLabel(titleText, size: 15, weight: .bold)
        titleLabel.numberOfLines = 1
        titleLabel.lineBreakMode = .byTruncatingTail
        aspectButton.setTitle(aspectMode, for: .normal)
        aspectButton.setImage(UIImage(systemName: "aspectratio"), for: .normal)
        aspectButton.tintColor = .white
        aspectButton.setTitleColor(.white, for: .normal)
        aspectButton.titleLabel?.font = .systemFont(ofSize: 13, weight: .semibold)
        aspectButton.addTarget(self, action: #selector(chooseAspect), for: .touchUpInside)
        let top = topBar
        [close, titleLabel, UIView(), aspectButton].forEach { top.addArrangedSubview($0) }
        top.axis = .horizontal; top.spacing = 10; top.alignment = .center
        top.backgroundColor = UIColor.black.withAlphaComponent(0.58)
        top.layer.cornerRadius = 14
        top.isLayoutMarginsRelativeArrangement = true
        top.layoutMargins = UIEdgeInsets(top: 7, left: 10, bottom: 7, right: 10)

        playButton.setImage(UIImage(systemName: "pause.fill",
            withConfiguration: UIImage.SymbolConfiguration(pointSize: 30)), for: .normal)
        playButton.tintColor = .white
        playButton.addAction(UIAction { [weak self] _ in
            guard let self = self, let p = self.mediaPlayer else { return }
            if p.isPlaying { p.pause() } else { p.play() }
            self.updateIcon()
            self.scheduleHide()
        }, for: .touchUpInside)
        seekSlider.minimumValue = 0; seekSlider.maximumValue = 1
        seekSlider.minimumTrackTintColor = Theme.accent
        seekSlider.addTarget(self, action: #selector(sliderChanged), for: .valueChanged)
        seekSlider.addTarget(self, action: #selector(sliderEnded),
                             for: [.touchUpInside, .touchUpOutside, .touchCancel])
        let rewind = UIButton(type: .system)
        rewind.setImage(UIImage(systemName: "gobackward.10", withConfiguration: UIImage.SymbolConfiguration(pointSize: 21)), for: .normal)
        rewind.tintColor = .white
        rewind.addAction(UIAction { [weak self] _ in
            guard let self = self, let p = self.mediaPlayer else { return }
            p.time = VLCTime(int: max(0, p.time.intValue - 10000))
        }, for: .touchUpInside)
        let forward = UIButton(type: .system)
        forward.setImage(UIImage(systemName: "goforward.10", withConfiguration: UIImage.SymbolConfiguration(pointSize: 21)), for: .normal)
        forward.tintColor = .white
        forward.addAction(UIAction { [weak self] _ in
            guard let self = self, let p = self.mediaPlayer else { return }
            p.time = VLCTime(int: p.time.intValue + 10000)
        }, for: .touchUpInside)
        let subsButton = UIButton(type: .system)
        subsButton.setImage(UIImage(systemName: "captions.bubble",
            withConfiguration: UIImage.SymbolConfiguration(pointSize: 20)), for: .normal)
        subsButton.tintColor = .white
        subsButton.accessibilityLabel = "Subtitles"
        subsButton.addAction(UIAction { [weak self] _ in self?.subtitleMenu() },
                             for: .touchUpInside)
        let bottom = bottomBar
        [rewind, playButton, forward, seekSlider, timeLabel, subsButton].forEach { bottom.addArrangedSubview($0) }
        bottom.axis = .horizontal; bottom.spacing = 12; bottom.alignment = .center
        bottom.backgroundColor = UIColor.black.withAlphaComponent(0.62)
        bottom.layer.cornerRadius = 16
        bottom.isLayoutMarginsRelativeArrangement = true
        bottom.layoutMargins = UIEdgeInsets(top: 9, left: 12, bottom: 9, right: 12)
        indicator.textAlignment = .center
        indicator.backgroundColor = UIColor.black.withAlphaComponent(0.6)
        indicator.layer.cornerRadius = 10; indicator.clipsToBounds = true
        indicator.alpha = 0
        let volumeView = MPVolumeView(frame: CGRect(x: -100, y: -100, width: 10, height: 10))
        volumeView.alpha = 0.01
        view.addSubview(volumeView)
        DispatchQueue.main.async { [weak self] in
            self?.volumeSlider = volumeView.subviews.compactMap { $0 as? UISlider }.first
        }
        subtitleLabel.numberOfLines = 0
        subtitleLabel.textAlignment = .center
        subtitleLabel.textColor = .white
        subtitleLabel.font = .systemFont(ofSize: SubtitleStore.shared.fontSize, weight: .semibold)
        subtitleLabel.backgroundColor = UIColor.black.withAlphaComponent(0.55)
        subtitleLabel.layer.cornerRadius = 6
        subtitleLabel.clipsToBounds = true
        subtitleLabel.isUserInteractionEnabled = false
        indicator.isUserInteractionEnabled = false
        centerPlayButton.setImage(UIImage(systemName: "pause.fill",
            withConfiguration: UIImage.SymbolConfiguration(pointSize: 34)), for: .normal)
        centerPlayButton.tintColor = .white
        centerPlayButton.backgroundColor = UIColor.black.withAlphaComponent(0.45)
        centerPlayButton.layer.cornerRadius = 36
        centerPlayButton.addAction(UIAction { [weak self] _ in
            guard let self = self, let p = self.mediaPlayer else { return }
            if p.isPlaying { p.pause() } else { p.play() }
            self.updateIcon()
            self.scheduleHide()
        }, for: .touchUpInside)
        [top, bottom, indicator, subtitleLabel, centerPlayButton].forEach {
            $0.translatesAutoresizingMaskIntoConstraints = false; view.addSubview($0)
        }
        NSLayoutConstraint.activate([
            top.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 4),
            top.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 12),
            top.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -12),
            bottom.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 10),
            bottom.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -10),
            bottom.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -8),
            indicator.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            indicator.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            indicator.widthAnchor.constraint(greaterThanOrEqualToConstant: 150),
            indicator.heightAnchor.constraint(equalToConstant: 44),
            subtitleLabel.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 24),
            subtitleLabel.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -24),
            subtitleLabel.bottomAnchor.constraint(equalTo: bottom.topAnchor, constant: -14),
            centerPlayButton.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            centerPlayButton.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            centerPlayButton.widthAnchor.constraint(equalToConstant: 72),
            centerPlayButton.heightAnchor.constraint(equalToConstant: 72)
        ])
        let pan = UIPanGestureRecognizer(target: self, action: #selector(panGesture(_:)))
        pan.delegate = self
        pan.cancelsTouchesInView = false
        pan.delaysTouchesBegan = false
        pan.maximumNumberOfTouches = 1
        touchOverlay.addGestureRecognizer(pan)
        let tap = UITapGestureRecognizer(target: self, action: #selector(singleTap))
        tap.cancelsTouchesInView = false
        let doubleTap = UITapGestureRecognizer(target: self, action: #selector(doubleTap(_:)))
        doubleTap.numberOfTapsRequired = 2
        doubleTap.cancelsTouchesInView = false
        touchOverlay.addGestureRecognizer(doubleTap)
        touchOverlay.addGestureRecognizer(tap)
        applyAspect(aspectMode, announce: false)
        player.play()
        scheduleHide()
        if let pos = ProgressStore.shared.position(for: resumeKey), pos > 10 {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
                self?.mediaPlayer?.time = VLCTime(int: Int32(pos * 1000))
            }
        }
        timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            guard let self = self, let p = self.mediaPlayer else { return }
            let seconds = Double(p.time.intValue) / 1000.0
            let dur = Double(p.media?.length.intValue ?? 0) / 1000.0
            if dur > 0 {
                if !self.aspectAppliedAfterStart {
                    self.aspectAppliedAfterStart = true
                    self.applyAspect(self.aspectMode, announce: false)
                }
                if !self.isSeeking { self.seekSlider.value = Float(p.position) }
                self.timeLabel.text = "\(self.fmt(seconds)) / \(self.fmt(dur))"
                ProgressStore.shared.save(key: self.resumeKey, title: self.titleText,
                                          seconds: seconds, duration: dur,
                                          posterURL: self.posterURL)
            }
            if self.externalSubsActive, SubtitleStore.shared.enabled {
                let t = seconds - SubtitleStore.shared.delay
                self.subtitleLabel.text = SubtitleStore.shared.text(at: t)
            } else {
                self.subtitleLabel.text = nil
            }
            self.subtitleLabel.isHidden = (self.subtitleLabel.text ?? "").isEmpty
            self.updateIcon()
        }
    }
    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        if view.bounds.size != lastAspectBounds {
            lastAspectBounds = view.bounds.size
            applyAspect(aspectMode, announce: false)
        }
    }
    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        if let pan = gestureRecognizer as? UIPanGestureRecognizer {
            let v = pan.velocity(in: view)
            return abs(v.y) > abs(v.x)
        }
        return true
    }
    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        // Strip any recognizers VLCKit installed on its drawable and
        // make sure overlay + bars stay on top.
        func strip(_ v: UIView) {
            v.gestureRecognizers?.forEach { v.removeGestureRecognizer($0) }
            v.isUserInteractionEnabled = false
            v.subviews.forEach(strip)
        }
        strip(videoView)
        view.bringSubviewToFront(touchOverlay)
        view.bringSubviewToFront(topBar)
        view.bringSubviewToFront(bottomBar)
        view.bringSubviewToFront(centerPlayButton)
        view.bringSubviewToFront(subtitleLabel)
        view.bringSubviewToFront(indicator)
    }
    private func setControlsVisible(_ visible: Bool) {
        controlsVisible = visible
        [topBar, bottomBar, centerPlayButton].forEach {
            $0.isUserInteractionEnabled = visible
        }
        UIView.animate(withDuration: 0.25) {
            self.topBar.alpha = visible ? 1 : 0
            self.bottomBar.alpha = visible ? 1 : 0
            self.centerPlayButton.alpha = visible ? 1 : 0
        }
        if visible { scheduleHide() } else { hideWork?.cancel() }
    }
    private func scheduleHide() {
        hideWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self = self, self.mediaPlayer?.isPlaying == true,
                  !self.isSeeking, self.presentedViewController == nil else { return }
            self.setControlsVisible(false)
        }
        hideWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 4, execute: work)
    }
    @objc private func singleTap() { setControlsVisible(!controlsVisible) }
    @objc private func doubleTap(_ gesture: UITapGestureRecognizer) {
        guard let p = mediaPlayer else { return }
        let delta: Int32 = gesture.location(in: view).x < view.bounds.width / 2 ? -10000 : 10000
        p.time = VLCTime(int: max(0, p.time.intValue + delta))
        showIndicator(delta < 0 ? "−10s" : "+10s")
    }
    private func screenRatioString() -> String {
        let w = Int(view.bounds.width.rounded()), h = Int(view.bounds.height.rounded())
        guard w > 0, h > 0 else { return "16:9" }
        var a = w, b = h
        while b != 0 { let r = a % b; a = b; b = r }
        return "\(w / max(a, 1)):\(h / max(a, 1))"
    }
    private func screenRatioParts() -> (Int, Int) {
        let w = Int(view.bounds.width.rounded()), h = Int(view.bounds.height.rounded())
        guard w > 0, h > 0 else { return (16, 9) }
        var a = w, b = h
        while b != 0 { let r = a % b; a = b; b = r }
        return (w / max(a, 1), h / max(a, 1))
    }
    private func applyAspect(_ option: String, announce: Bool = true) {
        guard let p = mediaPlayer else { return }
        aspectMode = option
        switch option {
        case "Fill":
            p.videoAspectRatio = nil
            let r = screenRatioParts(); p.setCropRatioWithNumerator(UInt32(r.0), denominator: UInt32(r.1))
            p.scaleFactor = 0
        case "Stretch":
            p.setCropRatioWithNumerator(0, denominator: 0)
            p.videoAspectRatio = screenRatioString()
            p.scaleFactor = 0
        case "16:9":
            p.videoAspectRatio = nil; p.setCropRatioWithNumerator(16, denominator: 9); p.scaleFactor = 0
        case "4:3":
            p.videoAspectRatio = nil; p.setCropRatioWithNumerator(4, denominator: 3); p.scaleFactor = 0
        case "Original":
            p.setCropRatioWithNumerator(0, denominator: 0); p.videoAspectRatio = nil; p.scaleFactor = 1
        default: // Fit
            p.setCropRatioWithNumerator(0, denominator: 0); p.videoAspectRatio = nil; p.scaleFactor = 0
        }
        aspectButton.setTitle(option, for: .normal)
        if announce { showIndicator("Aspect: " + option) }
    }
    private func subtitleMenu() {
        scheduleHide()
        let store = SubtitleStore.shared
        let names = mediaPlayer?.media?.textTracks.map { $0.trackDescription ?? $0.language ?? "Subtitle track" } ?? []
        let current = -1
        let sheet = UIAlertController(
            title: "Subtitles",
            message: externalSubsActive
                ? "File: \(store.label ?? "") · Size \(Int(store.fontSize)) · Delay \(String(format: "%.1f", store.delay))s"
                : (names.isEmpty ? "No embedded subtitle tracks. Load an .srt/.vtt file."
                                 : "Embedded tracks in this file:"),
            preferredStyle: .actionSheet)
        sheet.addAction(UIAlertAction(title: "Off", style: .default) { [weak self] _ in
            self?.externalSubsActive = false
            store.enabled = false
            self?.subtitleLabel.text = nil
        })
        for (i, name) in names.enumerated() {
            let mark = (!externalSubsActive && i == current) ? "✓ " : ""
            sheet.addAction(UIAlertAction(title: mark + name, style: .default) { [weak self] _ in
                self?.externalSubsActive = false
                self?.subtitleLabel.text = nil
                self?.showIndicator("Embedded track: " + name)
            })
        }
        sheet.addAction(UIAlertAction(title: "Load subtitle file (.srt/.vtt)…", style: .default) { [weak self] _ in
            guard let self = self else { return }
            presentSubtitlePicker(from: self)
        })
        sheet.addAction(UIAlertAction(title: "Bigger text", style: .default) { [weak self] _ in
            store.fontSize = min(30, store.fontSize + 2)
            self?.subtitleLabel.font = .systemFont(ofSize: store.fontSize, weight: .semibold)
        })
        sheet.addAction(UIAlertAction(title: "Smaller text", style: .default) { [weak self] _ in
            store.fontSize = max(12, store.fontSize - 2)
            self?.subtitleLabel.font = .systemFont(ofSize: store.fontSize, weight: .semibold)
        })
        sheet.addAction(UIAlertAction(title: "Delay +0.5s", style: .default) { _ in store.delay += 0.5 })
        sheet.addAction(UIAlertAction(title: "Delay −0.5s", style: .default) { _ in store.delay -= 0.5 })
        sheet.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        sheet.popoverPresentationController?.sourceView = view
        present(sheet, animated: true)
    }
    func documentPicker(_ controller: UIDocumentPickerViewController,
                        didPickDocumentsAt urls: [URL]) {
        handleSubtitlePick(urls, owner: self)
    }
    func subtitleFileLoaded(_ ok: Bool, name: String) {
        if ok {
            externalSubsActive = true
            
        }
        showIndicator(ok ? "Subtitles: \(name)" : "Could not read that subtitle file")
        scheduleHide()
    }

    @objc private func chooseAspect() {
        let options = ["Fit", "Fill", "Stretch", "Original", "16:9", "4:3"]
        let sheet = UIAlertController(title: "Aspect ratio", message: "Fit = whole video · Fill/16:9/4:3 = crop · Stretch = distort · Original = native size.", preferredStyle: .actionSheet)
        for option in options {
            let label = ["Fill", "16:9", "4:3"].contains(option) ? option + " (crop)" : option
            sheet.addAction(UIAlertAction(title: option == aspectMode ? "✓ " + label : label, style: .default) { [weak self] _ in
                self?.applyAspect(option)
                self?.scheduleHide()
            })
        }
        sheet.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        sheet.popoverPresentationController?.sourceView = aspectButton
        sheet.popoverPresentationController?.sourceRect = aspectButton.bounds
        present(sheet, animated: true)
    }
    private func fmt(_ s: Double) -> String {
        let total = max(0, Int(s))
        if total >= 3600 {
            return String(format: "%d:%02d:%02d", total / 3600, (total % 3600) / 60, total % 60)
        }
        return String(format: "%d:%02d", total / 60, total % 60)
    }
    private func updateIcon() {
        let name = (mediaPlayer?.isPlaying == true) ? "pause.fill" : "play.fill"
        playButton.setImage(UIImage(systemName: name,
            withConfiguration: UIImage.SymbolConfiguration(pointSize: 30)), for: .normal)
        centerPlayButton.setImage(UIImage(systemName: name,
            withConfiguration: UIImage.SymbolConfiguration(pointSize: 34)), for: .normal)
    }
    @objc private func sliderChanged() { isSeeking = true }
    @objc private func sliderEnded() {
        mediaPlayer?.position = Double(seekSlider.value)
        isSeeking = false
        scheduleHide()
    }
    private var panStartValue: Float = 0
    private var panIsBrightness = true
    @objc private func panGesture(_ gesture: UIPanGestureRecognizer) {
        let location = gesture.location(in: view)
        switch gesture.state {
        case .began:
            panIsBrightness = location.x < view.bounds.width / 2
            panStartValue = panIsBrightness
                ? Float(UIScreen.main.brightness)
                : (volumeSlider?.value ?? AVAudioSession.sharedInstance().outputVolume)
        case .changed:
            let translation = gesture.translation(in: view)
            // Only vertical-dominant pans adjust brightness/volume; anything
            // else (taps, button presses, horizontal moves) is left alone.
            guard abs(translation.y) > 12, abs(translation.y) > abs(translation.x) else { return }
            let delta = Float(-translation.y / max(view.bounds.height, 1)) * 1.2
            let value = min(1, max(0, panStartValue + delta))
            if panIsBrightness {
                UIScreen.main.brightness = CGFloat(value)
                showIndicator("☀ \(Int(value * 100))%")
            } else {
                volumeSlider?.value = value
                volumeSlider?.sendActions(for: .valueChanged)
                showIndicator("🔊 \(Int(value * 100))%")
            }
        default: break
        }
    }
    private func showIndicator(_ text: String) {
        indicator.text = text
        indicator.alpha = 1
        UIView.animate(withDuration: 0.6, delay: 0.7, options: []) {
            self.indicator.alpha = 0
        }
    }
}
#endif

// MARK: - EPG (XMLTV)

struct EPGProgramme: Codable {
    let channel: String
    let start: Date
    let stop: Date
    let title: String
}

final class EPGStore {
    static let shared = EPGStore()
    private var cache: [String: [EPGProgramme]] = [:]
    private func fileURL(_ playlistID: String) -> URL {
        FileStore.folder("EPG").appendingPathComponent("\(playlistID).json")
    }
    func programmes(playlistID: String) -> [EPGProgramme] {
        if let cached = cache[playlistID] { return cached }
        guard let data = try? Data(contentsOf: fileURL(playlistID)),
              let v = try? JSONDecoder().decode([EPGProgramme].self, from: data) else { return [] }
        cache[playlistID] = v
        return v
    }
    func fetch(playlist: Playlist, completion: @escaping (Bool) -> Void) {
        guard let urlString = playlist.epgURL, let url = URL(string: urlString) else {
            completion(false); return
        }
        URLSession.shared.dataTask(with: url) { [weak self] data, _, _ in
            guard let data = data, data.count <= 30_000_000 else {
                DispatchQueue.main.async { completion(false) }; return
            }
            DispatchQueue.global(qos: .userInitiated).async {
                let parser = XMLTVParser()
                let programmes = parser.parse(data)
                if let encoded = try? JSONEncoder().encode(programmes) {
                    try? encoded.write(to: self?.fileURL(playlist.id) ?? URL(fileURLWithPath: "/dev/null"),
                                       options: .atomic)
                }
                DispatchQueue.main.async {
                    self?.cache[playlist.id] = programmes
                    completion(!programmes.isEmpty)
                }
            }
        }.resume()
    }
    private func normalized(_ s: String) -> String {
        s.lowercased().filter { $0.isLetter || $0.isNumber }
    }
    func nowNext(playlistID: String, channel: Channel) -> (now: EPGProgramme?, next: EPGProgramme?) {
        let all = programmes(playlistID: playlistID)
        guard !all.isEmpty else { return (nil, nil) }
        let ids = [channel.tvgId, channel.name].compactMap { $0 }.map { normalized($0) }
        let mine = all.filter { ids.contains(normalized($0.channel)) }
            .sorted { $0.start < $1.start }
        let now = Date()
        let current = mine.first { $0.start <= now && $0.stop > now }
        let next = mine.first { $0.start > now }
        return (current, next)
    }
}

final class XMLTVParser: NSObject, XMLParserDelegate {
    private var programmes: [EPGProgramme] = []
    private var currentChannel = ""
    private var currentStart: Date?
    private var currentStop: Date?
    private var currentTitle = ""
    private var inTitle = false
    private var textBuffer = ""
    private let formatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyyMMddHHmmss Z"
        return f
    }()
    private let formatterNoTZ: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyyMMddHHmmss"
        return f
    }()
    func parse(_ data: Data) -> [EPGProgramme] {
        let parser = XMLParser(data: data)
        parser.delegate = self
        parser.parse()
        // Keep only programmes around now (±12h / +48h) to bound size.
        let from = Date().addingTimeInterval(-12 * 3600)
        let to = Date().addingTimeInterval(48 * 3600)
        return Array(programmes.filter { $0.stop > from && $0.start < to }.prefix(60000))
    }
    private func date(_ s: String?) -> Date? {
        guard let s = s else { return nil }
        return formatter.date(from: s) ?? formatterNoTZ.date(from: s)
    }
    func parser(_ parser: XMLParser, didStartElement elementName: String,
                namespaceURI: String?, qualifiedName qName: String?,
                attributes attributeDict: [String: String]) {
        if elementName == "programme" {
            currentChannel = attributeDict["channel"] ?? ""
            currentStart = date(attributeDict["start"])
            currentStop = date(attributeDict["stop"])
            currentTitle = ""
        } else if elementName == "title" {
            inTitle = true; textBuffer = ""
        }
    }
    func parser(_ parser: XMLParser, foundCharacters string: String) {
        if inTitle { textBuffer += string }
    }
    func parser(_ parser: XMLParser, didEndElement elementName: String,
                namespaceURI: String?, qualifiedName qName: String?) {
        if elementName == "title" {
            inTitle = false
            if currentTitle.isEmpty {
                currentTitle = textBuffer.trimmingCharacters(in: .whitespacesAndNewlines)
            }
        } else if elementName == "programme",
                  let start = currentStart, let stop = currentStop,
                  !currentChannel.isEmpty, !currentTitle.isEmpty {
            programmes.append(EPGProgramme(channel: currentChannel, start: start,
                                           stop: stop, title: currentTitle))
        }
    }
}

final class GuideViewController: UITableViewController {
    private var playlist: Playlist
    init(playlist: Playlist) {
        self.playlist = playlist
        super.init(style: .plain)
        title = "Guide"
    }
    required init?(coder: NSCoder) { fatalError() }
    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.background
        tableView.backgroundColor = Theme.background
        navigationItem.rightBarButtonItem = UIBarButtonItem(
            image: UIImage(systemName: "arrow.clockwise"), style: .plain,
            target: self, action: #selector(refreshEPG))
        if EPGStore.shared.programmes(playlistID: playlist.id).isEmpty {
            refreshEPG()
        }
    }
    @objc private func refreshEPG() {
        if playlist.epgURL == nil {
            let alert = UIAlertController(title: "EPG Guide URL",
                message: "Paste the XMLTV guide URL for this playlist.", preferredStyle: .alert)
            alert.addTextField {
                $0.placeholder = "https://…/guide.xml"
                $0.keyboardType = .URL; $0.autocapitalizationType = .none
            }
            alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
            alert.addAction(UIAlertAction(title: "Save & Load", style: .default) { [weak self] _ in
                guard let self = self,
                      let text = alert.textFields?.first?.text?
                        .trimmingCharacters(in: .whitespaces), !text.isEmpty else { return }
                self.playlist.epgURL = text
                PlaylistStore.shared.add(self.playlist)
                self.loadEPG()
            })
            present(alert, animated: true)
        } else {
            loadEPG()
        }
    }
    private func loadEPG() {
        let spinner = UIActivityIndicatorView(style: .large)
        spinner.center = view.center; spinner.startAnimating(); view.addSubview(spinner)
        EPGStore.shared.fetch(playlist: playlist) { [weak self] ok in
            spinner.removeFromSuperview()
            self?.tableView.reloadData()
            if !ok {
                let a = UIAlertController(title: "EPG",
                    message: "Could not load guide data. Check the XMLTV URL.",
                    preferredStyle: .alert)
                a.addAction(UIAlertAction(title: "OK", style: .default))
                self?.present(a, animated: true)
            }
        }
    }
    override func tableView(_ t: UITableView, numberOfRowsInSection s: Int) -> Int {
        max(playlist.channels.count, 1)
    }
    override func tableView(_ t: UITableView, cellForRowAt ip: IndexPath) -> UITableViewCell {
        let cell = t.dequeueReusableCell(withIdentifier: "cell")
            ?? UITableViewCell(style: .subtitle, reuseIdentifier: "cell")
        cell.backgroundColor = Theme.background
        cell.textLabel?.textColor = .white
        cell.detailTextLabel?.textColor = Theme.secondary
        cell.detailTextLabel?.numberOfLines = 2
        guard ip.row < playlist.channels.count else {
            cell.textLabel?.text = "No channels"
            cell.detailTextLabel?.text = nil
            return cell
        }
        let ch = playlist.channels[ip.row]
        cell.textLabel?.text = ch.name
        let guide = EPGStore.shared.nowNext(playlistID: playlist.id, channel: ch)
        let timeFmt = DateFormatter()
        timeFmt.timeStyle = .short
        var lines = [String]()
        if let now = guide.now {
            lines.append("Now \(timeFmt.string(from: now.start)): \(now.title)")
        }
        if let next = guide.next {
            lines.append("Next \(timeFmt.string(from: next.start)): \(next.title)")
        }
        cell.detailTextLabel?.text = lines.isEmpty ? "No guide data" : lines.joined(separator: "\n")
        return cell
    }
    override func tableView(_ t: UITableView, didSelectRowAt ip: IndexPath) {
        guard ip.row < playlist.channels.count,
              let url = URL(string: playlist.channels[ip.row].url) else { return }
        PlayerPresenter.play(url: url, title: playlist.channels[ip.row].name,
                             from: self, resumeKey: "live:\(playlist.channels[ip.row].url)")
    }
}

// MARK: - TMDB catalogue (optional, user's own API key)

enum TMDBClient {
    static var apiKey: String { ServerSettings.get("tmdbKey") }
    static var isConfigured: Bool { !apiKey.isEmpty }

    private static func request(_ path: String) -> URLRequest? {
        let key = apiKey
        guard !key.isEmpty else { return nil }
        // Long JWT-like values are v4 read access tokens; short hex is a v3 key.
        let isToken = key.contains(".") && key.count > 40
        var urlString = "https://api.themoviedb.org/3/\(path)"
        if !isToken {
            urlString += (path.contains("?") ? "&" : "?") + "api_key=\(key)"
        }
        guard let url = URL(string: urlString) else { return nil }
        var req = URLRequest(url: url)
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        if isToken {
            req.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        }
        return req
    }

    private static let genreNames: [Int: String] = [
        28: "Action", 12: "Adventure", 16: "Animation", 35: "Comedy",
        80: "Crime", 99: "Documentary", 18: "Drama", 10751: "Family",
        14: "Fantasy", 36: "History", 27: "Horror", 10402: "Music",
        9648: "Mystery", 10749: "Romance", 878: "Sci-Fi", 10770: "TV Movie",
        53: "Thriller", 10752: "War", 37: "Western", 10759: "Action & Adventure",
        10762: "Kids", 10763: "News", 10764: "Reality", 10765: "Sci-Fi & Fantasy",
        10766: "Soap", 10767: "Talk", 10768: "War & Politics"
    ]

    private static func mapItem(_ raw: [String: Any], type: String) -> MediaItem? {
        guard let tmdbId = raw["id"] as? Int else { return nil }
        let name = (raw["title"] as? String) ?? (raw["name"] as? String) ?? "Untitled"
        let date = (raw["release_date"] as? String) ?? (raw["first_air_date"] as? String) ?? ""
        let rating = raw["vote_average"] as? Double
        let genreIds = raw["genre_ids"] as? [Int] ?? []
        var dict: [String: Any] = [
            "id": "tmdb:\(type):\(tmdbId)",
            "type": type,
            "name": name,
            "year": String(date.prefix(4)),
            "genres": genreIds.compactMap { genreNames[$0] }
        ]
        if let poster = raw["poster_path"] as? String {
            dict["poster"] = "https://image.tmdb.org/t/p/w500\(poster)"
        }
        if let backdrop = raw["backdrop_path"] as? String {
            dict["background"] = "https://image.tmdb.org/t/p/original\(backdrop)"
        }
        if let overview = raw["overview"] as? String { dict["description"] = overview }
        if let rating = rating, rating > 0 {
            dict["imdbRating"] = String(format: "%.1f", rating)
        }
        guard let data = try? JSONSerialization.data(withJSONObject: dict),
              var item = try? JSONDecoder().decode(MediaItem.self, from: data) else { return nil }
        item.tmdbId = tmdbId
        return item
    }

    static func list(_ path: String, type: String,
                     completion: @escaping ([MediaItem]) -> Void) {
        guard let req = request(path) else { completion([]); return }
        fetchJSON(req) { obj in
            let results = (obj as? [String: Any])?["results"] as? [[String: Any]] ?? []
            completion(results.compactMap { mapItem($0, type: type) })
        }
    }

    /// Home rows from TMDB. Empty result => caller falls back to Cinemeta.
    static func homeRows(completion: @escaping ([HomeRow], [MediaItem]) -> Void) {
        guard isConfigured else { completion([], []); return }
        let specs: [(title: String, path: String, type: String)] = [
            ("Trending Movies", "trending/movie/week", "movie"),
            ("Trending Series", "trending/tv/week", "series"),
            ("Popular Movies", "movie/popular", "movie"),
            ("Popular Series", "tv/popular", "series"),
            ("Top Rated Movies", "movie/top_rated", "movie"),
            ("Coming Soon", "movie/upcoming", "movie"),
            ("Top Rated Series", "tv/top_rated", "series")
        ]
        let group = DispatchGroup()
        let lock = NSLock()
        var byTitle: [String: [MediaItem]] = [:]
        for spec in specs {
            group.enter()
            list(spec.path, type: spec.type) { items in
                lock.lock(); byTitle[spec.title] = items; lock.unlock()
                group.leave()
            }
        }
        group.notify(queue: .main) {
            var rows: [HomeRow] = []
            for spec in specs {
                if let items = byTitle[spec.title], !items.isEmpty {
                    rows.append(HomeRow(title: spec.title, items: items))
                }
            }
            let hero = Array((byTitle["Trending Movies"] ?? [])
                .filter { $0.background != nil }.prefix(5))
            completion(rows, hero)
        }
    }

    /// Resolve a TMDB item to its IMDb id for Cinemeta meta/providers.
    static func resolveIMDbId(_ item: MediaItem, completion: @escaping (String?) -> Void) {
        guard let tmdbId = item.tmdbId else { completion(nil); return }
        let kind = (item.type ?? "movie") == "series" ? "tv" : "movie"
        guard let req = request("\(kind)/\(tmdbId)/external_ids") else {
            completion(nil); return
        }
        fetchJSON(req) { obj in
            let imdb = (obj as? [String: Any])?["imdb_id"] as? String
            completion((imdb?.isEmpty == false) ? imdb : nil)
        }
    }
}
