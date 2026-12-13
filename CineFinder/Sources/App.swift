import UIKit
import AVKit
import SafariServices

// MARK: - App

@main
final class AppDelegate: UIResponder, UIApplicationDelegate {
    var window: UIWindow?
    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        let window = UIWindow(frame: UIScreen.main.bounds)
        window.overrideUserInterfaceStyle = .dark
        window.tintColor = Theme.accent
        let tabs = UITabBarController()
        tabs.tabBar.tintColor = Theme.accent
        tabs.tabBar.unselectedItemTintColor = UIColor.white.withAlphaComponent(0.55)
        tabs.tabBar.isTranslucent = true
        let tabAppearance = UITabBarAppearance()
        tabAppearance.configureWithDefaultBackground()
        tabAppearance.backgroundColor = Theme.background.withAlphaComponent(0.88)
        tabAppearance.backgroundEffect = UIBlurEffect(style: .dark)
        tabs.tabBar.standardAppearance = tabAppearance
        if #available(iOS 15.0, *) { tabs.tabBar.scrollEdgeAppearance = tabAppearance }
        window.rootViewController = tabs
        window.makeKeyAndVisible()
        self.window = window
        CloudSync.pull()
        rebuildTabs()
        NotificationCenter.default.addObserver(
            forName: .cineTabsChanged, object: nil, queue: .main) { [weak self] _ in
            self?.rebuildTabs()
        }
        EpisodeNotifier.checkFavorites()
        _ = DownloadManager.shared
        if AppSettings.profiles.count > 1, !AppSettings.hasPIN {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
                self?.presentProfilePicker()
            }
        }
        if AppSettings.hasPIN {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
                self?.presentPINLock()
            }
        }
        return true
    }
    func rebuildTabs() {
        guard let tabs = window?.rootViewController as? UITabBarController else { return }
        var controllers: [UIViewController] = [
            nav(HomeViewController(), title: "Home", icon: "house.fill"),
            nav(SearchViewController(), title: "Search", icon: "magnifyingglass")
        ]
        if !AppSettings.kidsMode {
            controllers.append(nav(LiveViewController(), title: "Live TV", icon: "tv.fill"))
        }
        controllers.append(nav(DownloadsViewController(), title: "Downloads",
                               icon: "arrow.down.circle.fill"))
        controllers.append(nav(Library2ViewController(), title: "Library", icon: "heart.fill"))
        if !AppSettings.kidsMode {
            controllers.append(nav(AddonManagerViewController(),
                                   title: "Providers", icon: "puzzlepiece.extension.fill"))
        }
        tabs.viewControllers = controllers
    }
    func presentProfilePicker() {
        guard let root = window?.rootViewController,
              root.presentedViewController == nil else { return }
        let picker = ProfilePickerViewController()
        picker.modalPresentationStyle = .fullScreen
        root.present(picker, animated: true)
    }
    private var pinPresented = false
    func presentPINLock() {
        guard AppSettings.hasPIN, !pinPresented,
              let root = window?.rootViewController else { return }
        pinPresented = true
        let lock = PINLockViewController()
        lock.modalPresentationStyle = .fullScreen
        lock.isModalInPresentation = true
        lock.onUnlock = { [weak self] in
            self?.pinPresented = false
            if AppSettings.profiles.count > 1 { self?.presentProfilePicker() }
        }
        root.present(lock, animated: false)
    }
    func application(_ application: UIApplication,
                     handleEventsForBackgroundURLSession identifier: String,
                     completionHandler: @escaping () -> Void) {
        DownloadManager.shared.backgroundCompletionHandler = completionHandler
    }
    func applicationDidEnterBackground(_ application: UIApplication) {
        CloudSync.push()
    }
    func applicationWillEnterForeground(_ application: UIApplication) {
        EpisodeNotifier.checkFavorites()
        presentPINLock()
    }
    private func nav(_ vc: UIViewController, title: String, icon: String) -> UINavigationController {
        vc.title = title
        let n = UINavigationController(rootViewController: vc)
        n.tabBarItem = UITabBarItem(title: title, image: UIImage(systemName: icon), tag: 0)
        n.navigationBar.prefersLargeTitles = true
        let appearance = UINavigationBarAppearance()
        appearance.configureWithTransparentBackground()
        appearance.backgroundColor = Theme.background.withAlphaComponent(0.72)
        appearance.backgroundEffect = UIBlurEffect(style: .dark)
        appearance.titleTextAttributes = [.foregroundColor: UIColor.white]
        appearance.largeTitleTextAttributes = [.foregroundColor: UIColor.white]
        n.navigationBar.standardAppearance = appearance
        n.navigationBar.scrollEdgeAppearance = appearance
        if #available(iOS 15.0, *) {
            n.navigationBar.compactAppearance = appearance
        }
        n.navigationBar.tintColor = Theme.accent
        return n
    }
}

enum Theme {
    static let background = UIColor(red: 0.03, green: 0.03, blue: 0.06, alpha: 1)
    static let card = UIColor(red: 0.10, green: 0.10, blue: 0.15, alpha: 1)
    static let accent = UIColor(red: 0.88, green: 0.16, blue: 0.28, alpha: 1)
    static let accent2 = UIColor(red: 0.45, green: 0.35, blue: 1.0, alpha: 1)
    static let secondary = UIColor(white: 0.72, alpha: 1)
}

// MARK: - Flexible decoding helpers

private func flexString(_ c: KeyedDecodingContainer<MediaItem.CodingKeys>, _ key: MediaItem.CodingKeys) -> String? {
    if let s = try? c.decodeIfPresent(String.self, forKey: key), !s.isEmpty { return s }
    if let i = try? c.decodeIfPresent(Int.self, forKey: key) { return String(i) }
    if let d = try? c.decodeIfPresent(Double.self, forKey: key) { return String(d) }
    return nil
}
private func flexStrings(_ c: KeyedDecodingContainer<MediaItem.CodingKeys>, _ key: MediaItem.CodingKeys) -> [String] {
    if let a = try? c.decodeIfPresent([String].self, forKey: key) { return a }
    if let s = try? c.decodeIfPresent(String.self, forKey: key), !s.isEmpty { return [s] }
    return []
}

struct Episode: Decodable {
    let id: String
    let name: String?
    let season: Int?
    let episode: Int?
    let released: String?
    let thumbnail: String?
    let description: String?
    enum CodingKeys: String, CodingKey { case id, name, title, season, episode, number, released, firstAired, thumbnail, description, overview }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = (try? c.decode(String.self, forKey: .id)) ?? ""
        name = (try? c.decodeIfPresent(String.self, forKey: .name)) ?? (try? c.decodeIfPresent(String.self, forKey: .title)) ?? nil
        season = (try? c.decodeIfPresent(Int.self, forKey: .season)) ?? nil
        episode = (try? c.decodeIfPresent(Int.self, forKey: .episode)) ?? (try? c.decodeIfPresent(Int.self, forKey: .number)) ?? nil
        released = (try? c.decodeIfPresent(String.self, forKey: .released)) ?? (try? c.decodeIfPresent(String.self, forKey: .firstAired)) ?? nil
        thumbnail = (try? c.decodeIfPresent(String.self, forKey: .thumbnail)) ?? nil
        description = (try? c.decodeIfPresent(String.self, forKey: .description)) ?? (try? c.decodeIfPresent(String.self, forKey: .overview)) ?? nil
    }
    var label: String {
        let s = season ?? 0, e = episode ?? 0
        return "S\(s) E\(e)" + (name.map { " · \($0)" } ?? "")
    }
}

struct MediaItem: Codable, Equatable {
    let id: String
    let type: String?
    let name: String
    let poster: String?
    let background: String?
    let description: String?
    let releaseInfo: String?
    let year: String?
    let imdbRating: String?
    let genres: [String]
    let runtime: String?
    let director: [String]
    let cast: [String]
    var videos: [Episode]?
    var trailerId: String?
    var tmdbId: Int?

    static func == (a: MediaItem, b: MediaItem) -> Bool { a.id == b.id && a.type == b.type }

    enum CodingKeys: String, CodingKey {
        case id, imdb_id, type, name, poster, background, description, releaseInfo, year
        case imdbRating, genres, genre, runtime, director, cast, videos, trailerStreams, tmdbId
    }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = flexString(c, .id) ?? flexString(c, .imdb_id) ?? ""
        type = flexString(c, .type)
        name = flexString(c, .name) ?? "Untitled"
        poster = flexString(c, .poster)
        background = flexString(c, .background)
        description = flexString(c, .description)
        releaseInfo = flexString(c, .releaseInfo)
        year = flexString(c, .year) ?? releaseInfo
        imdbRating = flexString(c, .imdbRating)
        let g = flexStrings(c, .genres)
        genres = g.isEmpty ? flexStrings(c, .genre) : g
        runtime = flexString(c, .runtime)
        director = flexStrings(c, .director)
        cast = flexStrings(c, .cast)
        videos = try? c.decodeIfPresent([Lossy<Episode>].self, forKey: .videos)?.compactMap { $0.value } ?? nil
        let trailers = (try? c.decodeIfPresent([TrailerStream].self, forKey: .trailerStreams)) ?? nil
        trailerId = trailers?.first?.ytId
        tmdbId = (try? c.decodeIfPresent(Int.self, forKey: .tmdbId)) ?? nil
    }
    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encodeIfPresent(type, forKey: .type)
        try c.encode(name, forKey: .name)
        try c.encodeIfPresent(poster, forKey: .poster)
        try c.encodeIfPresent(background, forKey: .background)
        try c.encodeIfPresent(description, forKey: .description)
        try c.encodeIfPresent(releaseInfo, forKey: .releaseInfo)
        try c.encodeIfPresent(year, forKey: .year)
        try c.encodeIfPresent(imdbRating, forKey: .imdbRating)
        try c.encode(genres, forKey: .genres)
        try c.encodeIfPresent(runtime, forKey: .runtime)
        try c.encode(director, forKey: .director)
        try c.encode(cast, forKey: .cast)
        try c.encodeIfPresent(tmdbId, forKey: .tmdbId)
    }
    var yearText: String? {
        guard let y = year ?? releaseInfo, !y.isEmpty else { return nil }
        return String(y.prefix(4))
    }
    var ratingText: String? {
        guard let r = imdbRating, !r.isEmpty, r != "0" else { return nil }
        return r
    }
}

struct TrailerStream: Decodable { let ytId: String?; let title: String? }

struct Lossy<T: Decodable>: Decodable {
    let value: T?
    init(from decoder: Decoder) throws { value = try? T(from: decoder) }
}

struct CatalogResponse: Decodable {
    let metas: [MediaItem]
    enum CodingKeys: String, CodingKey { case metas }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let raw = (try? c.decodeIfPresent([Lossy<MediaItem>].self, forKey: .metas)) ?? nil
        metas = (raw ?? []).compactMap { $0.value }.filter { !$0.id.isEmpty }
    }
}
struct MetaResponse: Decodable { let meta: MediaItem? }

struct StreamItem: Decodable {
    let name: String?
    let title: String?
    let url: String?
    let externalUrl: String?
    let infoHash: String?
    let ytId: String?
    var addonName: String = ""
    enum CodingKeys: String, CodingKey { case name, title, url, externalUrl, infoHash, ytId }
    var displayTitle: String {
        let t = (title?.isEmpty == false) ? title! : ((name?.isEmpty == false) ? name! : "Stream")
        return t.replacingOccurrences(of: "\n", with: " · ")
    }
    var kindText: String {
        if url != nil { return "Direct stream" }
        if externalUrl != nil { return "External link" }
        if infoHash != nil { return "Torrent (unsupported)" }
        if ytId != nil { return "YouTube (unsupported)" }
        return "Unsupported"
    }
}
struct StreamResponse: Decodable {
    let streams: [StreamItem]
    enum CodingKeys: String, CodingKey { case streams }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let raw = (try? c.decodeIfPresent([Lossy<StreamItem>].self, forKey: .streams)) ?? nil
        streams = (raw ?? []).compactMap { $0.value }
    }
}

