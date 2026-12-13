import UIKit
import AVKit
import SafariServices

// MARK: - App

@main
final class AppDelegate: UIResponder, UIApplicationDelegate {
    var window: UIWindow?
    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        let window = UIWindow(frame: UIScreen.main.bounds)
        window.rootViewController = UINavigationController(rootViewController: CatalogueViewController())
        window.overrideUserInterfaceStyle = .dark
        window.makeKeyAndVisible()
        self.window = window
        return true
    }
}

// MARK: - Stremio-compatible models

struct MediaItem: Codable {
    let id: String
    let type: String?
    let name: String
    let poster: String?
    let background: String?
    let description: String?
    let releaseInfo: String?
    let year: Int?
    let imdbRating: String?
    let genres: [String]?
    let runtime: String?
    let director: [String]?
    let cast: [String]?
    let website: String?
}

struct CatalogResponse: Decodable { let metas: [MediaItem]? }
struct MetaResponse: Decodable { let meta: MediaItem? }

struct StreamItem: Decodable {
    let name: String?
    let title: String?
    let url: String?
    let externalUrl: String?
    let infoHash: String?
    let ytId: String?
    let behaviorHints: [String: String]?
}

struct StreamResponse: Decodable { let streams: [StreamItem]? }

struct AddonManifest: Decodable {
    let id: String
    let name: String
    let description: String?
    let resources: [ResourceValue]?
    let types: [String]?
    let idPrefixes: [String]?
}

enum ResourceValue: Decodable {
    case name(String)
    case object([String: String])
    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if let s = try? c.decode(String.self) { self = .name(s); return }
        if let o = try? c.decode([String: String].self) { self = .object(o); return }
        self = .name("")
    }
    var resourceName: String {
        switch self { case .name(let s): return s; case .object(let o): return o["name"] ?? "" }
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
        case .invalidManifest(let reason): return "This provider cannot be added: \(reason)"
        }
    }
}

final class StremioClient {
    static let shared = StremioClient()
    let cinemeta = URL(string: "https://v3-cinemeta.strem.io")!
    private let session: URLSession = {
        let c = URLSessionConfiguration.default
        c.timeoutIntervalForRequest = 20
        c.timeoutIntervalForResource = 35
        return URLSession(configuration: c)
    }()

    func catalog(type: String, catalog: String = "top", search: String? = nil, skip: Int = 0, completion: @escaping (Result<[MediaItem], Error>) -> Void) {
        var components = URLComponents(url: cinemeta.appendingPathComponent("catalog/\(type)/\(catalog).json"), resolvingAgainstBaseURL: false)!
        var items = [URLQueryItem(name: "skip", value: String(skip))]
        if let search = search, !search.isEmpty { items.append(URLQueryItem(name: "search", value: search)) }
        components.queryItems = items
        get(components.url!) { (result: Result<CatalogResponse, Error>) in
            completion(result.map { $0.metas ?? [] })
        }
    }

    func metadata(type: String, id: String, completion: @escaping (Result<MediaItem, Error>) -> Void) {
        let url = cinemeta.appendingPathComponent("meta/\(type)/\(id).json")
        get(url) { (result: Result<MetaResponse, Error>) in
            switch result {
            case .success(let response):
                if let meta = response.meta { completion(.success(meta)) } else { completion(.failure(CineError.noData)) }
            case .failure(let error): completion(.failure(error))
            }
        }
    }

    func installAddon(manifestURL: URL, completion: @escaping (Result<InstalledAddon, Error>) -> Void) {
        get(manifestURL) { (result: Result<AddonManifest, Error>) in
            switch result {
            case .failure(let error): completion(.failure(error))
            case .success(let manifest):
                guard let scheme = manifestURL.scheme?.lowercased(), scheme == "https" else {
                    completion(.failure(CineError.invalidManifest("Use an HTTPS manifest URL."))); return
                }
                let base = manifestURL.lastPathComponent == "manifest.json" ? manifestURL.deletingLastPathComponent() : manifestURL
                let resources = (manifest.resources ?? []).map { $0.resourceName }
                guard resources.contains("stream") else {
                    completion(.failure(CineError.invalidManifest("It does not provide stream results."))); return
                }
                let addon = InstalledAddon(id: manifest.id, name: manifest.name, manifestURL: manifestURL.absoluteString,
                    transportURL: base.absoluteString, resources: resources, types: manifest.types ?? [],
                    idPrefixes: manifest.idPrefixes ?? [])
                completion(.success(addon))
            }
        }
    }

