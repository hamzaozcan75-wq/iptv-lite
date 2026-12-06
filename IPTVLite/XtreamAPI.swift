import Foundation

struct APIError: LocalizedError {
    let message: String
    var errorDescription: String? { return message }
}

struct XtreamAPI {
    #if MODERN
    // No 60k cap on modern devices; load every stream the provider returns.
    static let maxItems = Int.max
    #else
    static let maxItems = 60000
    #endif

    let account: Account
    var timeout: TimeInterval = 45

    init(account: Account) {
        self.account = account
    }

    // MARK: - Endpoints

    var baseURL: URL {
        let raw = AccountEditor.normalizedURL(account.server)
        guard var components = URLComponents(string: raw) else {
            return URL(string: "http://127.0.0.1")!
        }
        components.query = nil
        components.fragment = nil
        var path = components.path
        let lower = path.lowercased()
        for suffix in ["/get.php", "/player_api.php", "/panel_api.php"] {
            if lower.hasSuffix(suffix) {
                path = String(path.dropLast(suffix.count))
            }
        }
        while path.hasSuffix("/") { path = String(path.dropLast()) }
        components.path = path
        return components.url ?? URL(string: "http://127.0.0.1")!
    }

    func apiURL(_ action: String, extra: [URLQueryItem] = []) -> URL {
        let endpoint = baseURL.appendingPathComponent("player_api.php")
        var components = URLComponents(url: endpoint, resolvingAgainstBaseURL: false)!
        var query = [
            URLQueryItem(name: "username", value: account.username),
            URLQueryItem(name: "password", value: account.password)
        ]
        if !action.isEmpty {
            query.append(URLQueryItem(name: "action", value: action))
        }
        query.append(contentsOf: extra)
        components.queryItems = query
        return components.url!
    }

    func m3uFallbackURL() -> URL? {
        let endpoint = baseURL.appendingPathComponent("get.php")
        var components = URLComponents(url: endpoint, resolvingAgainstBaseURL: false)
        components?.queryItems = [
            URLQueryItem(name: "username", value: account.username),
            URLQueryItem(name: "password", value: account.password),
            URLQueryItem(name: "type", value: "m3u_plus"),
            URLQueryItem(name: "output", value: "ts")
        ]
        return components?.url
    }

    // MARK: - Loading

    func testConnection() throws -> String {
        let categories = try loadCategories(kind: .live)
        if categories.isEmpty {
            _ = try rows("get_live_streams")
        }
        return "Bağlantı başarılı. \(categories.count) canlı kategori bulundu."
    }

    func load(kind: MediaKind) throws -> LoadedCatalog {
        let categories = try loadCategories(kind: kind)
        let items = try loadItems(kind: kind, categories: categories)
        let counted = Self.countedCategories(categories, items: items, kind: kind)
        var warning: String?
        if items.count >= XtreamAPI.maxItems {
            warning = "Liste çok büyük olduğu için ilk \(XtreamAPI.maxItems) öğe yüklendi."
        }
        return LoadedCatalog(items: items, categories: counted, warning: warning)
    }

    func loadCategories(kind: MediaKind) throws -> [Category] {
        let action: String
        switch kind {
        case .live: action = "get_live_categories"
        case .movie: action = "get_vod_categories"
        case .series: action = "get_series_categories"
        }
        let list = try rows(action)
        var seen = Set<String>()
        var result: [Category] = []
        for row in list {
            let id = str(row["category_id"])
            let name = str(row["category_name"]).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !id.isEmpty, !name.isEmpty, seen.insert(id).inserted else { continue }
            result.append(Category(id: id, name: name, count: 0, kind: kind))
        }
        return result
    }

