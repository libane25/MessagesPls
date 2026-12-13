import UIKit
import Security

enum DebridProvider: String, CaseIterable {
    case torbox = "TorBox"
    case realDebrid = "Real-Debrid"
    case premiumize = "Premiumize"
    case allDebrid = "AllDebrid"

    var keychainKey: String { "com.libane25.cinefinder.debrid.\(rawValue)" }
    var keyURL: URL {
        switch self {
        case .torbox: return URL(string: "https://torbox.app/settings")!
        case .realDebrid: return URL(string: "https://real-debrid.com/apitoken")!
        case .premiumize: return URL(string: "https://www.premiumize.me/account")!
        case .allDebrid: return URL(string: "https://alldebrid.com/apikeys")!
        }
    }
    var icon: String {
        switch self {
        case .torbox: return "shippingbox.fill"
        case .realDebrid: return "circle.lefthalf.filled"
        case .premiumize: return "checkmark.seal.fill"
        case .allDebrid: return "a.square.fill"
        }
    }
    var tint: UIColor {
        switch self {
        case .torbox: return UIColor.systemTeal
        case .realDebrid: return UIColor.systemCyan
        case .premiumize: return UIColor.systemOrange
        case .allDebrid: return UIColor.systemYellow
        }
    }
}

enum DebridKeychain {
    static func read(_ provider: DebridProvider) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "CineFinder.Debrid",
            kSecAttrAccount as String: provider.rawValue,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }
    static func save(_ key: String, for provider: DebridProvider) -> Bool {
        let base: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "CineFinder.Debrid",
            kSecAttrAccount as String: provider.rawValue
        ]
        SecItemDelete(base as CFDictionary)
        var item = base
        item[kSecValueData as String] = Data(key.utf8)
        item[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        return SecItemAdd(item as CFDictionary, nil) == errSecSuccess
    }
    static func remove(_ provider: DebridProvider) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "CineFinder.Debrid",
            kSecAttrAccount as String: provider.rawValue
        ]
        SecItemDelete(query as CFDictionary)
    }
}

enum DebridAPI {
    static func validate(_ key: String, provider: DebridProvider,
                         completion: @escaping (Result<String, Error>) -> Void) {
        let urlString: String
        switch provider {
        case .torbox: urlString = "https://api.torbox.app/v1/api/user/me"
        case .realDebrid: urlString = "https://api.real-debrid.com/rest/1.0/user"
        case .premiumize: urlString = "https://www.premiumize.me/api/account/info"
        case .allDebrid: urlString = "https://api.alldebrid.com/v4/user"
        }
        guard let url = URL(string: urlString) else {
            completion(.failure(NSError(domain: "Debrid", code: 1))); return
        }
        var request = URLRequest(url: url)
        request.timeoutInterval = 20
        request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if provider == .allDebrid {
            var components = URLComponents(url: url, resolvingAgainstBaseURL: false)!
            components.queryItems = [URLQueryItem(name: "agent", value: "CineFinder")]
            request.url = components.url
        }
        URLSession.shared.dataTask(with: request) { data, response, error in
            if let error = error { completion(.failure(error)); return }
            guard let http = response as? HTTPURLResponse,
                  let data = data, (200...299).contains(http.statusCode),
                  let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                let code = (response as? HTTPURLResponse)?.statusCode ?? -1
                completion(.failure(NSError(domain: "Debrid", code: code,
                    userInfo: [NSLocalizedDescriptionKey: "The service rejected the key or could not be reached (HTTP \(code))."])))
                return
            }
            let valid: Bool
            switch provider {
            case .torbox: valid = object["success"] as? Bool == true
            case .realDebrid: valid = object["id"] != nil
            case .premiumize: valid = object["status"] as? String == "success"
            case .allDebrid: valid = object["status"] as? String == "success"
            }
            guard valid else {
                let message = (object["message"] as? String) ?? (object["detail"] as? String) ?? "The API key is invalid."
                completion(.failure(NSError(domain: "Debrid", code: 2,
                    userInfo: [NSLocalizedDescriptionKey: message])))
                return
            }
            let account: String
            switch provider {
            case .torbox:
                let dataObject = object["data"] as? [String: Any] ?? [:]
                account = (dataObject["email"] as? String) ?? (dataObject["username"] as? String) ?? "Connected"
            case .realDebrid: account = (object["username"] as? String) ?? "Connected"
            case .premiumize: account = (object["customer_id"].map { String(describing: $0) }) ?? "Connected"
            case .allDebrid:
                let dataObject = object["data"] as? [String: Any] ?? [:]
                let user = dataObject["user"] as? [String: Any] ?? [:]
                account = (user["username"] as? String) ?? "Connected"
            }
            completion(.success(account))
        }.resume()
    }
}