    func streams(for item: MediaItem, addons: [InstalledAddon], completion: @escaping ([StreamItem]) -> Void) {
        let compatible = addons.filter {
            $0.resources.contains("stream") &&
            ($0.types.isEmpty || $0.types.contains(item.type ?? "movie")) &&
            ($0.idPrefixes.isEmpty || $0.idPrefixes.contains(where: { item.id.hasPrefix($0) }))
        }
        guard !compatible.isEmpty else { completion([]); return }
        let group = DispatchGroup()
        let lock = NSLock()
        var all = [StreamItem]()
        for addon in compatible {
            guard let base = URL(string: addon.transportURL) else { continue }
            let type = item.type ?? "movie"
            let url = base.appendingPathComponent("stream/\(type)/\(item.id).json")
            group.enter()
            get(url) { (result: Result<StreamResponse, Error>) in
                if case .success(let response) = result, let streams = response.streams {
                    lock.lock(); all.append(contentsOf: streams); lock.unlock()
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
            guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode), let data = data else {
                DispatchQueue.main.async { completion(.failure(CineError.badResponse)) }; return
            }
            do {
                let value = try JSONDecoder().decode(T.self, from: data)
                DispatchQueue.main.async { completion(.success(value)) }
            } catch { DispatchQueue.main.async { completion(.failure(error)) } }
        }.resume()
    }
}

// MARK: - Add-on storage

final class AddonStore {
    static let shared = AddonStore()
    private let key = "CineFinder.installedAddons"
    var addons: [InstalledAddon] {
        get {
            guard let data = UserDefaults.standard.data(forKey: key),
                  let value = try? JSONDecoder().decode([InstalledAddon].self, from: data) else { return [] }
            return value
        }
        set { if let data = try? JSONEncoder().encode(newValue) { UserDefaults.standard.set(data, forKey: key) } }
    }
    func add(_ addon: InstalledAddon) { addons = addons.filter { $0.id != addon.id } + [addon] }
    func remove(at index: Int) { var list = addons; guard list.indices.contains(index) else { return }; list.remove(at: index); addons = list }
}

// MARK: - Shared UI

func makeLabel(_ text: String, size: CGFloat, weight: UIFont.Weight = .regular, color: UIColor = .label) -> UILabel {
    let label = UILabel()
    label.text = text
    label.font = .systemFont(ofSize: size, weight: weight)
    label.textColor = color
    label.numberOfLines = 0
    return label
}

final class PosterView: UIImageView {
    private var representedURL: String?
    override init(frame: CGRect) {
        super.init(frame: frame)
        contentMode = .scaleAspectFill
        clipsToBounds = true
        backgroundColor = UIColor.secondarySystemBackground
        layer.cornerRadius = 9
        image = UIImage(systemName: "film")
        tintColor = .tertiaryLabel
    }
    convenience init() { self.init(frame: .zero) }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    func load(_ string: String?) {
        representedURL = string
        image = UIImage(systemName: "film")
        guard let string = string, let url = URL(string: string) else { return }
        URLSession.shared.dataTask(with: url) { [weak self] data, _, _ in
            guard let data = data, let image = UIImage(data: data) else { return }
            DispatchQueue.main.async {
                guard self?.representedURL == string else { return }
                self?.image = image
            }
        }.resume()
    }
}

final class MovieCell: UITableViewCell {
    let poster = PosterView()
    let titleLabel = makeLabel("", size: 16, weight: .semibold)
    let detailLabel = makeLabel("", size: 12, color: .secondaryLabel)
    let overviewLabel = makeLabel("", size: 12, color: .secondaryLabel)
    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        backgroundColor = .clear
        contentView.addSubview(poster)
        let stack = UIStackView(arrangedSubviews: [titleLabel, detailLabel, overviewLabel])
        stack.axis = .vertical; stack.spacing = 5
        contentView.addSubview(stack)
        poster.translatesAutoresizingMaskIntoConstraints = false
        stack.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            poster.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 16),
            poster.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 9),
            poster.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -9),
            poster.widthAnchor.constraint(equalToConstant: 68),
            poster.heightAnchor.constraint(equalToConstant: 98),
            stack.leadingAnchor.constraint(equalTo: poster.trailingAnchor, constant: 13),
            stack.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -16),
            stack.centerYAnchor.constraint(equalTo: poster.centerYAnchor)
        ])
        overviewLabel.numberOfLines = 2
        accessoryType = .disclosureIndicator
        selectionStyle = .default
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    func configure(_ item: MediaItem) {
        titleLabel.text = item.name
        detailLabel.text = [item.releaseInfo, item.imdbRating.map { "★ \($0)" }].compactMap { $0 }.joined(separator: "  ·  ")
        overviewLabel.text = item.description
        poster.load(item.poster)
    }
}

