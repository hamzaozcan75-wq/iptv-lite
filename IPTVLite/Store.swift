import Foundation

enum AccountEditor {
    static func normalizedURL(_ raw: String) -> String {
        var value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        value = value.replacingOccurrences(of: "\\", with: "")
        value = value.replacingOccurrences(of: " ", with: "")
        if value.isEmpty { return value }
        let lower = value.lowercased()
        if !lower.hasPrefix("http://") && !lower.hasPrefix("https://") {
            value = "http://" + value
        }
        return value
    }

    static func host(_ raw: String) -> String {
        guard let url = URL(string: normalizedURL(raw)) else { return raw }
        var host = url.host ?? raw
        if let port = url.port { host += ":\(port)" }
        return host
    }
}

final class Store {
    static let shared = Store()

    private let fileManager = FileManager.default
    private let directory: URL
    private let accountsURL: URL
    private let favoritesURL: URL
    private let progressURL: URL
    private let cacheDirectory: URL

    private(set) var accounts: [Account] = []
    private(set) var favorites: [Favorite] = []
    private(set) var progress: [String: WatchProgress] = [:]

    private init() {
        let base = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? fileManager.urls(for: .documentDirectory, in: .userDomainMask).first!
        directory = base.appendingPathComponent("IPTVLite", isDirectory: true)
        cacheDirectory = fileManager.urls(for: .cachesDirectory, in: .userDomainMask).first!
            .appendingPathComponent("IPTVLite", isDirectory: true)
        try? fileManager.createDirectory(at: directory, withIntermediateDirectories: true, attributes: nil)
        try? fileManager.createDirectory(at: cacheDirectory, withIntermediateDirectories: true, attributes: nil)
        accountsURL = directory.appendingPathComponent("accounts.json")
        favoritesURL = directory.appendingPathComponent("favorites.json")
        progressURL = directory.appendingPathComponent("progress.json")
        load()
    }

    // MARK: - Accounts

    func addAccount(_ account: Account) {
        var value = account
        value.sortIndex = accounts.count
        accounts.append(value)
        saveAccounts()
    }

    func updateAccount(_ account: Account) {
        guard let index = accounts.firstIndex(where: { $0.id == account.id }) else { return }
        let previous = accounts[index]
        accounts[index] = account
        // When connection details change, the old cached catalog belongs to
        // another provider. Drop it so the next open fetches fresh data.
        if previous.mode != account.mode ||
            previous.m3uURL != account.m3uURL ||
            previous.server != account.server ||
            previous.username != account.username ||
            previous.password != account.password {
            removeCatalogCaches(accountID: account.id)
            try? fileManager.removeItem(at: cacheFile(for: account))
        }
        saveAccounts()
    }

    func deleteAccount(_ id: UUID) {
        accounts.removeAll { $0.id == id }
        favorites.removeAll { $0.item.accountID == id }
        progress = progress.filter { $0.value.item.accountID != id }
        removeCatalogCaches(accountID: id)
        try? fileManager.removeItem(at: cacheDirectory.appendingPathComponent("m3u-\(id.uuidString).m3u"))
        saveAccounts()
        saveFavorites()
        saveProgress()
    }

    func moveAccount(from: Int, to: Int) {
        guard from != to, from >= 0, from < accounts.count else { return }
        let account = accounts.remove(at: from)
        let target = max(0, min(to, accounts.count))
        accounts.insert(account, at: target)
        for index in accounts.indices { accounts[index].sortIndex = index }
        saveAccounts()
    }

    func account(id: UUID) -> Account? {
        return accounts.first { $0.id == id }
    }

    // MARK: - Favorites

    func isFavorite(_ item: MediaItem) -> Bool {
        return favorites.contains { $0.item.key == item.key }
    }

    @discardableResult
    func toggleFavorite(_ item: MediaItem) -> Bool {
        if let index = favorites.firstIndex(where: { $0.item.key == item.key }) {
            favorites.remove(at: index)
            saveFavorites()
            return false
        }
        favorites.insert(Favorite(item: item, addedAt: Date()), at: 0)
        saveFavorites()
        return true
    }

    func favorites(for kind: MediaKind) -> [MediaItem] {
        return favorites
            .filter { $0.item.kind == kind }
            .sorted { $0.addedAt > $1.addedAt }
            .map { $0.item }
    }

    func clearFavorites() {
        favorites.removeAll()
        saveFavorites()
    }

    // MARK: - Progress

    func progress(for item: MediaItem) -> Double {
        return progress[item.key]?.seconds ?? 0
    }