struct ManifestResource: Decodable {
    let name: String
    let types: [String]
    let idPrefixes: [String]
    enum CodingKeys: String, CodingKey { case name, types, idPrefixes }
    init(from decoder: Decoder) throws {
        if let c = try? decoder.container(keyedBy: CodingKeys.self),
           let n = try? c.decode(String.self, forKey: .name) {
            name = n
            types = (try? c.decodeIfPresent([String].self, forKey: .types)) ?? nil ?? []
            idPrefixes = (try? c.decodeIfPresent([String].self, forKey: .idPrefixes)) ?? nil ?? []
        } else {
            let c = try decoder.singleValueContainer()
            name = (try? c.decode(String.self)) ?? ""
            types = []; idPrefixes = []
        }
    }
}

struct AddonManifest: Decodable {
    let id: String
    let name: String
    let description: String?
    let resources: [ManifestResource]?
    let types: [String]?
    let idPrefixes: [String]?
    enum CodingKeys: String, CodingKey { case id, name, description, resources, types, idPrefixes }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = (try? c.decode(String.self, forKey: .id)) ?? UUID().uuidString
        name = (try? c.decode(String.self, forKey: .name)) ?? "Provider"
        description = (try? c.decodeIfPresent(String.self, forKey: .description)) ?? nil
        resources = (try? c.decodeIfPresent([Lossy<ManifestResource>].self, forKey: .resources))??.compactMap { $0.value }
        types = (try? c.decodeIfPresent([String].self, forKey: .types)) ?? nil
        idPrefixes = (try? c.decodeIfPresent([String].self, forKey: .idPrefixes)) ?? nil
    }
}

struct InstalledAddon: Codable, Equatable {
    let id: String
    let name: String
    let manifestURL: String
    let transportURL: String
    let resources: [String]
    let types: [String]
    let idPrefixes: [String]
}

enum CineError: LocalizedError {
    case invalidURL, badResponse, noData, invalidManifest(String)
    var errorDescription: String? {
        switch self {
        case .invalidURL: return "The provider URL is not valid."
        case .badResponse: return "The server returned an unexpected response."
        case .noData: return "No results were returned."
        case .invalidManifest(let r): return "This provider cannot be added: \(r)"
        }
    }
}

// MARK: - Client

final class StremioClient {
    static let shared = StremioClient()
    private let base = "https://v3-cinemeta.strem.io"
    private let session: URLSession = {
        let c = URLSessionConfiguration.default
        c.timeoutIntervalForRequest = 20
        c.timeoutIntervalForResource = 35
        return URLSession(configuration: c)
    }()

    private func encodeExtra(_ value: String) -> String {
        var allowed = CharacterSet.urlPathAllowed
        allowed.remove(charactersIn: "/?=&")
        return value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
    }

    func catalog(type: String, extra: String? = nil, completion: @escaping (Result<[MediaItem], Error>) -> Void) {
        var path = "\(base)/catalog/\(type)/top"
        if let extra = extra, !extra.isEmpty { path += "/\(extra)" }
        path += ".json"
        guard let url = URL(string: path) else { completion(.failure(CineError.invalidURL)); return }
        get(url) { (r: Result<CatalogResponse, Error>) in completion(r.map { $0.metas }) }
    }
    func search(type: String, query: String, skip: Int = 0, completion: @escaping (Result<[MediaItem], Error>) -> Void) {
        var extra = "search=\(encodeExtra(query))"
        if skip > 0 { extra += "&skip=\(skip)" }
        catalog(type: type, extra: extra, completion: completion)
    }
    func genre(_ genre: String, completion: @escaping (Result<[MediaItem], Error>) -> Void) {
        catalog(type: "movie", extra: "genre=\(encodeExtra(genre))", completion: completion)
    }
    func metadata(type: String, id: String, completion: @escaping (Result<MediaItem, Error>) -> Void) {
        guard let url = URL(string: "\(base)/meta/\(type)/\(encodeExtra(id)).json") else {
            completion(.failure(CineError.invalidURL)); return
        }
        get(url) { (r: Result<MetaResponse, Error>) in
            switch r {
            case .success(let resp):
                if let m = resp.meta { completion(.success(m)) } else { completion(.failure(CineError.noData)) }
            case .failure(let e): completion(.failure(e))
            }
        }
    }
    func installAddon(manifestURL: URL, completion: @escaping (Result<InstalledAddon, Error>) -> Void) {
        guard manifestURL.scheme?.lowercased() == "https" else {
            completion(.failure(CineError.invalidManifest("Use an HTTPS manifest URL."))); return
        }
        get(manifestURL) { (r: Result<AddonManifest, Error>) in
            switch r {
            case .failure(let e): completion(.failure(e))
            case .success(let manifest):
                let resources = manifest.resources ?? []
                guard resources.contains(where: { $0.name == "stream" || $0.name == "subtitles" }) else {
                    completion(.failure(CineError.invalidManifest("It does not provide stream or subtitle results."))); return
                }
                var types = Set(manifest.types ?? [])
                var prefixes = Set(manifest.idPrefixes ?? [])
                for res in resources where res.name == "stream" {
                    types.formUnion(res.types); prefixes.formUnion(res.idPrefixes)
                }
                let baseURL = manifestURL.lastPathComponent == "manifest.json"
                    ? manifestURL.deletingLastPathComponent() : manifestURL
                completion(.success(InstalledAddon(
                    id: manifest.id, name: manifest.name,
                    manifestURL: manifestURL.absoluteString,
                    transportURL: baseURL.absoluteString,
                    resources: resources.map { $0.name },
                    types: Array(types), idPrefixes: Array(prefixes))))
            }
        }
    }
    func streams(type: String, id: String, addons: [InstalledAddon],
                 completion: @escaping ([StreamItem]) -> Void) {
        let compatible = addons.filter {
            $0.resources.contains("stream") &&
            ($0.types.isEmpty || $0.types.contains(type)) &&
            ($0.idPrefixes.isEmpty || $0.idPrefixes.contains(where: { id.hasPrefix($0) }))
        }
        guard !compatible.isEmpty else { completion([]); return }
        let group = DispatchGroup(); let lock = NSLock()
        var all = [StreamItem]()
        for addon in compatible {
            var transport = addon.transportURL
            if !transport.hasSuffix("/") { transport += "/" }
            guard let url = URL(string: "\(transport)stream/\(type)/\(id).json") else { continue }
            group.enter()
            get(url) { (r: Result<StreamResponse, Error>) in
                if case .success(let resp) = r {
                    lock.lock()
                    all.append(contentsOf: resp.streams.map { var s = $0; s.addonName = addon.name; return s })
                    lock.unlock()
                }
                group.leave()
            }
        }
        group.notify(queue: .main) { completion(all) }
    }
    private func get<T: Decodable>(_ url: URL, completion: @escaping (Result<T, Error>) -> Void) {
        var request = URLRequest(url: url)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        session.dataTask(with: request) { data, response, error in
            if let error = error { DispatchQueue.main.async { completion(.failure(error)) }; return }
            guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode),
                  let data = data else {
                DispatchQueue.main.async { completion(.failure(CineError.badResponse)) }; return
            }
            do {
                let value = try JSONDecoder().decode(T.self, from: data)
                DispatchQueue.main.async { completion(.success(value)) }
            } catch { DispatchQueue.main.async { completion(.failure(error)) } }
        }.resume()
    }
}

// MARK: - Stores

final class AddonStore {
    static let shared = AddonStore()
    private let key = "CineFinder.installedAddons"
    private let disabledKey = "CineFinder.disabledAddonIDs"
    var addons: [InstalledAddon] {
        get {
            guard let data = UserDefaults.standard.data(forKey: key),
                  let v = try? JSONDecoder().decode([InstalledAddon].self, from: data) else { return [] }
            return v
        }
        set { if let d = try? JSONEncoder().encode(newValue) { UserDefaults.standard.set(d, forKey: key) } }
    }
    var disabledIDs: Set<String> {
        get { Set(UserDefaults.standard.stringArray(forKey: disabledKey) ?? []) }
        set { UserDefaults.standard.set(Array(newValue), forKey: disabledKey) }
    }
    var enabledAddons: [InstalledAddon] { addons.filter { !disabledIDs.contains($0.id) } }
    func setEnabled(_ enabled: Bool, id: String) {
        var ids = disabledIDs
        if enabled { ids.remove(id) } else { ids.insert(id) }
        disabledIDs = ids
    }
    func add(_ a: InstalledAddon) { addons = addons.filter { $0.id != a.id } + [a]; setEnabled(true, id: a.id) }
    func remove(at i: Int) {
        var l = addons; guard l.indices.contains(i) else { return }
        let removed = l.remove(at: i); addons = l; setEnabled(true, id: removed.id)
    }
}

final class LibraryStore {
    static let shared = LibraryStore()
    private func load(_ key: String) -> [MediaItem] {
        guard let d = UserDefaults.standard.data(forKey: key),
              let v = try? JSONDecoder().decode([MediaItem].self, from: d) else { return [] }
        return v
    }
    private func save(_ items: [MediaItem], _ key: String) {
        if let d = try? JSONEncoder().encode(items) { UserDefaults.standard.set(d, forKey: key) }
        CloudSync.push()
    }
    private var favKey: String {
        let id = AppSettings.currentProfile.id
        return id == "main" ? "CineFinder.favorites" : "CineFinder.favorites.\(id)"
    }
    private var histKey: String {
        let id = AppSettings.currentProfile.id
        return id == "main" ? "CineFinder.history" : "CineFinder.history.\(id)"
    }
    var favorites: [MediaItem] { load(favKey) }
    var history: [MediaItem] { load(histKey) }
    func isFavorite(_ item: MediaItem) -> Bool { favorites.contains(item) }
    @discardableResult func toggleFavorite(_ item: MediaItem) -> Bool {
        var list = favorites
        if let i = list.firstIndex(of: item) { list.remove(at: i); save(list, favKey); return false }
        list.insert(item, at: 0); save(list, favKey); return true
    }
    func recordHistory(_ item: MediaItem) {
        var list = history.filter { $0 != item }
        list.insert(item, at: 0)
        save(Array(list.prefix(50)), histKey)
    }
}

// MARK: - Images

final class ImageLoader {
    static let shared = ImageLoader()
    private let cache = NSCache<NSString, UIImage>()
    func load(_ urlString: String?, into imageView: UIImageView) {
        imageView.image = nil
        imageView.backgroundColor = Theme.card
        guard let s = upgradedImageURL(urlString), let url = URL(string: s) else { return }
        if let img = cache.object(forKey: s as NSString) { imageView.image = img; return }
        let token = s
        imageView.accessibilityIdentifier = token
        URLSession.shared.dataTask(with: url) { [weak self] data, _, _ in
            guard let data = data, let img = UIImage(data: data) else { return }
            self?.cache.setObject(img, forKey: s as NSString)
            DispatchQueue.main.async {
                if imageView.accessibilityIdentifier == token {
                    UIView.transition(with: imageView, duration: 0.35,
                                      options: .transitionCrossDissolve,
                                      animations: { imageView.image = img })
                }
            }
        }.resume()
    }
}

func makeLabel(_ text: String, size: CGFloat, weight: UIFont.Weight = .regular,
               color: UIColor = .white) -> UILabel {
    let l = UILabel(); l.text = text
    l.font = .systemFont(ofSize: size, weight: weight)
    l.textColor = color; l.numberOfLines = 0
    return l
}

// MARK: - Poster card