// MARK: - Catalogue

final class CatalogueViewController: UIViewController, UITableViewDataSource, UITableViewDelegate, UISearchBarDelegate {
    private let table = UITableView(frame: .zero, style: .plain)
    private let search = UISearchBar()
    private let tabs = UISegmentedControl(items: ["Movies", "Series"])
    private var items = [MediaItem]()
    private var selectedType = "movie"
    private var skip = 0
    private var loading = false
    private var currentSearch: String?
    private var firstLoad = true

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "CineFinder"
        view.backgroundColor = UIColor(red: 0.035, green: 0.045, blue: 0.065, alpha: 1)
        navigationController?.navigationBar.prefersLargeTitles = true
        navigationItem.rightBarButtonItem = UIBarButtonItem(image: UIImage(systemName: "puzzlepiece.extension"), style: .plain, target: self, action: #selector(openAddons))
        tabs.selectedSegmentIndex = 0
        tabs.addTarget(self, action: #selector(changeType), for: .valueChanged)
        search.placeholder = "Search movies and series"
        search.delegate = self
        search.searchBarStyle = .minimal
        search.barStyle = .black
        let header = UIStackView(arrangedSubviews: [tabs, search])
        header.axis = .vertical; header.spacing = 8
        header.frame = CGRect(x: 0, y: 0, width: view.bounds.width, height: 100)
        table.tableHeaderView = header
        table.backgroundColor = .clear
        table.separatorColor = UIColor.separator.withAlphaComponent(0.35)
        table.dataSource = self; table.delegate = self
        table.register(MovieCell.self, forCellReuseIdentifier: "movie")
        view.addSubview(table)
        table.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            table.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            table.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            table.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            table.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
        loadCatalogue(reset: true)
    }

    @objc private func changeType() {
        selectedType = tabs.selectedSegmentIndex == 0 ? "movie" : "series"
        currentSearch = nil; search.text = nil
        loadCatalogue(reset: true)
    }

    private func loadCatalogue(reset: Bool) {
        guard !loading else { return }
        if reset { items = []; skip = 0; table.reloadData() }
        loading = true
        if firstLoad || items.isEmpty {
            let spinner = UIActivityIndicatorView(style: .large); spinner.startAnimating()
            table.backgroundView = spinner
        }
        StremioClient.shared.catalog(type: selectedType, search: currentSearch, skip: skip) { [weak self] result in
            guard let self = self else { return }
            self.loading = false; self.firstLoad = false; self.table.backgroundView = nil
            switch result {
            case .success(let values):
                if reset { self.items = values } else { self.items.append(contentsOf: values) }
                self.skip = self.items.count
                self.table.reloadData()
                if self.items.isEmpty { self.showMessage("No titles found. Try another search.") }
            case .failure(let error): self.showMessage("Could not load catalogue. \(error.localizedDescription)")
            }
        }
    }

    private func showMessage(_ text: String) {
        let label = makeLabel(text, size: 14, color: .secondaryLabel)
        label.textAlignment = .center
        table.backgroundView = label
    }

    func searchBarSearchButtonClicked(_ searchBar: UISearchBar) {
        searchBar.resignFirstResponder()
        currentSearch = searchBar.text?.trimmingCharacters(in: .whitespacesAndNewlines)
        loadCatalogue(reset: true)
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { items.count }
    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "movie", for: indexPath) as! MovieCell
        cell.configure(items[indexPath.row])
        return cell
    }
    func tableView(_ tableView: UITableView, heightForRowAt indexPath: IndexPath) -> CGFloat { 116 }
    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        let item = items[indexPath.row]
        let detail = DetailViewController(item: item)
        navigationController?.pushViewController(detail, animated: true)
    }
    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        guard !loading, !items.isEmpty, scrollView.contentOffset.y > scrollView.contentSize.height - scrollView.bounds.height - 350 else { return }
        loadCatalogue(reset: false)
    }
    @objc private func openAddons() {
        navigationController?.pushViewController(AddonManagerViewController(), animated: true)
    }
}