    func saveProgress(item: MediaItem, seconds: Double, duration: Double) {
        guard item.kind != .live, seconds.isFinite, seconds > 4 else { return }
        if duration.isFinite, duration > 30, seconds >= duration - 20 {
            progress.removeValue(forKey: item.key)
        } else {
            progress[item.key] = WatchProgress(item: item,
                                               seconds: seconds,
                                               duration: duration.isFinite ? duration : 0,
                                               updatedAt: Date())
        }
        saveProgress()
    }

    func removeProgress(_ item: MediaItem) {
        progress.removeValue(forKey: item.key)
        saveProgress()
    }

    func continueItems(for kind: MediaKind) -> [MediaItem] {
        return progress.values
            .filter { $0.item.kind == kind }
            .sorted { $0.updatedAt > $1.updatedAt }
            .map { $0.item }
    }

    func clearProgress() {
        progress.removeAll()
        saveProgress()
    }

    // MARK: - Cache

    func cacheFile(for account: Account) -> URL {
        return cacheDirectory.appendingPathComponent("m3u-\(account.id.uuidString).m3u")
    }

    func catalogCacheFile(accountID: UUID, kind: MediaKind) -> URL {
        return cacheDirectory.appendingPathComponent(
            "catalog-\(accountID.uuidString)-\(kind.rawValue).json")
    }

    func saveCatalog(_ catalog: LoadedCatalog, accountID: UUID, kind: MediaKind) {
        autoreleasepool {
            guard let data = try? JSONEncoder().encode(catalog) else { return }
            try? data.write(to: catalogCacheFile(accountID: accountID, kind: kind),
                            options: .atomic)
        }
    }

    func cachedCatalog(accountID: UUID, kind: MediaKind) -> LoadedCatalog? {
        let url = catalogCacheFile(accountID: accountID, kind: kind)
        return autoreleasepool {
            guard let data = try? Data(contentsOf: url, options: .mappedIfSafe) else {
                return nil
            }
            return try? JSONDecoder().decode(LoadedCatalog.self, from: data)
        }
    }

    func catalogCacheIsFresh(accountID: UUID,
                             kind: MediaKind,
                             maxAge: TimeInterval) -> Bool {
        let url = catalogCacheFile(accountID: accountID, kind: kind)
        guard let attributes = try? fileManager.attributesOfItem(atPath: url.path),
              let modified = attributes[.modificationDate] as? Date else {
            return false
        }
        return Date().timeIntervalSince(modified) < maxAge
    }

    func clearCache() {
        if let files = try? fileManager.contentsOfDirectory(at: cacheDirectory, includingPropertiesForKeys: nil) {
            for file in files { try? fileManager.removeItem(at: file) }
        }
    }

    private func removeCatalogCaches(accountID: UUID) {
        let prefix = "catalog-\(accountID.uuidString)-"
        guard let files = try? fileManager.contentsOfDirectory(at: cacheDirectory,
                                                               includingPropertiesForKeys: nil) else {
            return
        }
        for file in files where file.lastPathComponent.hasPrefix(prefix) {
            try? fileManager.removeItem(at: file)
        }
    }

    // MARK: - Persistence

    private func load() {
        accounts = decode([Account].self, from: accountsURL) ?? []
        accounts.sort { $0.sortIndex < $1.sortIndex }
        favorites = decode([Favorite].self, from: favoritesURL) ?? []
        favorites.sort { $0.addedAt > $1.addedAt }
        let list = decode([WatchProgress].self, from: progressURL) ?? []
        var map: [String: WatchProgress] = [:]
        for entry in list { map[entry.item.key] = entry }
        progress = map
    }

    private func saveAccounts() {
        for index in accounts.indices { accounts[index].sortIndex = index }
        encode(accounts, to: accountsURL)
        NotificationCenter.default.post(name: .accountsChanged, object: nil)
    }

    private func saveFavorites() {
        encode(favorites, to: favoritesURL)
        NotificationCenter.default.post(name: .libraryChanged, object: nil)
    }

    private func saveProgress() {
        let list = Array(progress.values)
        encode(list, to: progressURL)
        NotificationCenter.default.post(name: .libraryChanged, object: nil)
    }

    private func encode<T: Encodable>(_ value: T, to url: URL) {
        guard let data = try? JSONEncoder().encode(value) else { return }
        try? data.write(to: url, options: .atomic)
    }

    private func decode<T: Decodable>(_ type: T.Type, from url: URL) -> T? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }
}