final class PosterCell: UICollectionViewCell {
    static let reuse = "PosterCell"
    private let poster = UIImageView()
    private let title = makeLabel("", size: 13, weight: .semibold)
    private let meta = makeLabel("", size: 11, color: Theme.secondary)
    private let badge = makeLabel("", size: 10, weight: .bold)
    private let rankLabel = makeLabel("", size: 44, weight: .heavy)
    private let progressBar = UIProgressView(progressViewStyle: .default)
    override init(frame: CGRect) {
        super.init(frame: frame)
        poster.contentMode = .scaleAspectFill
        poster.clipsToBounds = true
        poster.layer.cornerRadius = 12
        contentView.layer.shadowColor = UIColor.black.cgColor
        contentView.layer.shadowOpacity = 0.45
        contentView.layer.shadowRadius = 8
        contentView.layer.shadowOffset = CGSize(width: 0, height: 4)
        poster.backgroundColor = Theme.card
        badge.backgroundColor = UIColor.black.withAlphaComponent(0.75)
        badge.textColor = UIColor(red: 1, green: 0.8, blue: 0.2, alpha: 1)
        badge.layer.cornerRadius = 5; badge.clipsToBounds = true
        badge.textAlignment = .center
        title.numberOfLines = 2
        rankLabel.textColor = .white
        rankLabel.layer.shadowColor = UIColor.black.cgColor
        rankLabel.layer.shadowOpacity = 0.9
        rankLabel.layer.shadowRadius = 4
        rankLabel.layer.shadowOffset = CGSize(width: 0, height: 2)
        rankLabel.isHidden = true
        progressBar.progressTintColor = Theme.accent
        progressBar.trackTintColor = UIColor.white.withAlphaComponent(0.3)
        progressBar.isHidden = true
        [poster, title, meta, badge, rankLabel, progressBar].forEach {
            $0.translatesAutoresizingMaskIntoConstraints = false; contentView.addSubview($0)
        }
        NSLayoutConstraint.activate([
            poster.topAnchor.constraint(equalTo: contentView.topAnchor),
            poster.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            poster.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
            poster.heightAnchor.constraint(equalTo: poster.widthAnchor, multiplier: 1.5),
            badge.topAnchor.constraint(equalTo: poster.topAnchor, constant: 6),
            badge.leadingAnchor.constraint(equalTo: poster.leadingAnchor, constant: 6),
            badge.widthAnchor.constraint(greaterThanOrEqualToConstant: 34),
            badge.heightAnchor.constraint(equalToConstant: 16),
            title.topAnchor.constraint(equalTo: poster.bottomAnchor, constant: 6),
            title.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            title.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
            rankLabel.leadingAnchor.constraint(equalTo: poster.leadingAnchor, constant: 4),
            rankLabel.bottomAnchor.constraint(equalTo: poster.bottomAnchor, constant: -2),
            progressBar.leadingAnchor.constraint(equalTo: poster.leadingAnchor, constant: 6),
            progressBar.trailingAnchor.constraint(equalTo: poster.trailingAnchor, constant: -6),
            progressBar.bottomAnchor.constraint(equalTo: poster.bottomAnchor, constant: -6),
            progressBar.heightAnchor.constraint(equalToConstant: 4),
            meta.topAnchor.constraint(equalTo: title.bottomAnchor, constant: 2),
            meta.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            meta.trailingAnchor.constraint(equalTo: contentView.trailingAnchor)
        ])
    }
    required init?(coder: NSCoder) { fatalError() }
    func configure(_ item: MediaItem, rank: Int? = nil, progress: Double? = nil) {
        if let rank = rank { rankLabel.text = "\(rank)"; rankLabel.isHidden = false }
        else { rankLabel.isHidden = true }
        if let progress = progress, progress > 0 {
            progressBar.progress = Float(min(1, progress)); progressBar.isHidden = false
        } else { progressBar.isHidden = true }
        ImageLoader.shared.load(item.poster, into: poster)
        title.text = item.name
        var parts = [String]()
        if let y = item.yearText { parts.append(y) }
        parts.append((item.type ?? "movie").capitalized)
        meta.text = parts.joined(separator: " · ")
        if let r = item.ratingText { badge.text = "★ \(r)"; badge.isHidden = false }
        else { badge.isHidden = true }
    }
}


final class HomeCategoryCell: UITableViewCell {
    static let reuse = "HomeCategoryCell"
    var onChoose: ((String) -> Void)?
    private let scroll = UIScrollView()
    private let stack = UIStackView()
    private let categories = ["Movies", "TV", "Live TV", "Anime", "Categories"]
    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        backgroundColor = .clear
        selectionStyle = .none
        scroll.showsHorizontalScrollIndicator = false
        stack.axis = .horizontal
        stack.spacing = 9
        stack.translatesAutoresizingMaskIntoConstraints = false
        scroll.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(scroll)
        scroll.addSubview(stack)
        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 5),
            scroll.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
            scroll.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -5),
            scroll.heightAnchor.constraint(equalToConstant: 48),
            stack.topAnchor.constraint(equalTo: scroll.topAnchor),
            stack.leadingAnchor.constraint(equalTo: scroll.leadingAnchor, constant: 16),
            stack.trailingAnchor.constraint(equalTo: scroll.trailingAnchor, constant: -16),
            stack.bottomAnchor.constraint(equalTo: scroll.bottomAnchor),
            stack.heightAnchor.constraint(equalTo: scroll.heightAnchor)
        ])
        for title in categories {
            let button = UIButton(type: .system)
            button.setTitle(title + (title == "Categories" ? "  ▾" : ""), for: .normal)
            button.setTitleColor(.white, for: .normal)
            button.titleLabel?.font = .systemFont(ofSize: 14, weight: .semibold)
            button.backgroundColor = Theme.card
            button.layer.cornerRadius = 17
            button.layer.borderWidth = 1
            button.layer.borderColor = UIColor.white.withAlphaComponent(0.08).cgColor
            button.contentEdgeInsets = UIEdgeInsets(top: 8, left: 17, bottom: 8, right: 17)
            button.addAction(UIAction { [weak self] _ in self?.onChoose?(title) }, for: .touchUpInside)
            stack.addArrangedSubview(button)
        }
    }
    required init?(coder: NSCoder) { fatalError() }
}

final class PosterGridViewController: UIViewController,
    UICollectionViewDataSource, UICollectionViewDelegateFlowLayout {
    private let items: [MediaItem]
    private var collection: UICollectionView!
    init(title: String, items: [MediaItem]) {
        self.items = items
        super.init(nibName: nil, bundle: nil)
        self.title = title
    }
    required init?(coder: NSCoder) { fatalError() }
    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.background
        let layout = UICollectionViewFlowLayout()
        layout.minimumLineSpacing = 16
        layout.minimumInteritemSpacing = 12
        layout.sectionInset = UIEdgeInsets(top: 16, left: 16, bottom: 16, right: 16)
        collection = UICollectionView(frame: view.bounds, collectionViewLayout: layout)
        collection.backgroundColor = .clear
        collection.dataSource = self; collection.delegate = self
        collection.register(PosterCell.self, forCellWithReuseIdentifier: PosterCell.reuse)
        collection.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(collection)
    }
    func collectionView(_ cv: UICollectionView, numberOfItemsInSection s: Int) -> Int { items.count }
    func collectionView(_ cv: UICollectionView, cellForItemAt ip: IndexPath) -> UICollectionViewCell {
        let cell = cv.dequeueReusableCell(withReuseIdentifier: PosterCell.reuse, for: ip) as! PosterCell
        cell.configure(items[ip.item]); return cell
    }
    func collectionView(_ cv: UICollectionView, didSelectItemAt ip: IndexPath) {
        navigationController?.pushViewController(
            DetailViewController(item: items[ip.item]), animated: true)
    }
    func collectionView(_ cv: UICollectionView, layout l: UICollectionViewLayout,
                        sizeForItemAt ip: IndexPath) -> CGSize {
        let w = (cv.bounds.width - 56) / 3
        return CGSize(width: w, height: w * 1.5 + 54)
    }
}

// MARK: - Home

struct HomeRow { let title: String; let items: [MediaItem] }

final class CarouselCell: UITableViewCell, UICollectionViewDataSource, UICollectionViewDelegateFlowLayout {
    static let reuse = "CarouselCell"
    var items: [MediaItem] = []
    var onSelect: ((MediaItem) -> Void)?
    var onSeeAll: (() -> Void)?
    private var numbered = false
    private var progressByName: [String: Double] = [:]
    private let heading = makeLabel("", size: 20, weight: .bold)
    private let seeAllButton = UIButton(type: .system)
    private lazy var collection: UICollectionView = {
        let layout = UICollectionViewFlowLayout()
        layout.scrollDirection = .horizontal
        layout.itemSize = CGSize(width: 132, height: 252)
        layout.minimumLineSpacing = 12
        layout.sectionInset = UIEdgeInsets(top: 0, left: 16, bottom: 0, right: 16)
        let cv = UICollectionView(frame: .zero, collectionViewLayout: layout)
        cv.backgroundColor = .clear
        cv.showsHorizontalScrollIndicator = false
        cv.dataSource = self; cv.delegate = self
        cv.register(PosterCell.self, forCellWithReuseIdentifier: PosterCell.reuse)
        return cv
    }()
    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        backgroundColor = .clear; selectionStyle = .none
        seeAllButton.setTitle("See all ›", for: .normal)
        seeAllButton.setTitleColor(Theme.accent, for: .normal)
        seeAllButton.titleLabel?.font = .systemFont(ofSize: 14, weight: .semibold)
        seeAllButton.addAction(UIAction { [weak self] _ in self?.onSeeAll?() },
                               for: .touchUpInside)
        [heading, seeAllButton, collection].forEach {
            $0.translatesAutoresizingMaskIntoConstraints = false; contentView.addSubview($0)
        }
        NSLayoutConstraint.activate([
            heading.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 14),
            heading.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 16),
            heading.trailingAnchor.constraint(lessThanOrEqualTo: seeAllButton.leadingAnchor, constant: -8),
            seeAllButton.centerYAnchor.constraint(equalTo: heading.centerYAnchor),
            seeAllButton.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -16),
            collection.topAnchor.constraint(equalTo: heading.bottomAnchor, constant: 10),
            collection.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            collection.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
            collection.heightAnchor.constraint(equalToConstant: 252),
            collection.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -6)
        ])
    }
    required init?(coder: NSCoder) { fatalError() }
    func configure(_ row: HomeRow, numbered: Bool = false,
                   progressByName: [String: Double] = [:]) {
        heading.text = row.title
        self.numbered = numbered
        self.progressByName = progressByName
        items = row.items; collection.reloadData(); collection.contentOffset = .zero
    }
    func collectionView(_ cv: UICollectionView, numberOfItemsInSection s: Int) -> Int { items.count }
    func collectionView(_ cv: UICollectionView, cellForItemAt ip: IndexPath) -> UICollectionViewCell {
        let cell = cv.dequeueReusableCell(withReuseIdentifier: PosterCell.reuse, for: ip) as! PosterCell
        let item = items[ip.item]
        cell.configure(item, rank: numbered ? ip.item + 1 : nil,
                       progress: progressByName[item.name])
        return cell
    }
    func collectionView(_ cv: UICollectionView, didSelectItemAt ip: IndexPath) { onSelect?(items[ip.item]) }
}