// MARK: - Movie details and stream results

final class DetailViewController: UIViewController, UITableViewDataSource, UITableViewDelegate {
    private var item: MediaItem
    private let table = UITableView(frame: .zero, style: .insetGrouped)
    private var streams = [StreamItem]()
    private var loading = false

    init(item: MediaItem) { self.item = item; super.init(nibName: nil, bundle: nil) }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = item.name
        view.backgroundColor = .systemBackground
        table.frame = view.bounds
        table.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        table.dataSource = self; table.delegate = self
        table.register(UITableViewCell.self, forCellReuseIdentifier: "row")
        view.addSubview(table)
        buildHeader()
        loadStreams()
        if let type = item.type {
            StremioClient.shared.metadata(type: type, id: item.id) { [weak self] result in
                if case .success(let full) = result { self?.item = full; self?.title = full.name; self?.buildHeader() }
            }
        }
    }

    private func buildHeader() {
        let container = UIView()
        let poster = PosterView()
        poster.load(item.poster)
        let title = makeLabel(item.name, size: 23, weight: .bold)
        let detail = makeLabel([item.releaseInfo, item.runtime, item.imdbRating.map { "★ \($0)" }].compactMap { $0 }.joined(separator: "  ·  "), size: 13, color: .secondaryLabel)
        let overview = makeLabel(item.description ?? "No description available.", size: 14)
        let stack = UIStackView(arrangedSubviews: [title, detail, overview])
        stack.axis = .vertical; stack.spacing = 10
        container.addSubview(poster); container.addSubview(stack)
        poster.translatesAutoresizingMaskIntoConstraints = false; stack.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            poster.topAnchor.constraint(equalTo: container.topAnchor, constant: 12),
            poster.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 16),
            poster.widthAnchor.constraint(equalToConstant: 112), poster.heightAnchor.constraint(equalToConstant: 164),
            stack.leadingAnchor.constraint(equalTo: poster.trailingAnchor, constant: 14),
            stack.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -16),
            stack.topAnchor.constraint(equalTo: poster.topAnchor),
            container.bottomAnchor.constraint(equalTo: poster.bottomAnchor, constant: 14)
        ])
        table.tableHeaderView = container
        container.frame = CGRect(x: 0, y: 0, width: view.bounds.width, height: 190)
        table.tableHeaderView = container
        table.reloadData()
    }

    private func loadStreams() {
        loading = true
        table.reloadData()
        StremioClient.shared.streams(for: item, addons: AddonStore.shared.addons) { [weak self] values in
            self?.loading = false; self?.streams = values; self?.table.reloadData()
        }
    }

    func numberOfSections(in tableView: UITableView) -> Int { 2 }
    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        if section == 0 { return 1 }
        return max(streams.count, loading || AddonStore.shared.addons.isEmpty ? 1 : 0)
    }
    func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        section == 0 ? "Movie information" : "Available streams"
    }
    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "row", for: indexPath)
        var config = cell.defaultContentConfiguration()
        if indexPath.section == 0 {
            config.text = "IMDb ID: \(item.id)"
            config.secondaryText = (item.genres ?? []).joined(separator: " · ")
            cell.accessoryType = .none
        } else if loading {
            config.text = "Checking installed providers…"
            config.secondaryText = "Only providers you add are queried."
            cell.accessoryType = .none
        } else if streams.isEmpty {
            config.text = "No streams found"
            config.secondaryText = AddonStore.shared.addons.isEmpty ? "Add a compatible provider using the puzzle icon on the catalogue." : "No provider returned a stream for this title."
            cell.accessoryType = .none
        } else {
            let stream = streams[indexPath.row]
            config.text = stream.title ?? stream.name ?? "Stream \(indexPath.row + 1)"
            config.secondaryText = stream.url != nil ? "Direct stream" : (stream.externalUrl != nil ? "Open provider" : "Unsupported stream type")
            cell.accessoryType = .disclosureIndicator
        }
        cell.contentConfiguration = config
        return cell
    }
    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        guard indexPath.section == 1, streams.indices.contains(indexPath.row) else { return }
        let stream = streams[indexPath.row]
        if let raw = stream.url, let url = URL(string: raw), ["https", "http"].contains(url.scheme?.lowercased() ?? "") {
            let player = AVPlayerViewController(); player.title = stream.title ?? item.name
            player.player = AVPlayer(url: url)
            navigationController?.pushViewController(player, animated: true); player.player?.play()
        } else if let raw = stream.externalUrl, let url = URL(string: raw), url.scheme == "https" {
            navigationController?.pushViewController(SFSafariViewController(url: url), animated: true)
        } else {
            let alert = UIAlertController(title: "Unsupported stream", message: "This result is not a direct HTTP video or HTTPS provider link supported by CineFinder.", preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "OK", style: .default)); present(alert, animated: true)
        }
    }
}