    func loadItems(kind: MediaKind, categories: [Category]) throws -> [MediaItem] {
        let action: String
        let idKey: String
        switch kind {
        case .live:
            action = "get_live_streams"
            idKey = "stream_id"
        case .movie:
            action = "get_vod_streams"
            idKey = "stream_id"
        case .series:
            action = "get_series"
            idKey = "series_id"
        }

        let list = try rows(action)
        var order: [String: Int] = [:]
        var names: [String: String] = [:]
        for (index, category) in categories.enumerated() {
            order[category.id] = index
            names[category.id] = category.name
        }

        let root = baseURL.absoluteString.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let user = XtreamAPI.pathEscape(account.username)
        let password = XtreamAPI.pathEscape(account.password)
        var result: [MediaItem] = []
        result.reserveCapacity(min(list.count, XtreamAPI.maxItems))

        for row in list {
            if result.count >= XtreamAPI.maxItems { break }
            let identifier = str(row[idKey])
            guard !identifier.isEmpty else { continue }
            let name = str(row["name"]).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty else { continue }

            let categoryID = str(row["category_id"])
            let categoryName = names[categoryID] ?? "Kategorisiz"
            let logo = str(row["stream_icon"]).isEmpty ? str(row["cover"]) : str(row["stream_icon"])

            var url = ""
            var fallback: String?
            var seriesID: String?
            if kind == .live {
                url = "\(root)/live/\(user)/\(password)/\(identifier).m3u8"
                fallback = "\(root)/live/\(user)/\(password)/\(identifier).ts"
            } else if kind == .movie {
                let ext = XtreamAPI.safeExtension(str(row["container_extension"]), fallback: "mp4")
                url = "\(root)/movie/\(user)/\(password)/\(identifier).\(ext)"
            } else {
                seriesID = identifier
            }

            let item = MediaItem(
                key: "\(account.id.uuidString)|\(kind.rawValue)|\(identifier)",
                name: name,
                categoryID: categoryID.isEmpty ? "kategorisiz" : categoryID,
                categoryName: categoryName,
                kind: kind,
                url: url,
                fallbackURL: fallback,
                logo: logo.isEmpty ? nil : logo,
                accountID: account.id,
                accountName: account.name,
                seriesID: seriesID,
                season: nil,
                episode: nil,
                duration: nil,
                added: Date())
            result.append(item)
        }

        let indexed = result.enumerated().map { ($0.offset, $0.element) }
        return indexed.sorted { first, second in
            let firstOrder = order[first.1.categoryID] ?? Int.max
            let secondOrder = order[second.1.categoryID] ?? Int.max
            if firstOrder != secondOrder { return firstOrder < secondOrder }
            return first.0 < second.0
        }.map { $0.1 }
    }

    func loadEpisodes(series: MediaItem) throws -> LoadedCatalog {
        guard let seriesID = series.seriesID, !seriesID.isEmpty else {
            return LoadedCatalog(items: [], categories: seriesCategory(series), warning: nil)
        }
        let object = try json(apiURL("get_series_info",
            extra: [URLQueryItem(name: "series_id", value: seriesID)]))
        guard let dictionary = object as? [String: Any] else { return emptyEpisodes(series) }
        guard let episodes = dictionary["episodes"] else { return emptyEpisodes(series) }

        let root = baseURL.absoluteString.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let user = XtreamAPI.pathEscape(account.username)
        let password = XtreamAPI.pathEscape(account.password)
        var result: [MediaItem] = []

        func appendEpisode(_ row: [String: Any], season: Int) {
            let episodeID = str(row["id"])
            guard !episodeID.isEmpty else { return }
            let number = Int(str(row["episode_num"])) ?? 0
            let title = str(row["title"]).trimmingCharacters(in: .whitespacesAndNewlines)
            let ext = XtreamAPI.safeExtension(str(row["container_extension"]), fallback: "mp4")
            let url = "\(root)/series/\(user)/\(password)/\(episodeID).\(ext)"
            let displayName: String
            if title.isEmpty || title == "0" {
                displayName = "\(series.name) · S\(season) B\(number)"
            } else {
                displayName = "\(series.name) · \(title)"
            }
            result.append(MediaItem(
                key: "\(account.id.uuidString)|episode|\(episodeID)",
                name: displayName,
                categoryID: series.categoryID,
                categoryName: series.categoryName,
                kind: .series,
                url: url,
                fallbackURL: nil,
                logo: series.logo,
                accountID: account.id,
                accountName: account.name,
                seriesID: series.seriesID,
                season: season,
                episode: number,
                duration: nil,
                added: Date()))
        }

        if let seasons = episodes as? [String: Any] {
            let keys = seasons.keys.sorted { (Int($0) ?? 0) < (Int($1) ?? 0) }
            for key in keys {
                let season = Int(key) ?? 0
                guard let list = seasons[key] as? [[String: Any]] else { continue }
                for row in list { appendEpisode(row, season: season) }
            }
        } else if let list = episodes as? [[String: Any]] {
            for row in list {
                let season = Int(str(row["season"])) ?? 1
                appendEpisode(row, season: season)
            }
        }

        result.sort {
            let firstSeason = $0.season ?? 0
            let secondSeason = $1.season ?? 0
            if firstSeason != secondSeason { return firstSeason < secondSeason }
            return ($0.episode ?? 0) < ($1.episode ?? 0)
        }
        return LoadedCatalog(items: result, categories: seriesCategory(series), warning: nil)
    }

    // MARK: - Networking

    private func rows(_ action: String, extra: [URLQueryItem] = []) throws -> [[String: Any]] {
        let object = try json(apiURL(action, extra: extra))
        if let list = object as? [[String: Any]] { return list }
        if let dictionary = object as? [String: Any] {
            if let user = dictionary["user_info"] as? [String: Any],
               let auth = user["auth"] as? NSNumber, auth.intValue == 0 {
                throw APIError(message: "Giriş başarısız. Kullanıcı adı ve şifreyi kontrol edin.")
            }
            if let list = dictionary["data"] as? [[String: Any]] { return list }
            return []
        }
        return []
    }