final class HeroCell: UITableViewCell {
    static let reuse = "HeroCell"
    private let backdrop = UIImageView()
    private let name = makeLabel("", size: 28, weight: .heavy)
    private let meta = makeLabel("", size: 14, weight: .semibold, color: Theme.secondary)
    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        backgroundColor = .clear; selectionStyle = .none
        backdrop.contentMode = .scaleAspectFill; backdrop.clipsToBounds = true
        backdrop.backgroundColor = Theme.card
        let backdropShade = GradientView(colors: [UIColor.black.withAlphaComponent(0.0),
                                                  UIColor.black.withAlphaComponent(0.45),
                                                  Theme.background])
        backdropShade.translatesAutoresizingMaskIntoConstraints = false
        backdrop.addSubview(backdropShade)
        NSLayoutConstraint.activate([
            backdropShade.topAnchor.constraint(equalTo: backdrop.topAnchor),
            backdropShade.leadingAnchor.constraint(equalTo: backdrop.leadingAnchor),
            backdropShade.trailingAnchor.constraint(equalTo: backdrop.trailingAnchor),
            backdropShade.bottomAnchor.constraint(equalTo: backdrop.bottomAnchor)
        ])
        let shade = UIView(); shade.backgroundColor = UIColor.black.withAlphaComponent(0.35)
        let stack = UIStackView(arrangedSubviews: [name, meta])
        stack.axis = .vertical; stack.spacing = 4
        [backdrop, shade, stack].forEach {
            $0.translatesAutoresizingMaskIntoConstraints = false; contentView.addSubview($0)
        }
        NSLayoutConstraint.activate([
            backdrop.topAnchor.constraint(equalTo: contentView.topAnchor),
            backdrop.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            backdrop.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
            backdrop.heightAnchor.constraint(equalToConstant: 300),
            backdrop.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),
            shade.topAnchor.constraint(equalTo: backdrop.topAnchor),
            shade.leadingAnchor.constraint(equalTo: backdrop.leadingAnchor),
            shade.trailingAnchor.constraint(equalTo: backdrop.trailingAnchor),
            shade.bottomAnchor.constraint(equalTo: backdrop.bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 16),
            stack.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -16),
            stack.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -16)
        ])
    }
    required init?(coder: NSCoder) { fatalError() }
    func configure(_ item: MediaItem) {
        ImageLoader.shared.load(item.background ?? item.poster, into: backdrop)
        name.text = item.name
        var parts = [String]()
        if let r = item.ratingText { parts.append("★ \(r)") }
        if let y = item.yearText { parts.append(y) }
        if !item.genres.isEmpty { parts.append(item.genres.prefix(3).joined(separator: " · ")) }
        meta.text = parts.joined(separator: "   ")
    }
}

final class HomeViewController: UIViewController, UITableViewDataSource, UITableViewDelegate {
    private let table = UITableView(frame: .zero, style: .plain)
    private let spinner = UIActivityIndicatorView(style: .large)
    private let errorLabel = makeLabel("", size: 15, color: Theme.secondary)
    private let retry = UIButton(type: .system)
    private var rows: [HomeRow] = []
    private var heroItems: [MediaItem] = []
    private var showSkeleton = true
    private var loading = false

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.background
        let brand = UIStackView()
        brand.axis = .horizontal; brand.alignment = .center; brand.spacing = 7
        let mark = makeLabel("▶", size: 20, weight: .heavy, color: Theme.accent)
        let homeTitle = makeLabel("CineFinder", size: 21, weight: .bold, color: .white)
        brand.addArrangedSubview(mark); brand.addArrangedSubview(homeTitle)
        navigationItem.titleView = brand
        navigationItem.largeTitleDisplayMode = .never
        navigationItem.rightBarButtonItem = UIBarButtonItem(
            image: UIImage(systemName: "magnifyingglass"), style: .plain,
            target: self, action: #selector(openSearch))
        table.backgroundColor = Theme.background
        table.separatorStyle = .none
        table.dataSource = self; table.delegate = self
        table.register(HeroCarouselCell.self, forCellReuseIdentifier: HeroCarouselCell.reuse)
        table.register(HomeCategoryCell.self, forCellReuseIdentifier: HomeCategoryCell.reuse)
        table.register(SkeletonCell.self, forCellReuseIdentifier: SkeletonCell.reuse)
        table.register(CarouselCell.self, forCellReuseIdentifier: CarouselCell.reuse)
        table.refreshControl = UIRefreshControl()
        table.refreshControl?.addTarget(self, action: #selector(load), for: .valueChanged)
        errorLabel.textAlignment = .center
        retry.setTitle("Retry", for: .normal)
        retry.titleLabel?.font = .systemFont(ofSize: 17, weight: .semibold)
        retry.addTarget(self, action: #selector(load), for: .touchUpInside)
        [table, spinner, errorLabel, retry].forEach {
            $0.translatesAutoresizingMaskIntoConstraints = false; view.addSubview($0)
        }
        NSLayoutConstraint.activate([
            table.topAnchor.constraint(equalTo: view.topAnchor),
            table.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            table.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            table.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            spinner.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            spinner.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            errorLabel.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            errorLabel.centerYAnchor.constraint(equalTo: view.centerYAnchor, constant: -24),
            errorLabel.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 32),
            errorLabel.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -32),
            retry.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            retry.topAnchor.constraint(equalTo: errorLabel.bottomAnchor, constant: 12)
        ])
        errorLabel.isHidden = true; retry.isHidden = true
        load()
    }
    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        if !rows.isEmpty { rebuildLocalRows() }
    }
    @objc private func openSearch() {
        tabBarController?.selectedIndex = 1
    }
    private func rebuildLocalRows() {
        rows.removeAll { ["Favorites", "Continue Exploring", "Continue Watching", "My List"].contains($0.title) }
        let favs = LibraryStore.shared.favorites
        let hist = LibraryStore.shared.history
        var insertAt = 0
        let progressNames = Set(ProgressStore.shared.entries.map { $0.title })
        let watching = hist.filter { item in
            progressNames.contains { $0 == item.name || $0.contains(item.name) }
        }
        if !watching.isEmpty {
            rows.insert(HomeRow(title: "Continue Watching", items: watching), at: insertAt)
            insertAt += 1
        }
        if !favs.isEmpty { rows.insert(HomeRow(title: "My List", items: favs), at: insertAt); insertAt += 1 }
        if !hist.isEmpty { rows.insert(HomeRow(title: "Continue Exploring", items: hist), at: insertAt) }
        table.reloadData()
    }
    @objc private func load() {
        guard !loading else { return }
        if TMDBClient.isConfigured {
            loading = true
            if rows.isEmpty { spinner.startAnimating() }
            errorLabel.isHidden = true; retry.isHidden = true
            TMDBClient.homeRows { [weak self] tmdbRows, hero in
                guard let self = self else { return }
                if tmdbRows.isEmpty {
                    // Fall back to Cinemeta.
                    self.loading = false
                    self.loadCinemeta()
                    return
                }
                self.loading = false
                self.spinner.stopAnimating()
                self.table.refreshControl?.endRefreshing()
                self.rows = tmdbRows
                self.showSkeleton = false
                self.heroItems = hero
                self.rebuildLocalRows()
            }
            return
        }
        loadCinemeta()
    }
    private func loadCinemeta() {
        guard !loading else { return }
        loading = true
        if rows.isEmpty { spinner.startAnimating() }
        errorLabel.isHidden = true; retry.isHidden = true
        let group = DispatchGroup()
        var movies: [MediaItem] = [], series: [MediaItem] = []
        var action: [MediaItem] = [], comedy: [MediaItem] = [], drama: [MediaItem] = []
        var firstError: Error?
        func fetch(_ work: (@escaping (Result<[MediaItem], Error>) -> Void) -> Void,
                   _ assign: @escaping ([MediaItem]) -> Void) {
            group.enter()
            work { r in
                switch r {
                case .success(let items): assign(items)
                case .failure(let e): if firstError == nil { firstError = e }
                }
                group.leave()
            }
        }
        fetch({ StremioClient.shared.catalog(type: "movie", completion: $0) }, { movies = $0 })
        fetch({ StremioClient.shared.catalog(type: "series", completion: $0) }, { series = $0 })
        fetch({ StremioClient.shared.genre("Action", completion: $0) }, { action = $0 })
        fetch({ StremioClient.shared.genre("Comedy", completion: $0) }, { comedy = $0 })
        fetch({ StremioClient.shared.genre("Drama", completion: $0) }, { drama = $0 })
        group.notify(queue: .main) { [weak self] in
            guard let self = self else { return }
            self.loading = false
            self.spinner.stopAnimating()
            self.table.refreshControl?.endRefreshing()
            var newRows: [HomeRow] = []
            if !movies.isEmpty { newRows.append(HomeRow(title: "Popular Movies", items: movies)) }
            if !series.isEmpty { newRows.append(HomeRow(title: "Popular Series", items: series)) }
            if !action.isEmpty { newRows.append(HomeRow(title: "Action Movies", items: action)) }
            if !comedy.isEmpty { newRows.append(HomeRow(title: "Comedy Movies", items: comedy)) }
            if !drama.isEmpty { newRows.append(HomeRow(title: "Drama Movies", items: drama)) }
            if newRows.isEmpty {
                self.showSkeleton = false
                self.table.reloadData()
                self.errorLabel.text = "Could not load catalogue.\n\(firstError?.localizedDescription ?? "Check your connection.")"
                self.errorLabel.isHidden = false; self.retry.isHidden = false
                return
            }
            self.rows = newRows
            self.showSkeleton = false
            self.heroItems = Array(movies.filter { $0.background != nil }.prefix(5))
            if self.heroItems.isEmpty { self.heroItems = Array(movies.prefix(5)) }
            self.rebuildLocalRows()
        }
    }

    private func selectHomeCategory(_ choice: String) {
        if choice == "Categories" {
            let sheet = UIAlertController(title: "Browse categories", message: nil, preferredStyle: .actionSheet)
            let genres = ["Action", "Adventure", "Animation", "Comedy", "Crime", "Documentary",
                          "Drama", "Family", "Fantasy", "Horror", "Mystery", "Romance", "Science Fiction", "Thriller"]
            for genre in genres {
                sheet.addAction(UIAlertAction(title: genre, style: .default) { [weak self] _ in
                    self?.loadGenre(genre)
                })
            }
            sheet.addAction(UIAlertAction(title: "Cancel", style: .cancel))
            sheet.popoverPresentationController?.sourceView = view
            sheet.popoverPresentationController?.sourceRect = CGRect(x: view.bounds.midX, y: view.safeAreaInsets.top + 70, width: 1, height: 1)
            present(sheet, animated: true)
        } else if choice == "Live TV" {
            if let tabs = tabBarController {
                for (i, vc) in (tabs.viewControllers ?? []).enumerated()
                where vc.tabBarItem.title == "Live TV" { tabs.selectedIndex = i }
            }
        } else if choice == "Movies" {
            loadCatalogType("movie", title: "Popular Movies")
        } else if choice == "TV" {
            loadCatalogType("series", title: "Popular TV")
        } else {
            loadGenre("Animation")
        }
    }
    private func loadCatalogType(_ type: String, title: String) {
        loading = true
        spinner.startAnimating()
        StremioClient.shared.catalog(type: type) { [weak self] result in
            guard let self = self else { return }
            self.loading = false
            self.spinner.stopAnimating()
            if case .success(let items) = result {
                self.rows = items.isEmpty ? [] : [HomeRow(title: title, items: items)]
                self.heroItems = Array(items.filter { $0.background != nil }.prefix(5))
                if self.heroItems.isEmpty { self.heroItems = Array(items.prefix(5)) }
                self.table.reloadData()
            }
        }
    }
    private func loadGenre(_ genre: String) {
        loading = true
        spinner.startAnimating()
        StremioClient.shared.genre(genre) { [weak self] result in
            guard let self = self else { return }
            self.loading = false
            self.spinner.stopAnimating()
            if case .success(let items) = result {
                self.rows = items.isEmpty ? [] : [HomeRow(title: genre, items: items)]
                self.heroItems = Array(items.filter { $0.background != nil }.prefix(5))
                if self.heroItems.isEmpty { self.heroItems = Array(items.prefix(5)) }
                self.table.reloadData()
            }
        }
    }

    private func open(_ item: MediaItem) {
        navigationController?.pushViewController(DetailViewController(item: item), animated: true)
    }
    func tableView(_ t: UITableView, numberOfRowsInSection s: Int) -> Int {
        if showSkeleton && rows.isEmpty { return 3 }
        return rows.count + 1 + (heroItems.isEmpty ? 0 : 1)
    }
    func tableView(_ t: UITableView, cellForRowAt ip: IndexPath) -> UITableViewCell {
        if showSkeleton && rows.isEmpty {
            return t.dequeueReusableCell(withIdentifier: SkeletonCell.reuse, for: ip)
        }
        if !heroItems.isEmpty, ip.row == 0 {
            let cell = t.dequeueReusableCell(withIdentifier: HeroCarouselCell.reuse, for: ip)
                as! HeroCarouselCell
            cell.configure(heroItems)
            cell.onSelect = { [weak self] in self?.open($0) }
            return cell
        }
        let categoryRow = heroItems.isEmpty ? 0 : 1
        if ip.row == categoryRow {
            let cell = t.dequeueReusableCell(withIdentifier: HomeCategoryCell.reuse, for: ip)
                as! HomeCategoryCell
            cell.onChoose = { [weak self] choice in self?.selectHomeCategory(choice) }
            return cell
        }
        let row = rows[ip.row - categoryRow - 1]
        let cell = t.dequeueReusableCell(withIdentifier: CarouselCell.reuse, for: ip) as! CarouselCell
        var progress: [String: Double] = [:]
        if row.title == "Continue Watching" {
            for entry in ProgressStore.shared.entries where entry.duration > 0 {
                for item in row.items where entry.title == item.name || entry.title.contains(item.name) {
                    progress[item.name] = entry.seconds / entry.duration
                }
            }
        }
        cell.configure(row, numbered: row.title == "Popular Movies",
                       progressByName: progress)
        cell.onSelect = { [weak self] in self?.open($0) }
        cell.onSeeAll = { [weak self] in
            self?.navigationController?.pushViewController(
                PosterGridViewController(title: row.title, items: row.items), animated: true)
        }
        return cell
    }
    func tableView(_ t: UITableView, didSelectRowAt ip: IndexPath) {}
}