// MARK: - Add-on manager

final class AddonManagerViewController: UIViewController, UITableViewDataSource, UITableViewDelegate {
    private let table = UITableView(frame: .zero, style: .insetGrouped)
    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Providers"
        view.backgroundColor = .systemBackground
        navigationItem.rightBarButtonItem = UIBarButtonItem(barButtonSystemItem: .add, target: self, action: #selector(addProvider))
        table.frame = view.bounds; table.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        table.dataSource = self; table.delegate = self
        table.register(UITableViewCell.self, forCellReuseIdentifier: "addon")
        view.addSubview(table)
    }
    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { AddonStore.shared.addons.count }
    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "addon", for: indexPath)
        let addon = AddonStore.shared.addons[indexPath.row]
        var config = cell.defaultContentConfiguration()
        config.text = addon.name
        config.secondaryText = addon.manifestURL
        cell.contentConfiguration = config
        cell.accessoryType = .none
        return cell
    }
    @objc private func addProvider() {
        let alert = UIAlertController(title: "Add provider", message: "Enter the HTTPS manifest.json URL of a Stremio-compatible provider that you are authorized to use.", preferredStyle: .alert)
        alert.addTextField { field in field.placeholder = "https://provider.example/manifest.json"; field.keyboardType = .URL; field.autocapitalizationType = .none; field.autocorrectionType = .no }
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        alert.addAction(UIAlertAction(title: "Add", style: .default) { [weak self, weak alert] _ in
            guard let text = alert?.textFields?.first?.text?.trimmingCharacters(in: .whitespacesAndNewlines), let url = URL(string: text) else { return }
            StremioClient.shared.installAddon(manifestURL: url) { result in
                switch result {
                case .success(let addon):
                    AddonStore.shared.add(addon); self?.table.reloadData()
                case .failure(let error):
                    let errorAlert = UIAlertController(title: "Could not add provider", message: error.localizedDescription, preferredStyle: .alert)
                    errorAlert.addAction(UIAlertAction(title: "OK", style: .default)); self?.present(errorAlert, animated: true)
                }
            }
        })
        present(alert, animated: true)
    }
    func tableView(_ tableView: UITableView, trailingSwipeActionsConfigurationForRowAt indexPath: IndexPath) -> UISwipeActionsConfiguration? {
        let delete = UIContextualAction(style: .destructive, title: "Remove") { _, _, done in
            AddonStore.shared.remove(at: indexPath.row); tableView.deleteRows(at: [indexPath], with: .automatic); done(true)
        }
        return UISwipeActionsConfiguration(actions: [delete])
    }
}