final class DebridServicesViewController: UITableViewController {
    private var expanded: Set<DebridProvider> = [.realDebrid]
    private var statuses: [DebridProvider: String] = [:]
    private var busy = Set<DebridProvider>()
    private var keyFields: [DebridProvider: UITextField] = [:]

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Streaming services"
        view.backgroundColor = Theme.background
        tableView.backgroundColor = Theme.background
        tableView.separatorStyle = .none
        tableView.rowHeight = UITableView.automaticDimension
        tableView.estimatedRowHeight = 86
        tableView.register(UITableViewCell.self, forCellReuseIdentifier: "debrid")
        for provider in DebridProvider.allCases {
            if let key = DebridKeychain.read(provider), !key.isEmpty {
                busy.insert(provider)
                DebridAPI.validate(key, provider: provider) { [weak self] result in
                    DispatchQueue.main.async {
                        self?.busy.remove(provider)
                        switch result {
                        case .success(let account): self?.statuses[provider] = "Connected · \(account)"
                        case .failure: self?.statuses[provider] = "Saved key · reconnect required"
                        }
                        self?.tableView.reloadData()
                    }
                }
            }
        }
    }

    override func numberOfSections(in tableView: UITableView) -> Int { DebridProvider.allCases.count }
    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        let provider = DebridProvider.allCases[section]
        return expanded.contains(provider) ? 2 : 1
    }
    override func tableView(_ tableView: UITableView, heightForHeaderInSection section: Int) -> CGFloat { 10 }
    override func tableView(_ tableView: UITableView, viewForHeaderInSection section: Int) -> UIView? {
        let spacer = UIView(); spacer.backgroundColor = .clear; return spacer
    }
    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "debrid", for: indexPath)
        cell.backgroundColor = Theme.card
        cell.selectionStyle = .none
        cell.contentView.subviews.forEach { $0.removeFromSuperview() }
        let provider = DebridProvider.allCases[indexPath.section]
        if indexPath.row == 0 {
            let icon = UIImageView(image: UIImage(systemName: provider.icon))
            icon.tintColor = provider.tint
            icon.contentMode = .scaleAspectFit
            let name = UILabel()
            name.text = provider.rawValue
            name.font = .systemFont(ofSize: 17, weight: .semibold)
            name.textColor = .white
            let status = UILabel()
            status.text = busy.contains(provider) ? "Checking…" : (statuses[provider] ?? (DebridKeychain.read(provider) == nil ? "Not connected" : "Saved key"))
            status.font = .systemFont(ofSize: 13, weight: .medium)
            status.textColor = statuses[provider]?.hasPrefix("Connected") == true ? .systemGreen : Theme.secondary
            let arrow = UIImageView(image: UIImage(systemName: expanded.contains(provider) ? "chevron.up" : "chevron.down"))
            arrow.tintColor = Theme.secondary
            [icon, name, status, arrow].forEach { $0.translatesAutoresizingMaskIntoConstraints = false; cell.contentView.addSubview($0) }
            NSLayoutConstraint.activate([
                icon.leadingAnchor.constraint(equalTo: cell.contentView.leadingAnchor, constant: 18),
                icon.centerYAnchor.constraint(equalTo: cell.contentView.centerYAnchor),
                icon.widthAnchor.constraint(equalToConstant: 42), icon.heightAnchor.constraint(equalToConstant: 42),
                name.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 14),
                name.topAnchor.constraint(equalTo: cell.contentView.topAnchor, constant: 15),
                status.leadingAnchor.constraint(equalTo: name.leadingAnchor),
                status.topAnchor.constraint(equalTo: name.bottomAnchor, constant: 4),
                status.bottomAnchor.constraint(equalTo: cell.contentView.bottomAnchor, constant: -15),
                arrow.trailingAnchor.constraint(equalTo: cell.contentView.trailingAnchor, constant: -20),
                arrow.centerYAnchor.constraint(equalTo: cell.contentView.centerYAnchor),
                arrow.widthAnchor.constraint(equalToConstant: 18)
            ])
            cell.accessoryType = .none
        } else {
            let stack = UIStackView()
            stack.axis = .vertical
            stack.spacing = 12
            stack.translatesAutoresizingMaskIntoConstraints = false
            let field = UITextField()
            field.text = DebridKeychain.read(provider)
            field.placeholder = "Paste your API key"
            field.isSecureTextEntry = true
            field.autocapitalizationType = .none
            field.autocorrectionType = .no
            field.textColor = .white
            field.tintColor = Theme.accent
            field.backgroundColor = UIColor.white.withAlphaComponent(0.06)
            field.layer.cornerRadius = 9
            field.setLeftPaddingPoints(12)
            field.heightAnchor.constraint(equalToConstant: 46).isActive = true
            keyFields[provider] = field
            let connect = UIButton(type: .system)
            connect.setTitle(busy.contains(provider) ? "Connecting…" : "Connect", for: .normal)
            connect.titleLabel?.font = .systemFont(ofSize: 16, weight: .bold)
            connect.setTitleColor(.white, for: .normal)
            connect.backgroundColor = Theme.accent
            connect.layer.cornerRadius = 23
            connect.heightAnchor.constraint(equalToConstant: 46).isActive = true
            connect.isEnabled = !busy.contains(provider)
            connect.tag = indexPath.section
            connect.addTarget(self, action: #selector(connectTapped(_:)), for: .touchUpInside)
            let help = UIButton(type: .system)
            help.setTitle("ⓘ  Where do I find my key?", for: .normal)
            help.contentHorizontalAlignment = .left
            help.titleLabel?.font = .systemFont(ofSize: 14, weight: .semibold)
            help.setTitleColor(.white, for: .normal)
            help.tag = indexPath.section
            help.addTarget(self, action: #selector(helpTapped(_:)), for: .touchUpInside)
            stack.addArrangedSubview(field); stack.addArrangedSubview(connect); stack.addArrangedSubview(help)
            cell.contentView.addSubview(stack)
            NSLayoutConstraint.activate([
                stack.topAnchor.constraint(equalTo: cell.contentView.topAnchor, constant: 14),
                stack.leadingAnchor.constraint(equalTo: cell.contentView.leadingAnchor, constant: 18),
                stack.trailingAnchor.constraint(equalTo: cell.contentView.trailingAnchor, constant: -18),
                stack.bottomAnchor.constraint(equalTo: cell.contentView.bottomAnchor, constant: -16)
            ])
        }
        return cell
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        let provider = DebridProvider.allCases[indexPath.section]
        if indexPath.row == 0 {
            if expanded.contains(provider) { expanded.remove(provider) } else { expanded.insert(provider) }
            tableView.reloadSections(IndexSet(integer: indexPath.section), with: .automatic)
        }
    }

    @objc private func connectTapped(_ sender: UIButton) {
        let provider = DebridProvider.allCases[sender.tag]
        guard let key = keyFields[provider]?.text?.trimmingCharacters(in: .whitespacesAndNewlines),
              !key.isEmpty else {
            showAlert("API key required", "Paste your \(provider.rawValue) API key first.")
            return
        }
        keyFields[provider]?.resignFirstResponder()
        busy.insert(provider)
        tableView.reloadSections(IndexSet(integer: sender.tag), with: .none)
        DebridAPI.validate(key, provider: provider) { [weak self] result in
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.busy.remove(provider)
                switch result {
                case .success(let account):
                    if DebridKeychain.save(key, for: provider) {
                        self.statuses[provider] = "Connected · \(account)"
                    } else {
                        self.statuses[provider] = "Keychain save failed"
                    }
                case .failure(let error):
                    self.statuses[provider] = "Not connected"
                    self.showAlert("Connection failed", error.localizedDescription)
                }
                self.tableView.reloadSections(IndexSet(integer: sender.tag), with: .automatic)
            }
        }
    }

    @objc private func helpTapped(_ sender: UIButton) {
        let provider = DebridProvider.allCases[sender.tag]
        let alert = UIAlertController(title: "Find your \(provider.rawValue) key",
            message: "Open the provider's account page, copy its API key, then return here and paste it.", preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "Open account page", style: .default) { _ in
            UIApplication.shared.open(provider.keyURL)
        })
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        present(alert, animated: true)
    }

    private func showAlert(_ title: String, _ message: String) {
        let alert = UIAlertController(title: title, message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "OK", style: .default))
        present(alert, animated: true)
    }
}

private extension UITextField {
    func setLeftPaddingPoints(_ amount: CGFloat) {
        let padding = UIView(frame: CGRect(x: 0, y: 0, width: amount, height: 1))
        leftView = padding
        leftViewMode = .always
    }
}