// MARK: - Search

final class SearchViewController: UIViewController, UICollectionViewDataSource,
    UICollectionViewDelegateFlowLayout, UISearchBarDelegate {
    private let searchBar = UISearchBar()
    private var collection: UICollectionView!
    private let status = makeLabel("Search movies and series", size: 15, color: Theme.secondary)
    private var results: [MediaItem] = []
    private var query = ""
    private var skip = 0
    private var loading = false
    private var canLoadMore = false
    private var debounce: DispatchWorkItem?
    private let chipsScroll = UIScrollView()
    private let chipsStack = UIStackView()

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.background
        navigationItem.leftBarButtonItem = UIBarButtonItem(
            title: "Back", style: .plain, target: self, action: #selector(backToHome))
        navigationItem.leftBarButtonItem?.image = UIImage(systemName: "chevron.left")
        navigationItem.leftBarButtonItem?.title = "Home"
        searchBar.placeholder = "Search movies and series"
        searchBar.delegate = self
        searchBar.searchBarStyle = .minimal
        let layout = UICollectionViewFlowLayout()
        layout.minimumInteritemSpacing = 12; layout.minimumLineSpacing = 16
        layout.sectionInset = UIEdgeInsets(top: 12, left: 16, bottom: 12, right: 16)
        collection = UICollectionView(frame: .zero, collectionViewLayout: layout)
        collection.backgroundColor = Theme.background
        collection.dataSource = self; collection.delegate = self
        collection.register(PosterCell.self, forCellWithReuseIdentifier: PosterCell.reuse)
        status.textAlignment = .center
        chipsScroll.showsHorizontalScrollIndicator = false
        chipsStack.axis = .horizontal; chipsStack.spacing = 8
        chipsStack.translatesAutoresizingMaskIntoConstraints = false
        chipsScroll.addSubview(chipsStack)
        NSLayoutConstraint.activate([
            chipsStack.topAnchor.constraint(equalTo: chipsScroll.topAnchor),
            chipsStack.leadingAnchor.constraint(equalTo: chipsScroll.leadingAnchor, constant: 16),
            chipsStack.trailingAnchor.constraint(equalTo: chipsScroll.trailingAnchor, constant: -16),
            chipsStack.bottomAnchor.constraint(equalTo: chipsScroll.bottomAnchor),
            chipsStack.heightAnchor.constraint(equalTo: chipsScroll.heightAnchor)
        ])
        buildChips()
        [searchBar, chipsScroll, collection, status].forEach {
            $0.translatesAutoresizingMaskIntoConstraints = false; view.addSubview($0)
        }
        NSLayoutConstraint.activate([
            searchBar.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            searchBar.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            searchBar.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            chipsScroll.topAnchor.constraint(equalTo: searchBar.bottomAnchor, constant: 4),
            chipsScroll.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            chipsScroll.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            chipsScroll.heightAnchor.constraint(equalToConstant: 40),
            collection.topAnchor.constraint(equalTo: chipsScroll.bottomAnchor, constant: 4),
            collection.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            collection.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            collection.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            status.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            status.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            status.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 32),
            status.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -32)
        ])
    }
    @objc private func backToHome() {
        searchBar.resignFirstResponder()
        if let tabs = tabBarController { tabs.selectedIndex = 0 }
        else { navigationController?.popViewController(animated: true) }
    }
    private func buildChips() {
        chipsStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        let recent = UserDefaults.standard.stringArray(forKey: "CineFinder.recentSearches") ?? []
        let trending = ["Dune", "Oppenheimer", "Breaking Bad", "The Batman",
                        "Stranger Things", "John Wick", "Interstellar", "Wednesday"]
        var seen = Set<String>()
        for term in recent + trending where !seen.contains(term.lowercased()) {
            seen.insert(term.lowercased())
            let isRecent = recent.contains(term)
            let chip = UIButton(type: .system)
            chip.setTitle((isRecent ? "◷ " : "🔥 ") + term, for: .normal)
            chip.setTitleColor(.white, for: .normal)
            chip.titleLabel?.font = .systemFont(ofSize: 13, weight: .semibold)
            chip.backgroundColor = Theme.card
            chip.layer.cornerRadius = 16
            chip.contentEdgeInsets = UIEdgeInsets(top: 7, left: 14, bottom: 7, right: 14)
            chip.addAction(UIAction { [weak self] _ in
                self?.searchBar.text = term
                self?.startSearch(term)
            }, for: .touchUpInside)
            chipsStack.addArrangedSubview(chip)
        }
    }
    func searchBar(_ bar: UISearchBar, textDidChange text: String) {
        debounce?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.startSearch(text) }
        debounce = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45, execute: work)
    }
    func searchBarSearchButtonClicked(_ bar: UISearchBar) {
        bar.resignFirstResponder()
        let text = (bar.text ?? "").trimmingCharacters(in: .whitespaces)
        if text.count >= 2 {
            var recent = UserDefaults.standard.stringArray(forKey: "CineFinder.recentSearches") ?? []
            recent.removeAll { $0.lowercased() == text.lowercased() }
            recent.insert(text, at: 0)
            UserDefaults.standard.set(Array(recent.prefix(8)), forKey: "CineFinder.recentSearches")
            buildChips()
        }
        startSearch(text)
    }
    private func startSearch(_ text: String) {
        query = text.trimmingCharacters(in: .whitespacesAndNewlines)
        results = []; skip = 0; canLoadMore = false
        collection.reloadData()
        guard query.count >= 2 else { status.text = "Search movies and series"; status.isHidden = false; return }
        status.text = "Searching…"; status.isHidden = false
        loadPage()
    }
    private func loadPage() {
        guard !loading, !query.isEmpty else { return }
        loading = true
        let q = query, s = skip
        let group = DispatchGroup()
        var movies: [MediaItem] = [], series: [MediaItem] = []
        group.enter()
        StremioClient.shared.search(type: "movie", query: q, skip: s) { r in
            if case .success(let items) = r { movies = items }; group.leave()
        }
        group.enter()
        StremioClient.shared.search(type: "series", query: q, skip: s) { r in
            if case .success(let items) = r { series = items }; group.leave()
        }
        group.notify(queue: .main) { [weak self] in
            guard let self = self, self.query == q else { return }
            self.loading = false
            // Interleave movie/series results.
            var merged: [MediaItem] = []
            for i in 0..<max(movies.count, series.count) {
                if i < movies.count { merged.append(movies[i]) }
                if i < series.count { merged.append(series[i]) }
            }
            self.canLoadMore = movies.count >= 50 || series.count >= 50
            self.skip += 50
            self.results.append(contentsOf: merged)
            self.status.isHidden = !self.results.isEmpty
            if self.results.isEmpty { self.status.text = "No results for “\(q)”" }
            self.collection.reloadData()
        }
    }
    func collectionView(_ cv: UICollectionView, numberOfItemsInSection s: Int) -> Int { results.count }
    func collectionView(_ cv: UICollectionView, cellForItemAt ip: IndexPath) -> UICollectionViewCell {
        let cell = cv.dequeueReusableCell(withReuseIdentifier: PosterCell.reuse, for: ip) as! PosterCell
        cell.configure(results[ip.item]); return cell
    }
    func collectionView(_ cv: UICollectionView, didSelectItemAt ip: IndexPath) {
        navigationController?.pushViewController(DetailViewController(item: results[ip.item]), animated: true)
    }
    func collectionView(_ cv: UICollectionView, layout l: UICollectionViewLayout,
                        sizeForItemAt ip: IndexPath) -> CGSize {
        let width = (cv.bounds.width - 32 - 24) / 3
        return CGSize(width: width, height: width * 1.5 + 52)
    }
    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        if canLoadMore, scrollView.contentOffset.y > scrollView.contentSize.height - scrollView.bounds.height * 1.5 {
            loadPage()
        }
    }
}

// MARK: - Library

final class LibraryViewController: UITableViewController {
    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.background
        tableView.backgroundColor = Theme.background
    }
    override func viewWillAppear(_ animated: Bool) { super.viewWillAppear(animated); tableView.reloadData() }
    override func numberOfSections(in t: UITableView) -> Int { 2 }
    override func tableView(_ t: UITableView, titleForHeaderInSection s: Int) -> String? {
        s == 0 ? "Favorites" : "Watch History"
    }
    override func tableView(_ t: UITableView, numberOfRowsInSection s: Int) -> Int {
        let list = s == 0 ? LibraryStore.shared.favorites : LibraryStore.shared.history
        return max(list.count, 1)
    }
    override func tableView(_ t: UITableView, cellForRowAt ip: IndexPath) -> UITableViewCell {
        let cell = t.dequeueReusableCell(withIdentifier: "cell") ?? UITableViewCell(style: .subtitle, reuseIdentifier: "cell")
        cell.backgroundColor = Theme.background
        let list = ip.section == 0 ? LibraryStore.shared.favorites : LibraryStore.shared.history
        if list.isEmpty {
            cell.textLabel?.text = ip.section == 0 ? "No favorites yet — tap the heart on a title." : "Titles you open will appear here."
            cell.textLabel?.textColor = Theme.secondary
            cell.imageView?.image = nil
            cell.accessoryType = .none
        } else {
            let item = list[ip.row]
            cell.textLabel?.text = item.name
            cell.textLabel?.textColor = .white
            cell.detailTextLabel?.text = [item.yearText, item.ratingText.map { "★ \($0)" }]
                .compactMap { $0 }.joined(separator: " · ")
            cell.detailTextLabel?.textColor = Theme.secondary
            cell.accessoryType = .disclosureIndicator
            if let poster = item.poster, let url = URL(string: poster) {
                cell.imageView?.image = UIImage(systemName: "film")
                URLSession.shared.dataTask(with: url) { data, _, _ in
                    guard let data = data, let img = UIImage(data: data) else { return }
                    DispatchQueue.main.async { cell.imageView?.image = img; cell.setNeedsLayout() }
                }.resume()
            }
        }
        return cell
    }
    override func tableView(_ t: UITableView, didSelectRowAt ip: IndexPath) {
        let list = ip.section == 0 ? LibraryStore.shared.favorites : LibraryStore.shared.history
        guard ip.row < list.count else { return }
        navigationController?.pushViewController(DetailViewController(item: list[ip.row]), animated: true)
    }
}

// MARK: - Detail