    private func json(_ url: URL) throws -> Any {
        let data = try fetch(url)
        do {
            return try JSONSerialization.jsonObject(with: data, options: [])
        } catch {
            throw APIError(message: "Sunucu geçerli bir yanıt göndermedi. Adresi kontrol edin.")
        }
    }

    private func fetch(_ url: URL) throws -> Data {
        var request = URLRequest(url: url)
        request.timeoutInterval = timeout
        request.setValue("IPTVLite/1.0 (iPad; iOS 12)", forHTTPHeaderField: "User-Agent")
        request.setValue("gzip, deflate", forHTTPHeaderField: "Accept-Encoding")

        let semaphore = DispatchSemaphore(value: 0)
        var result: Result<Data, Error>?
        var statusCode = 0

        let task = URLSession.shared.dataTask(with: request) { data, response, error in
            if let error = error {
                result = .failure(error)
            } else if let http = response as? HTTPURLResponse {
                statusCode = http.statusCode
                if http.statusCode >= 400 {
                    result = .failure(APIError(message: XtreamAPI.httpMessage(http.statusCode)))
                } else {
                    result = .success(data ?? Data())
                }
            } else {
                result = .success(data ?? Data())
            }
            semaphore.signal()
        }
        task.resume()

        if semaphore.wait(timeout: .now() + timeout + 5) == .timedOut {
            task.cancel()
            throw APIError(message: "Sunucu zamanında yanıt vermedi. Bağlantınızı kontrol edin.")
        }
        guard let outcome = result else {
            throw APIError(message: "Sunucudan yanıt alınamadı.")
        }
        switch outcome {
        case .failure(let error):
            if let api = error as? APIError { throw api }
            throw APIError(message: "Bağlantı hatası: \(error.localizedDescription)")
        case .success(let data):
            if data.isEmpty {
                if statusCode == 458 {
                    throw APIError(message: XtreamAPI.httpMessage(458))
                }
                throw APIError(message: "Sunucu boş yanıt gönderdi.")
            }
            return data
        }
    }

    // MARK: - Helpers

    private func emptyEpisodes(_ series: MediaItem) -> LoadedCatalog {
        return LoadedCatalog(items: [], categories: seriesCategory(series), warning: nil)
    }

    private func seriesCategory(_ series: MediaItem) -> [Category] {
        return [Category(id: series.categoryID, name: series.categoryName, count: 0, kind: .series)]
    }

    private func str(_ value: Any?) -> String {
        if let string = value as? String { return string }
        if let number = value as? NSNumber { return number.stringValue }
        return ""
    }

    private static func countedCategories(_ categories: [Category],
                                          items: [MediaItem],
                                          kind: MediaKind) -> [Category] {
        var counts: [String: Int] = [:]
        for item in items { counts[item.categoryID, default: 0] += 1 }

        #if MODERN
        // Current-iOS build: keep exactly the categories and order returned by
        // the provider. Do not append a synthetic "Kategorisiz" bucket; items
        // without a known category remain available under "Tümü".
        return categories.map {
            Category(id: $0.id, name: $0.name, count: counts[$0.id] ?? 0, kind: kind)
        }
        #else
        var result = categories.map {
            Category(id: $0.id, name: $0.name, count: counts[$0.id] ?? 0, kind: kind)
        }
        let known = Set(categories.map { $0.id })
        let missing = counts.keys.filter { !known.contains($0) }.sorted()
        for id in missing {
            result.append(Category(id: id, name: "Kategorisiz", count: counts[id] ?? 0, kind: kind))
        }
        return result
        #endif
    }

    private static func pathEscape(_ value: String) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
    }

    private static func safeExtension(_ value: String, fallback: String) -> String {
        let ext = value.lowercased()
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyz0123456789")
        guard !ext.isEmpty, ext.count <= 8,
              ext.unicodeScalars.allSatisfy({ allowed.contains($0) }) else { return fallback }
        return ext
    }

    private static func httpMessage(_ code: Int) -> String {
        switch code {
        case 401, 403:
            return "Giriş reddedildi (HTTP \(code)). Kullanıcı adı ve şifreyi kontrol edin."
        case 458:
            return "Sağlayıcı bağlantı sınırına ulaşıldı (HTTP 458). Diğer cihazlardan birini kapatıp yeniden deneyin."
        case 429:
            return "Çok fazla istek gönderildi (HTTP 429). Biraz bekleyip yeniden deneyin."
        default:
            return "Sunucu HTTP \(code) döndü."
        }
    }
}
