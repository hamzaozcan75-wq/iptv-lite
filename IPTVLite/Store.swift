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
    private let favoriteListsURL: URL
    private let progressURL: URL
    private let cacheDirectory: URL
    private let activeFavoriteListKey = "IPTVLite.activeFavoriteListID"

    private(set) var accounts: [Account] = []
    private(set) var favorites: [Favorite] = []
    private(set) var favoriteLists: [FavoriteList] = []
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
        favoriteListsURL = directory.appendingPathComponent("favorite-lists.json")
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

    // MARK: - Favorite lists

    /// The list new favorites are added to. Falls back to the first list if
    /// the stored selection no longer exists.
    var activeFavoriteListID: UUID {
        if let raw = UserDefaults.standard.string(forKey: activeFavoriteListKey),
           let id = UUID(uuidString: raw),
           favoriteLists.contains(where: { $0.id == id }) {
            return id
        }
        return defaultFavoriteListID
    }

    var defaultFavoriteListID: UUID {
        if let first = favoriteLists.first { return first.id }
        let list = FavoriteList(name: "Favoriler", sortIndex: 0)
        favoriteLists = [list]
        encode(favoriteLists, to: favoriteListsURL)
        return list.id
    }

    func setActiveFavoriteList(_ id: UUID?) {
        let target: UUID
        if let id = id, favoriteLists.contains(where: { $0.id == id }) {
            target = id
        } else {
            target = defaultFavoriteListID
        }
        UserDefaults.standard.set(target.uuidString, forKey: activeFavoriteListKey)
    }

    func favoriteList(id: UUID?) -> FavoriteList? {
        guard let id = id else { return nil }
        return favoriteLists.first { $0.id == id }
    }

    func favoriteCount(in listID: UUID?) -> Int {
        guard let listID = listID else { return favorites.count }
        return favorites.reduce(0) { $0 + ($1.listID == listID ? 1 : 0) }
    }

    @discardableResult
    func createFavoriteList(named rawName: String) -> FavoriteList? {
        let name = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return nil }
        guard !favoriteLists.contains(where: {
            $0.name.caseInsensitiveCompare(name) == .orderedSame
        }) else { return nil }

        let list = FavoriteList(name: name,
                                createdAt: Date(),
                                sortIndex: favoriteLists.count)
        favoriteLists.append(list)
        saveFavoriteLists()
        return list
    }

    @discardableResult
    func renameFavoriteList(id: UUID, to rawName: String) -> Bool {
        let name = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty,
              let index = favoriteLists.firstIndex(where: { $0.id == id }) else {
            return false
        }
        guard !favoriteLists.contains(where: {
            $0.id != id && $0.name.caseInsensitiveCompare(name) == .orderedSame
        }) else { return false }

        favoriteLists[index].name = name
        saveFavoriteLists()
        return true
    }

    func deleteFavoriteList(id: UUID) {
        guard favoriteLists.count > 1,
              let index = favoriteLists.firstIndex(where: { $0.id == id }) else {
            return
        }
        let wasActive = UserDefaults.standard.string(forKey: activeFavoriteListKey) == id.uuidString
        favoriteLists.remove(at: index)
        favorites.removeAll { $0.listID == id }
        for position in favoriteLists.indices {
            favoriteLists[position].sortIndex = position
        }
        if wasActive {
            UserDefaults.standard.removeObject(forKey: activeFavoriteListKey)
        }
        saveFavoriteLists()
        saveFavorites()
    }

    // MARK: - Favorites

    func isFavorite(_ item: MediaItem) -> Bool {
        return favorites.contains { $0.item.key == item.key }
    }

    func isFavorite(_ item: MediaItem, in listID: UUID) -> Bool {
        return favorites.contains { $0.item.key == item.key && $0.listID == listID }
    }

    func favoriteListID(for item: MediaItem) -> UUID? {
        return favorites.first { $0.item.key == item.key }?.listID
    }

    func addFavorite(_ item: MediaItem, to listID: UUID? = nil) {
        let target = listID ?? activeFavoriteListID
        guard favoriteLists.contains(where: { $0.id == target }) else { return }
        if let index = favorites.firstIndex(where: { $0.item.key == item.key }) {
            if favorites[index].listID != target {
                favorites[index].listID = target
                saveFavorites()
            }
            return
        }
        favorites.insert(Favorite(item: item, addedAt: Date(), listID: target), at: 0)
        saveFavorites()
    }

    func moveFavorite(_ item: MediaItem, to listID: UUID) {
        guard favoriteLists.contains(where: { $0.id == listID }),
              let index = favorites.firstIndex(where: { $0.item.key == item.key }) else {
            return
        }
        guard favorites[index].listID != listID else { return }
        favorites[index].listID = listID
        saveFavorites()
    }

    func removeFavorite(_ item: MediaItem) {
        let previous = favorites.count
        favorites.removeAll { $0.item.key == item.key }
        if favorites.count != previous {
            saveFavorites()
        }
    }

    @discardableResult
    func toggleFavorite(_ item: MediaItem) -> Bool {
        if favorites.contains(where: { $0.item.key == item.key }) {
            removeFavorite(item)
            return false
        }
        addFavorite(item)
        return true
    }

    @discardableResult
    func toggleFavorite(_ item: MediaItem, listID: UUID) -> Bool {
        if let index = favorites.firstIndex(where: { $0.item.key == item.key }) {
            if favorites[index].listID == listID {
                favorites.remove(at: index)
                saveFavorites()
                return false
            }
            favorites[index].listID = listID
            saveFavorites()
            return true
        }
        addFavorite(item, to: listID)
        return true
    }

    func favorites(in listID: UUID?) -> [Favorite] {
        let filtered: [Favorite]
        if let listID = listID {
            filtered = favorites.filter { $0.listID == listID }
        } else {
            filtered = favorites
        }
        return filtered.sorted { $0.addedAt > $1.addedAt }
    }

    func favorites(for kind: MediaKind, listID: UUID? = nil) -> [MediaItem] {
        return favorites(in: listID)
            .filter { $0.item.kind == kind }
            .map { $0.item }
    }

    func clearFavorites(in listID: UUID? = nil) {
        if let listID = listID {
            favorites.removeAll { $0.listID == listID }
        } else {
            favorites.removeAll()
        }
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

    /// Bumping this version invalidates every catalog written by an older
    /// parser. The M3U type-classification fix and the Xtream upgrade change
    /// the category set, so stale caches must not be shown after an update.
    private static let catalogCacheVersion = 2

    func catalogCacheFile(accountID: UUID, kind: MediaKind) -> URL {
        return cacheDirectory.appendingPathComponent(
            "catalog-v\(Store.catalogCacheVersion)-\(accountID.uuidString)-\(kind.rawValue).json")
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

    func catalogCacheExists(accountID: UUID, kind: MediaKind) -> Bool {
        let url = catalogCacheFile(accountID: accountID, kind: kind)
        return fileManager.fileExists(atPath: url.path)
    }

    /// Modification date of the cached catalog. This is the last time the list
    /// was replaced by a successful load; failed refreshes never touch it.
    func catalogCacheDate(accountID: UUID, kind: MediaKind) -> Date? {
        let url = catalogCacheFile(accountID: accountID, kind: kind)
        guard let attributes = try? fileManager.attributesOfItem(atPath: url.path) else {
            return nil
        }
        return attributes[.modificationDate] as? Date
    }

    func removeCatalogCache(accountID: UUID, kind: MediaKind) {
        try? fileManager.removeItem(at: catalogCacheFile(accountID: accountID, kind: kind))
    }

    func clearCache() {
        if let files = try? fileManager.contentsOfDirectory(at: cacheDirectory, includingPropertiesForKeys: nil) {
            for file in files { try? fileManager.removeItem(at: file) }
        }
    }

    private func removeCatalogCaches(accountID: UUID) {
        let prefix = "catalog-v\(Store.catalogCacheVersion)-\(accountID.uuidString)-"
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

        favoriteLists = decode([FavoriteList].self, from: favoriteListsURL) ?? []
        if favoriteLists.isEmpty {
            favoriteLists = [FavoriteList(name: "Favoriler", sortIndex: 0)]
            encode(favoriteLists, to: favoriteListsURL)
        }
        favoriteLists.sort { $0.sortIndex < $1.sortIndex }
        for index in favoriteLists.indices {
            favoriteLists[index].sortIndex = index
        }

        favorites = decode([Favorite].self, from: favoritesURL) ?? []
        favorites.sort { $0.addedAt > $1.addedAt }

        // Migrate the old flat favorites file to the default list.
        let defaultID = favoriteLists[0].id
        var migrated = false
        for index in favorites.indices where favorites[index].listID == nil {
            favorites[index].listID = defaultID
            migrated = true
        }
        if migrated {
            encode(favorites, to: favoritesURL)
        }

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

    private func saveFavoriteLists() {
        for index in favoriteLists.indices {
            favoriteLists[index].sortIndex = index
        }
        encode(favoriteLists, to: favoriteListsURL)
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
