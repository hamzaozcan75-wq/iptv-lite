import Foundation

enum AccountMode: String, Codable {
    case m3u
    case xtream

    var title: String {
        switch self {
        case .m3u: return "M3U"
        case .xtream: return "XTREAM"
        }
    }
}

struct Account: Codable, Equatable {
    var id: UUID
    var name: String
    var mode: AccountMode
    var m3uURL: String
    var server: String
    var username: String
    var password: String
    var liveCount: Int
    var movieCount: Int
    var seriesCount: Int
    var lastOpened: Date?
    var statsUpdated: Date?
    var sortIndex: Int

    init(id: UUID = UUID(),
         name: String,
         mode: AccountMode,
         m3uURL: String = "",
         server: String = "",
         username: String = "",
         password: String = "",
         liveCount: Int = -1,
         movieCount: Int = -1,
         seriesCount: Int = -1,
         lastOpened: Date? = nil,
         statsUpdated: Date? = nil,
         sortIndex: Int = 0) {
        self.id = id
        self.name = name
        self.mode = mode
        self.m3uURL = m3uURL
        self.server = server
        self.username = username
        self.password = password
        self.liveCount = liveCount
        self.movieCount = movieCount
        self.seriesCount = seriesCount
        self.lastOpened = lastOpened
        self.statsUpdated = statsUpdated
        self.sortIndex = sortIndex
    }

    var displayHost: String {
        let raw = mode == .xtream ? server : m3uURL
        guard let url = URL(string: AccountEditor.normalizedURL(raw)) else { return raw }
        var host = url.host ?? raw
        if let port = url.port { host += ":\(port)" }
        return host
    }

    var statsText: String {
        if liveCount < 0 && movieCount < 0 && seriesCount < 0 {
            return "Henüz açılmadı"
        }
        return "Canlı \(Account.number(liveCount))   Film \(Account.number(movieCount))   Dizi \(Account.number(seriesCount))"
    }

    var m3uPlaylistURL: URL? {
        let value = AccountEditor.normalizedURL(m3uURL)
        guard let url = URL(string: value), let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https" else { return nil }
        return url
    }

    /// Some providers expose both an M3U playlist and the Xtream player API
    /// from the same endpoint. Their M3U export cannot be used as the primary
    /// catalog source: it lists every series episode as a separate entry
    /// grouped by series title, so categories and episode metadata are lost,
    /// and it can be hundreds of megabytes. `player_api.php` returns the real
    /// categories and stream counts. Such M3U accounts are loaded through the
    /// API and only fall back to the playlist when the API is unavailable.
    var xtreamEquivalent: Account? {
        guard mode == .m3u, let url = m3uPlaylistURL,
              let components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            return nil
        }
        let path = components.path.lowercased()
        let isXtreamEndpoint = path.hasSuffix("/get.php")
            || path == "get.php"
            || path.hasSuffix("/player_api.php")
            || path.hasSuffix("/panel_api.php")
        guard isXtreamEndpoint else { return nil }

        let query = components.queryItems ?? []
        func value(_ name: String) -> String {
            let raw = query.first(where: { $0.name.lowercased() == name })?.value ?? ""
            return raw.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        let user = value("username")
        let password = value("password")
        guard !user.isEmpty, !password.isEmpty else { return nil }

        var serverComponents = components
        serverComponents.query = nil
        serverComponents.fragment = nil
        guard let server = serverComponents.string, !server.isEmpty else { return nil }

        var account = self
        account.mode = .xtream
        account.server = server
        account.username = user
        account.password = password
        account.m3uURL = ""
        return account
    }

    private static let formatter: NumberFormatter = {
        let f = NumberFormatter()
        f.numberStyle = .decimal
        f.locale = Locale(identifier: "tr_TR")
        return f
    }()

    private static func number(_ value: Int) -> String {
        if value < 0 { return "—" }
        return formatter.string(from: NSNumber(value: value)) ?? "\(value)"
    }
}

enum MediaKind: String, Codable, CaseIterable {
    case live
    case movie
    case series

    var title: String {
        switch self {
        case .live: return "Canlı TV"
        case .movie: return "Filmler"
        case .series: return "Diziler"
        }
    }

    var shortTitle: String {
        switch self {
        case .live: return "Canlı"
        case .movie: return "Film"
        case .series: return "Dizi"
        }
    }

    var symbol: String {
        switch self {
        case .live: return "●"
        case .movie: return "▶"
        case .series: return "☰"
        }
    }
}

struct Category: Codable, Equatable {
    var id: String
    var name: String
    var count: Int
    var kind: MediaKind
}

struct MediaItem: Codable, Equatable {
    var key: String
    var name: String
    var categoryID: String
    var categoryName: String
    var kind: MediaKind
    var url: String
    var fallbackURL: String?
    var logo: String?
    var accountID: UUID
    var accountName: String
    var seriesID: String?
    var season: Int?
    var episode: Int?
    var duration: Double?
    var added: Date

    var isSeriesIndex: Bool {
        return kind == .series && seriesID != nil && season == nil
    }

    var playURL: URL? {
        guard !url.isEmpty, let value = URL(string: url),
              let scheme = value.scheme?.lowercased(),
              scheme == "http" || scheme == "https" else { return nil }
        return value
    }

    var displaySubtitle: String {
        if isSeriesIndex { return "\(categoryName) · Bölümler için dokun" }
        if kind == .series, let season = season {
            let ep = episode ?? 0
            return "\(accountName) · S\(season) B\(ep)"
        }
        if kind == .live { return "\(categoryName) · \(accountName)" }
        return "\(categoryName) · \(accountName)"
    }
}

struct Favorite: Codable, Equatable {
    var item: MediaItem
    var addedAt: Date
    /// The named list this favorite belongs to. Older versions stored a single
    /// flat favorites file without this key; decoding treats it as nil and the
    /// store migrates those entries to the default list.
    var listID: UUID?

    init(item: MediaItem, addedAt: Date, listID: UUID? = nil) {
        self.item = item
        self.addedAt = addedAt
        self.listID = listID
    }
}

struct FavoriteList: Codable, Equatable {
    var id: UUID
    var name: String
    var createdAt: Date
    var sortIndex: Int

    init(id: UUID = UUID(),
         name: String,
         createdAt: Date = Date(),
         sortIndex: Int = 0) {
        self.id = id
        self.name = name
        self.createdAt = createdAt
        self.sortIndex = sortIndex
    }
}

struct WatchProgress: Codable, Equatable {
    var item: MediaItem
    var seconds: Double
    var duration: Double
    var updatedAt: Date
}

struct LoadedCatalog: Codable {
    var items: [MediaItem]
    var categories: [Category]
    var warning: String?
}