final class DetailViewController: UIViewController {
    private var item: MediaItem
    private let scroll = UIScrollView()
    private let stack = UIStackView()
    private let backdrop = UIImageView()
    private let poster = UIImageView()
    private let nameLabel = makeLabel("", size: 26, weight: .heavy)
    private let metaLabel = makeLabel("", size: 14, weight: .semibold, color: Theme.secondary)
    private let genreLabel = makeLabel("", size: 13, color: Theme.accent)
    private let descLabel = makeLabel("", size: 15, color: UIColor(white: 0.88, alpha: 1))
    private let peopleLabel = makeLabel("", size: 13, color: Theme.secondary)
    private let favButton = UIButton(type: .system)
    private let sourcesHeading = makeLabel("Watch", size: 20, weight: .bold)
    private let sourcesStack = UIStackView()
    private let episodesHeading = makeLabel("Episodes", size: 20, weight: .bold)
    private let episodesStack = UIStackView()
    private let trailerButton = UIButton(type: .system)
    private let subsHeading = makeLabel("Subtitles", size: 20, weight: .bold)
    private let subsStack = UIStackView()
    private let similarHeading = makeLabel("More Like This", size: 20, weight: .bold)
    private let similarStack = UIStackView()
    private let castHeading = makeLabel("Cast", size: 20, weight: .bold)
    private let castScroll = UIScrollView()
    private let castStack = UIStackView()
    private var selectedEpisode: Episode?

    init(item: MediaItem) { self.item = item; super.init(nibName: nil, bundle: nil) }
    required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.background
        title = item.name
        navigationItem.largeTitleDisplayMode = .never
        LibraryStore.shared.recordHistory(item)

        backdrop.contentMode = .scaleAspectFill; backdrop.clipsToBounds = true
        backdrop.backgroundColor = Theme.card
        poster.contentMode = .scaleAspectFill; poster.clipsToBounds = true
        poster.layer.cornerRadius = 12; poster.backgroundColor = Theme.card
        poster.layer.borderWidth = 1
        poster.layer.borderColor = UIColor.white.withAlphaComponent(0.18).cgColor
        favButton.titleLabel?.font = .systemFont(ofSize: 16, weight: .semibold)
        favButton.addTarget(self, action: #selector(toggleFav), for: .touchUpInside)
        sourcesStack.axis = .vertical; sourcesStack.spacing = 8
        episodesStack.axis = .vertical; episodesStack.spacing = 6
        subsStack.axis = .vertical; subsStack.spacing = 6
        similarStack.axis = .vertical; similarStack.spacing = 6
        castScroll.showsHorizontalScrollIndicator = false
        castStack.axis = .horizontal; castStack.spacing = 14
        castStack.alignment = .top
        castStack.translatesAutoresizingMaskIntoConstraints = false
        castScroll.addSubview(castStack)
        NSLayoutConstraint.activate([
            castStack.topAnchor.constraint(equalTo: castScroll.topAnchor),
            castStack.leadingAnchor.constraint(equalTo: castScroll.leadingAnchor),
            castStack.trailingAnchor.constraint(equalTo: castScroll.trailingAnchor),
            castStack.bottomAnchor.constraint(equalTo: castScroll.bottomAnchor),
            castStack.heightAnchor.constraint(equalTo: castScroll.heightAnchor)
        ])
        castScroll.heightAnchor.constraint(equalToConstant: 96).isActive = true
        trailerButton.setTitle("Trailer", for: .normal)
        trailerButton.setImage(UIImage(systemName: "play.rectangle.fill"), for: .normal)
        trailerButton.titleLabel?.font = .systemFont(ofSize: 15, weight: .bold)
        trailerButton.tintColor = .white
        trailerButton.setTitleColor(.white, for: .normal)
        trailerButton.backgroundColor = UIColor.white.withAlphaComponent(0.16)
        trailerButton.layer.cornerRadius = 12
        trailerButton.contentEdgeInsets = UIEdgeInsets(top: 11, left: 18, bottom: 11, right: 18)
        trailerButton.addAction(UIAction { [weak self] _ in self?.openTrailer() }, for: .touchUpInside)
        stack.axis = .vertical; stack.spacing = 12
        stack.isLayoutMarginsRelativeArrangement = true
        stack.layoutMargins = UIEdgeInsets(top: 0, left: 16, bottom: 32, right: 16)

        let titleRow = UIStackView(arrangedSubviews: [poster, nameLabel])
        titleRow.axis = .horizontal; titleRow.spacing = 14; titleRow.alignment = .top
        poster.widthAnchor.constraint(equalToConstant: 92).isActive = true
        poster.heightAnchor.constraint(equalToConstant: 138).isActive = true

        let actionRow = UIStackView(arrangedSubviews: [favButton, trailerButton, UIView()])
        actionRow.axis = .horizontal; actionRow.spacing = 10; actionRow.alignment = .center
        [backdrop, titleRow, metaLabel, genreLabel, descLabel, peopleLabel,
         actionRow, castHeading, castScroll, episodesHeading, episodesStack,
         sourcesHeading, sourcesStack, subsHeading, subsStack,
         similarHeading, similarStack]
            .forEach { stack.addArrangedSubview($0) }
        backdrop.heightAnchor.constraint(equalToConstant: 300).isActive = true
        // Backdrop spans edge to edge by offsetting stack margins visually via negative insets trick:
        stack.setCustomSpacing(-46, after: backdrop)

        scroll.translatesAutoresizingMaskIntoConstraints = false
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(scroll); scroll.addSubview(stack)
        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: view.topAnchor),
            scroll.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            scroll.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            stack.topAnchor.constraint(equalTo: scroll.topAnchor),
            stack.leadingAnchor.constraint(equalTo: scroll.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: scroll.trailingAnchor),
            stack.bottomAnchor.constraint(equalTo: scroll.bottomAnchor),
            stack.widthAnchor.constraint(equalTo: scroll.widthAnchor)
        ])
        render()
        loadMeta()
    }

    private func render() {
        ImageLoader.shared.load(item.background ?? item.poster, into: backdrop)
        ImageLoader.shared.load(item.poster, into: poster)
        nameLabel.text = item.name
        var parts = [String]()
        if let r = item.ratingText { parts.append("★ \(r) IMDb") }
        if let y = item.yearText { parts.append(y) }
        if let rt = item.runtime, !rt.isEmpty { parts.append(rt) }
        parts.append((item.type ?? "movie").capitalized)
        metaLabel.text = parts.joined(separator: "  ·  ")
        genreLabel.text = item.genres.joined(separator: " · ")
        genreLabel.isHidden = item.genres.isEmpty
        descLabel.text = item.description
        descLabel.isHidden = (item.description ?? "").isEmpty
        var people = [String]()
        if !item.director.isEmpty { people.append("Director: \(item.director.joined(separator: ", "))") }
        if !item.cast.isEmpty { people.append("Cast: \(item.cast.prefix(8).joined(separator: ", "))") }
        people.append("IMDb: \(item.id)")
        peopleLabel.text = people.joined(separator: "\n")
        updateFavButton()
        trailerButton.isHidden = (item.trailerId ?? "").isEmpty
        castStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        castHeading.isHidden = item.cast.isEmpty
        castScroll.isHidden = item.cast.isEmpty
        for (index, person) in item.cast.prefix(12).enumerated() {
            let avatar = UILabel()
            let initials = person.split(separator: " ").prefix(2)
                .compactMap { $0.first }.map { String($0) }.joined()
            avatar.text = initials.isEmpty ? "?" : initials
            avatar.textAlignment = .center
            avatar.textColor = .white
            avatar.font = .systemFont(ofSize: 18, weight: .bold)
            avatar.backgroundColor = AppSettings.profileColors[index % AppSettings.profileColors.count]
            avatar.layer.cornerRadius = 28
            avatar.clipsToBounds = true
            avatar.widthAnchor.constraint(equalToConstant: 56).isActive = true
            avatar.heightAnchor.constraint(equalToConstant: 56).isActive = true
            let nameLabel = makeLabel(person, size: 11, color: Theme.secondary)
            nameLabel.textAlignment = .center
            nameLabel.numberOfLines = 2
            let personStack = UIStackView(arrangedSubviews: [avatar, nameLabel])
            personStack.axis = .vertical; personStack.spacing = 6
            personStack.alignment = .center
            personStack.widthAnchor.constraint(equalToConstant: 72).isActive = true
            castStack.addArrangedSubview(personStack)
        }
        renderEpisodes()
    }
    private func openTrailer() {
        guard let yt = item.trailerId, !yt.isEmpty,
              let url = URL(string: "https://www.youtube.com/watch?v=\(yt)") else { return }
        present(SFSafariViewController(url: url), animated: true)
    }
    private func loadSubtitles(id: String) {
        subsStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        subsStack.addArrangedSubview(makeLabel("Loading subtitles…", size: 14, color: Theme.secondary))
        let type = item.type ?? "movie"
        guard let url = URL(string: "https://opensubtitles-v3.strem.io/subtitles/\(type)/\(id).json") else { return }
        URLSession.shared.dataTask(with: url) { [weak self] data, _, _ in
            var subs: [[String: Any]] = []
            if let data = data,
               let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                subs = obj["subtitles"] as? [[String: Any]] ?? []
            }
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.subsStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
                // One entry per language, max 12 languages
                var seen = Set<String>()
                var shown = 0
                for sub in subs {
                    let lang = (sub["lang"] as? String) ?? "?"
                    if seen.contains(lang) || shown >= 12 { continue }
                    guard let subURL = sub["url"] as? String else { continue }
                    seen.insert(lang); shown += 1
                    let b = UIButton(type: .system)
                    b.setTitle("💬  \(lang.uppercased()) — use in player", for: .normal)
                    b.setTitleColor(.white, for: .normal)
                    b.titleLabel?.font = .systemFont(ofSize: 15)
                    b.contentHorizontalAlignment = .leading
                    b.backgroundColor = Theme.card
                    b.layer.cornerRadius = 8
                    b.contentEdgeInsets = UIEdgeInsets(top: 10, left: 12, bottom: 10, right: 12)
                    b.addAction(UIAction { [weak self] _ in
                        self?.downloadSubtitle(urlString: subURL, lang: lang)
                    }, for: .touchUpInside)
                    self.subsStack.addArrangedSubview(b)
                }
                if shown == 0 {
                    self.subsStack.addArrangedSubview(
                        makeLabel("No subtitles found.", size: 14, color: Theme.secondary))
                }
            }
        }.resume()
    }
    private func downloadSubtitle(urlString: String, lang: String) {
        guard let url = URL(string: urlString) else { return }
        URLSession.shared.dataTask(with: url) { [weak self] data, _, _ in
            let text = data.flatMap { String(data: $0, encoding: .utf8) } ?? ""
            let cues = parseSRT(text)
            DispatchQueue.main.async {
                guard let self = self else { return }
                if cues.isEmpty {
                    let a = UIAlertController(title: "Subtitles",
                        message: "Could not load that subtitle file.", preferredStyle: .alert)
                    a.addAction(UIAlertAction(title: "OK", style: .default))
                    self.present(a, animated: true)
                } else {
                    SubtitleStore.shared.cues = cues
                    SubtitleStore.shared.label = lang
                    let a = UIAlertController(title: "Subtitles ready",
                        message: "\(lang.uppercased()) subtitles will show in the player for this title.",
                        preferredStyle: .alert)
                    a.addAction(UIAlertAction(title: "OK", style: .default))
                    self.present(a, animated: true)
                }
            }
        }.resume()
    }
    private func loadSimilar() {
        guard let genre = item.genres.first else {
            similarHeading.isHidden = true; similarStack.isHidden = true; return
        }
        StremioClient.shared.genre(genre) { [weak self] r in
            guard let self = self, case .success(let items) = r else { return }
            let similar = items.filter { $0.id != self.item.id }.prefix(10)
            self.similarHeading.isHidden = similar.isEmpty
            self.similarStack.isHidden = similar.isEmpty
            self.similarStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
            let scroll = UIScrollView()
            scroll.showsHorizontalScrollIndicator = false
            let rowStack = UIStackView()
            rowStack.axis = .horizontal; rowStack.spacing = 12; rowStack.alignment = .top
            rowStack.translatesAutoresizingMaskIntoConstraints = false
            scroll.addSubview(rowStack)
            NSLayoutConstraint.activate([
                rowStack.topAnchor.constraint(equalTo: scroll.topAnchor),
                rowStack.leadingAnchor.constraint(equalTo: scroll.leadingAnchor),
                rowStack.trailingAnchor.constraint(equalTo: scroll.trailingAnchor),
                rowStack.bottomAnchor.constraint(equalTo: scroll.bottomAnchor),
                rowStack.heightAnchor.constraint(equalTo: scroll.heightAnchor)
            ])
            scroll.heightAnchor.constraint(equalToConstant: 232).isActive = true
            for sim in similar {
                let posterView = UIImageView()
                posterView.contentMode = .scaleAspectFill
                posterView.clipsToBounds = true
                posterView.layer.cornerRadius = 12
                posterView.backgroundColor = Theme.card
                posterView.widthAnchor.constraint(equalToConstant: 118).isActive = true
                posterView.heightAnchor.constraint(equalToConstant: 177).isActive = true
                ImageLoader.shared.load(sim.poster, into: posterView)
                let simTitle = makeLabel(sim.name, size: 12, weight: .semibold)
                simTitle.numberOfLines = 2
                let rating = sim.ratingText.map { "★ \($0)" } ?? ""
                let simMeta = makeLabel([sim.yearText ?? "", rating]
                    .filter { !$0.isEmpty }.joined(separator: " · "),
                    size: 11, color: Theme.secondary)
                let card = UIStackView(arrangedSubviews: [posterView, simTitle, simMeta])
                card.axis = .vertical; card.spacing = 4
                card.widthAnchor.constraint(equalToConstant: 118).isActive = true
                let tapButton = UIButton(type: .custom)
                tapButton.translatesAutoresizingMaskIntoConstraints = false
                card.addSubview(tapButton)
                NSLayoutConstraint.activate([
                    tapButton.topAnchor.constraint(equalTo: card.topAnchor),
                    tapButton.leadingAnchor.constraint(equalTo: card.leadingAnchor),
                    tapButton.trailingAnchor.constraint(equalTo: card.trailingAnchor),
                    tapButton.bottomAnchor.constraint(equalTo: card.bottomAnchor)
                ])
                tapButton.addAction(UIAction { [weak self] _ in
                    self?.navigationController?.pushViewController(
                        DetailViewController(item: sim), animated: true)
                }, for: .touchUpInside)
                rowStack.addArrangedSubview(card)
            }
            self.similarStack.addArrangedSubview(scroll)
        }
    }
    private func updateFavButton() {
        let fav = LibraryStore.shared.isFavorite(item)
        favButton.setTitle(fav ? "Favorited" : "Favorite", for: .normal)
        favButton.setImage(UIImage(systemName: fav ? "heart.fill" : "heart"), for: .normal)
        favButton.titleLabel?.font = .systemFont(ofSize: 15, weight: .bold)
        favButton.tintColor = .white
        favButton.setTitleColor(.white, for: .normal)
        favButton.backgroundColor = fav ? Theme.accent : UIColor.white.withAlphaComponent(0.16)
        favButton.layer.cornerRadius = 12
        favButton.contentEdgeInsets = UIEdgeInsets(top: 11, left: 18, bottom: 11, right: 18)
    }
    @objc private func toggleFav() {
        LibraryStore.shared.toggleFavorite(item); updateFavButton()
    }
    private func loadMeta() {
        if item.id.hasPrefix("tmdb:") {
            TMDBClient.resolveIMDbId(item) { [weak self] imdb in
                guard let self = self else { return }
                if let imdb = imdb {
                    self.item = MediaItem(resolvedFrom: self.item, imdbId: imdb)
                    self.render()
                    self.loadMeta()
                } else {
                    // Fallback: Cinemeta title search.
                    StremioClient.shared.search(type: self.item.type ?? "movie",
                                                query: self.item.name) { [weak self] r in
                        guard let self = self else { return }
                        if case .success(let items) = r, let first = items.first {
                            self.item = first
                            self.render()
                            self.loadMeta()
                        } else {
                            self.showSourcesMessage("Could not match this title to a catalogue entry.")
                            self.loadSimilar()
                        }
                    }
                }
            }
            return
        }
        StremioClient.shared.metadata(type: item.type ?? "movie", id: item.id) { [weak self] r in
            guard let self = self else { return }
            if case .success(let meta) = r {
                self.item = meta
                LibraryStore.shared.recordHistory(meta)
                self.render()
            }
            self.loadSimilar()
            if (self.item.type ?? "movie") == "movie" {
                self.loadStreams(id: self.item.id)
                self.loadSubtitles(id: self.item.id)
            } else if self.selectedEpisode == nil {
                self.showSourcesMessage("Select an episode to see sources.")
            }
        }
    }
    private func renderEpisodes() {
        episodesStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        let episodes = (item.videos ?? []).filter { !$0.id.isEmpty && ($0.season ?? 0) > 0 }
            .sorted { (($0.season ?? 0), ($0.episode ?? 0)) < (($1.season ?? 0), ($1.episode ?? 0)) }
        episodesHeading.isHidden = episodes.isEmpty
        episodesStack.isHidden = episodes.isEmpty
        var currentSeason: Int? = nil
        for ep in episodes {
            if ep.season != currentSeason {
                currentSeason = ep.season
                episodesStack.addArrangedSubview(makeLabel("Season \(ep.season ?? 0)", size: 16, weight: .bold, color: Theme.secondary))
            }
            let thumb = UIImageView()
            thumb.contentMode = .scaleAspectFill
            thumb.clipsToBounds = true
            thumb.layer.cornerRadius = 8
            thumb.backgroundColor = Theme.card
            thumb.widthAnchor.constraint(equalToConstant: 112).isActive = true
            thumb.heightAnchor.constraint(equalToConstant: 63).isActive = true
            ImageLoader.shared.load(ep.thumbnail, into: thumb)
            let epTitle = makeLabel(ep.label,
                size: 15, weight: .semibold,
                color: selectedEpisode?.id == ep.id ? Theme.accent : .white)
            epTitle.numberOfLines = 2
            let epDesc = makeLabel(ep.description ?? "", size: 12, color: Theme.secondary)
            epDesc.numberOfLines = 2
            epDesc.isHidden = (ep.description ?? "").isEmpty
            let textStack = UIStackView(arrangedSubviews: [epTitle, epDesc])
            textStack.axis = .vertical; textStack.spacing = 3
            let row = UIStackView(arrangedSubviews: [thumb, textStack])
            row.axis = .horizontal; row.spacing = 12; row.alignment = .center
            row.backgroundColor = Theme.card
            row.layer.cornerRadius = 12
            row.isLayoutMarginsRelativeArrangement = true
            row.layoutMargins = UIEdgeInsets(top: 8, left: 8, bottom: 8, right: 12)
            let tapButton = UIButton(type: .custom)
            tapButton.translatesAutoresizingMaskIntoConstraints = false
            row.addSubview(tapButton)
            NSLayoutConstraint.activate([
                tapButton.topAnchor.constraint(equalTo: row.topAnchor),
                tapButton.leadingAnchor.constraint(equalTo: row.leadingAnchor),
                tapButton.trailingAnchor.constraint(equalTo: row.trailingAnchor),
                tapButton.bottomAnchor.constraint(equalTo: row.bottomAnchor)
            ])
            tapButton.addAction(UIAction { [weak self] _ in
                self?.selectedEpisode = ep
                self?.renderEpisodes()
                self?.loadStreams(id: ep.id)
                self?.loadSubtitles(id: ep.id)
            }, for: .touchUpInside)
            episodesStack.addArrangedSubview(row)
        }
    }
    private func showSourcesMessage(_ text: String) {
        sourcesStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        sourcesStack.addArrangedSubview(makeLabel(text, size: 14, color: Theme.secondary))
    }
    private func loadStreams(id: String) {
        let addons = AddonStore.shared.enabledAddons
        guard !addons.isEmpty else {
            showSourcesMessage("No providers installed yet. Add one in the Providers tab using its HTTPS manifest URL.")
            return
        }
        showSourcesMessage("Loading sources…")
        StremioClient.shared.streams(type: item.type ?? "movie", id: id, addons: addons) { [weak self] streams in
            guard let self = self else { return }
            self.sourcesStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
            if streams.isEmpty {
                self.showSourcesMessage("No provider returned a stream for this title.")
                return
            }
            var currentAddon: String? = nil
            for stream in streams {
                if stream.addonName != currentAddon {
                    currentAddon = stream.addonName
                    self.sourcesStack.addArrangedSubview(
                        makeLabel(stream.addonName, size: 14, weight: .bold, color: Theme.secondary))
                }
                // Stremio-style stream card (presentation only).
                let nameLines = (stream.name ?? "").split(separator: "\n").map(String.init)
                let titleLines = (stream.title ?? "").split(separator: "\n").map(String.init)
                let headline = nameLines.isEmpty
                    ? stream.addonName
                    : nameLines.joined(separator: " ")
                let metaLines = titleLines.filter {
                    $0.contains("👤") || $0.contains("💾") || $0.contains("⚙")
                        || $0.contains(" GB") || $0.contains(" MB")
                }
                let descLines = titleLines.filter { !metaLines.contains($0) }
                let playIcon = UIImageView(image: UIImage(systemName: "play.circle.fill",
                    withConfiguration: UIImage.SymbolConfiguration(pointSize: 30)))
                playIcon.tintColor = UIColor(red: 0.25, green: 0.85, blue: 0.4, alpha: 1)
                playIcon.setContentHuggingPriority(.required, for: .horizontal)
                let headLabel = makeLabel(headline, size: 16, weight: .bold)
                headLabel.numberOfLines = 2
                headLabel.lineBreakMode = .byTruncatingTail
                let headRow = UIStackView(arrangedSubviews: [playIcon, headLabel])
                headRow.axis = .horizontal; headRow.spacing = 10; headRow.alignment = .center
                var cardSubviews: [UIView] = [headRow]
                if !descLines.isEmpty {
                    let d = makeLabel(descLines.joined(separator: "\n"), size: 13,
                                      color: Theme.secondary)
                    d.numberOfLines = 4; d.lineBreakMode = .byTruncatingTail
                    cardSubviews.append(d)
                }
                let metaText = metaLines.joined(separator: "  ")
                if !metaText.isEmpty {
                    let m = makeLabel(metaText, size: 13, color: Theme.secondary)
                    m.numberOfLines = 2; m.lineBreakMode = .byTruncatingTail
                    cardSubviews.append(m)
                } else {
                    let m = makeLabel(stream.kindText, size: 12, color: Theme.secondary)
                    cardSubviews.append(m)
                }
                let textStack = UIStackView(arrangedSubviews: cardSubviews)
                textStack.axis = .vertical; textStack.spacing = 6
                textStack.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
                let card = UIView()
                card.backgroundColor = Theme.card
                card.layer.cornerRadius = 14
                textStack.translatesAutoresizingMaskIntoConstraints = false
                card.addSubview(textStack)
                NSLayoutConstraint.activate([
                    textStack.topAnchor.constraint(equalTo: card.topAnchor, constant: 14),
                    textStack.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 14),
                    textStack.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -52),
                    textStack.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -14)
                ])
                let tapButton = UIButton(type: .custom)
                tapButton.translatesAutoresizingMaskIntoConstraints = false
                card.addSubview(tapButton)
                NSLayoutConstraint.activate([
                    tapButton.topAnchor.constraint(equalTo: card.topAnchor),
                    tapButton.leadingAnchor.constraint(equalTo: card.leadingAnchor),
                    tapButton.trailingAnchor.constraint(equalTo: card.trailingAnchor),
                    tapButton.bottomAnchor.constraint(equalTo: card.bottomAnchor)
                ])
                tapButton.addAction(UIAction { [weak self] _ in self?.play(stream) }, for: .touchUpInside)
                if let urlString = stream.url, let dlURL = URL(string: urlString),
                   ["http", "https"].contains(dlURL.scheme?.lowercased() ?? ""),
                   !urlString.contains(".m3u8") {
                    let dl = UIButton(type: .system)
                    dl.setImage(UIImage(systemName: "arrow.down.circle.fill",
                        withConfiguration: UIImage.SymbolConfiguration(pointSize: 26)), for: .normal)
                    dl.tintColor = Theme.accent
                    dl.accessibilityLabel = "Download for offline viewing"
                    dl.translatesAutoresizingMaskIntoConstraints = false
                    card.addSubview(dl)
                    NSLayoutConstraint.activate([
                        dl.topAnchor.constraint(equalTo: card.topAnchor, constant: 10),
                        dl.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -10),
                        dl.widthAnchor.constraint(equalToConstant: 36),
                        dl.heightAnchor.constraint(equalToConstant: 36)
                    ])
                    let name = self.item.name + (self.selectedEpisode.map { " - \($0.label)" } ?? "")
                    dl.addAction(UIAction { [weak self] _ in
                        DownloadManager.shared.start(url: dlURL, name: name)
                        let a = UIAlertController(title: "Download started",
                            message: "Your file will be available in the Downloads tab when it finishes. Only direct downloadable video links are supported.",
                            preferredStyle: .alert)
                        a.addAction(UIAlertAction(title: "OK", style: .default))
                        self?.present(a, animated: true)
                    }, for: .touchUpInside)
                }
                self.sourcesStack.addArrangedSubview(card)
            }
        }
    }
    private func play(_ stream: StreamItem) {
        LibraryStore.shared.recordHistory(item)
        if let urlString = stream.url, let url = URL(string: urlString),
           ["http", "https"].contains(url.scheme?.lowercased() ?? "") {
            PlayerPresenter.play(url: url, title: item.name, from: self,
                                 resumeKey: item.id, posterURL: item.poster)
        } else if let ext = stream.externalUrl, let url = URL(string: ext),
                  url.scheme?.lowercased() == "https" {
            present(SFSafariViewController(url: url), animated: true)
        } else {
            let reason = stream.infoHash != nil
                ? "This is a torrent stream, which CineFinder does not play."
                : (stream.ytId != nil
                    ? "This is a YouTube stream, which CineFinder does not play."
                    : "This stream format is not supported.")
            let alert = UIAlertController(title: "Unsupported stream", message: reason, preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "OK", style: .default))
            present(alert, animated: true)
        }
    }
}

// MARK: - Providers

final class AddonManagerViewController: UITableViewController {
    private let official: [(name: String, desc: String, url: String)] = [
        ("WatchHub", "Legal availability information", "https://watchhub.strem.io/manifest.json"),
        ("OpenSubtitles v3", "Subtitles and language tracks", "https://opensubtitles-v3.strem.io/manifest.json")
    ]
    private let tabs = UISegmentedControl(items: ["Installed", "Discover", "Filters", "Trackers"])
    private var selectedTab = 0
    private let filterKeys = ["Hide CAM / TS releases", "Prefer HD and 4K", "Show subtitles providers"]
    private let filterDefaults = ["CineFinder.filter.cam", "CineFinder.filter.hd", "CineFinder.filter.subtitles"]
    override func viewDidLoad() {
        super.viewDidLoad()
        title = "My Addons"
        view.backgroundColor = Theme.background
        tableView.backgroundColor = Theme.background
        tableView.separatorColor = UIColor.white.withAlphaComponent(0.08)
        tableView.rowHeight = UITableView.automaticDimension
        tableView.estimatedRowHeight = 76
        tabs.selectedSegmentIndex = 0
        tabs.addTarget(self, action: #selector(tabChanged), for: .valueChanged)
        navigationItem.titleView = tabs
        navigationItem.rightBarButtonItem = UIBarButtonItem(
            image: UIImage(systemName: "plus"), style: .plain, target: self, action: #selector(addTapped))
        tableView.register(UITableViewCell.self, forCellReuseIdentifier: "addon")
    }
    @objc private func tabChanged() { selectedTab = tabs.selectedSegmentIndex; tableView.reloadData() }
    override func viewWillAppear(_ animated: Bool) { super.viewWillAppear(animated); tableView.reloadData() }
    override func numberOfSections(in tableView: UITableView) -> Int { selectedTab == 0 ? 1 : (selectedTab == 1 ? 2 : 1) }
    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        switch selectedTab {
        case 0: return "YOUR ADDONS"
        case 1: return section == 0 ? "RECOMMENDED" : "ADD BY MANIFEST URL"
        case 2: return "STREAM PREFERENCES"
        default: return "TRACKER SETTINGS"
        }
    }
    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        switch selectedTab {
        case 0: return max(AddonStore.shared.addons.count, 1) + 1
        case 1: return section == 0 ? official.count : 1
        case 2: return filterKeys.count
        default: return 2
        }
    }
    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "addon", for: indexPath)
        var content = cell.defaultContentConfiguration()
        content.textProperties.color = .white
        content.secondaryTextProperties.color = Theme.secondary
        cell.backgroundColor = Theme.card
        cell.accessoryView = nil
        cell.accessoryType = .none
        cell.selectionStyle = .default
        switch selectedTab {
        case 0:
            let list = AddonStore.shared.addons
            if indexPath.row == 0 {
                content.text = "Streaming services"
                content.secondaryText = "TorBox, Real-Debrid, Premiumize and AllDebrid"
                cell.accessoryType = .disclosureIndicator
                cell.accessoryView = UIImageView(image: UIImage(systemName: "chevron.right"))
                break
            }
            let addonIndex = indexPath.row - 1
            guard list.indices.contains(addonIndex) else {
                content.text = "No addons installed"
                content.secondaryText = "Tap + to add a Stremio-compatible HTTPS manifest."
                content.textProperties.color = Theme.secondary
                cell.accessoryType = .none
                break
            }
            let addon = list[addonIndex]
            content.text = addon.name
            content.secondaryText = addon.manifestURL
            content.secondaryTextProperties.numberOfLines = 2
            let toggle = UISwitch()
            toggle.isOn = !AddonStore.shared.disabledIDs.contains(addon.id)
            toggle.onTintColor = Theme.accent
            toggle.tag = addonIndex
            toggle.addTarget(self, action: #selector(toggleAddon(_:)), for: .valueChanged)
            cell.accessoryView = toggle
            cell.accessoryType = .disclosureIndicator
        case 1:
            if indexPath.section == 0 {
                let item = official[indexPath.row]
                let installed = AddonStore.shared.addons.contains { $0.manifestURL == item.url }
                content.text = item.name + (installed ? "  ✓" : "")
                content.secondaryText = item.desc
                cell.accessoryType = installed ? .checkmark : .disclosureIndicator
            } else {
                content.text = "Install from URL"
                content.secondaryText = "Paste a provider manifest URL or stremio:// link."
                cell.accessoryType = .disclosureIndicator
            }
        case 2:
            content.text = filterKeys[indexPath.row]
            content.secondaryText = "Saved on this device"
            let toggle = UISwitch()
            toggle.isOn = UserDefaults.standard.object(forKey: filterDefaults[indexPath.row]) as? Bool ?? (indexPath.row == 2)
            toggle.tag = indexPath.row
            toggle.addTarget(self, action: #selector(toggleFilter(_:)), for: .valueChanged)
            cell.accessoryView = toggle
        default:
            content.text = indexPath.row == 0 ? "Custom trackers" : "Tracker privacy"
            content.secondaryText = indexPath.row == 0
                ? "Add tracker URLs through your torrent provider."
                : "Only use trackers you trust. Tracker lists are supplied by your addon."
            content.secondaryTextProperties.numberOfLines = 3
        }
        cell.contentConfiguration = content
        return cell
    }
    @objc private func toggleAddon(_ sender: UISwitch) {
        let list = AddonStore.shared.addons
        guard list.indices.contains(sender.tag) else { return }
        AddonStore.shared.setEnabled(sender.isOn, id: list[sender.tag].id)
        tableView.reloadRows(at: [IndexPath(row: sender.tag, section: 0)], with: .none)
    }
    @objc private func toggleFilter(_ sender: UISwitch) {
        guard filterDefaults.indices.contains(sender.tag) else { return }
        UserDefaults.standard.set(sender.isOn, forKey: filterDefaults[sender.tag])
    }
    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        if selectedTab == 1 {
            if indexPath.section == 0, official.indices.contains(indexPath.row),
               let url = URL(string: official[indexPath.row].url) { install(url) }
            else { addTapped() }
        } else if selectedTab == 0, indexPath.row == 0 {
            navigationController?.pushViewController(DebridServicesViewController(), animated: true)
        } else if selectedTab == 0, indexPath.row - 1 < AddonStore.shared.addons.count {
            let addon = AddonStore.shared.addons[indexPath.row - 1]
            let alert = UIAlertController(title: addon.name, message: addon.manifestURL, preferredStyle: .actionSheet)
            alert.addAction(UIAlertAction(title: "Refresh manifest", style: .default) { [weak self] _ in
                if let url = URL(string: addon.manifestURL) { self?.install(url) }
            })
            alert.addAction(UIAlertAction(title: "Copy manifest URL", style: .default) { _ in
                UIPasteboard.general.string = addon.manifestURL
            })
            alert.addAction(UIAlertAction(title: "Remove addon", style: .destructive) { [weak self] _ in
                AddonStore.shared.remove(at: indexPath.row - 1); self?.tableView.reloadData()
            })
            alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
            alert.popoverPresentationController?.sourceView = tableView
            alert.popoverPresentationController?.sourceRect = tableView.rectForRow(at: indexPath)
            present(alert, animated: true)
        } else if selectedTab == 3, indexPath.row == 0 {
            let alert = UIAlertController(title: "Custom trackers", message: "Tracker URLs are read from each provider's stream result. Add or edit trackers in the provider that supplies the torrent.", preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "OK", style: .default)); present(alert, animated: true)
        }
    }
    @objc private func addTapped() {
        let alert = UIAlertController(title: "Add addon", message: "Paste a Stremio-compatible HTTPS manifest URL.", preferredStyle: .alert)
        alert.addTextField { field in
            field.placeholder = "https://example.com/manifest.json"
            field.keyboardType = .URL
            field.autocapitalizationType = .none
            field.autocorrectionType = .no
        }
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        alert.addAction(UIAlertAction(title: "Install", style: .default) { [weak self] _ in
            let value = alert.textFields?.first?.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let normalized = value.hasPrefix("stremio://") ? "https://" + value.dropFirst("stremio://".count) : value
            guard let url = URL(string: normalized) else { return }
            self?.install(url)
        })
        present(alert, animated: true)
    }
    private func install(_ url: URL) {
        let spinner = UIActivityIndicatorView(style: .large)
        spinner.center = view.center
        spinner.startAnimating()
        view.addSubview(spinner)
        StremioClient.shared.installAddon(manifestURL: url) { [weak self] result in
            spinner.removeFromSuperview()
            guard let self = self else { return }
            switch result {
            case .success(let addon):
                AddonStore.shared.add(addon)
                self.tabs.selectedSegmentIndex = 0
                self.selectedTab = 0
                self.tableView.reloadData()
            case .failure(let error):
                let alert = UIAlertController(title: "Addon not installed", message: error.localizedDescription, preferredStyle: .alert)
                alert.addAction(UIAlertAction(title: "OK", style: .default))
                self.present(alert, animated: true)
            }
        }
    }
}
extension MediaItem {
    init(resolvedFrom other: MediaItem, imdbId: String) {
        id = imdbId; type = other.type; name = other.name
        poster = other.poster; background = other.background
        description = other.description; releaseInfo = other.releaseInfo
        year = other.year; imdbRating = other.imdbRating
        genres = other.genres; runtime = other.runtime
        director = other.director; cast = other.cast
        videos = other.videos; trailerId = other.trailerId
        tmdbId = other.tmdbId
    }
}
