import Foundation

final class M3UParser {
    static let maxItems = 60000

    private let account: Account
    private let baseURL: URL
    private let onBatch: ([MediaItem]) -> Void
    private let isCancelled: () -> Bool
    private let completion: (Int, String?) -> Void

    private var total = 0
    private var batch: [MediaItem] = []
    private var pendingName: String?
    private var pendingGroup = ""
    private var pendingLogo: String?
    private var hlsVariant: URL?
    private var expectVariant = false
    private var isMediaPlaylist = false
    private var stopped = false

    private init(account: Account,
                 baseURL: URL,
                 onBatch: @escaping ([MediaItem]) -> Void,
                 isCancelled: @escaping () -> Bool,
                 completion: @escaping (Int, String?) -> Void) {
        self.account = account
        self.baseURL = baseURL
        self.onBatch = onBatch
        self.isCancelled = isCancelled
        self.completion = completion
    }

    static func parse(fileURL: URL,
                      baseURL: URL,
                      account: Account,
                      onBatch: @escaping ([MediaItem]) -> Void,
                      isCancelled: @escaping () -> Bool,
                      completion: @escaping (Int, String?) -> Void) {
        let parser = M3UParser(account: account,
                               baseURL: baseURL,
                               onBatch: onBatch,
                               isCancelled: isCancelled,
                               completion: completion)
        parser.run(fileURL: fileURL)
    }

    private func run(fileURL: URL) {
        guard let handle = try? FileHandle(forReadingFrom: fileURL) else {
            completion(0, "Liste dosyası açılamadı.")
            return
        }
        defer { handle.closeFile() }

        var carry = Data()
        while !stopped && !isCancelled() {
            let chunk = handle.readData(ofLength: 262144)
            if chunk.isEmpty { break }
            carry.append(chunk)

            let parts = carry.split(separator: 0x0A, omittingEmptySubsequences: false)
            if parts.count <= 1 { continue }
            for index in 0..<(parts.count - 1) {
                process(bytes: parts[index])
                if stopped || isCancelled() { break }
            }
            carry = Data(parts[parts.count - 1])
        }

        if !stopped && !carry.isEmpty && !isCancelled() {
            process(bytes: carry)
        }
        if !isCancelled() {
            if total == 0 {
                if let variant = hlsVariant {
                    append(name: "Yayın", group: "Yayın", logo: nil, url: variant,
                           fallback: nil, kind: .live)
                } else if isMediaPlaylist {
                    append(name: "Yayın", group: "Yayın", logo: nil, url: baseURL,
                           fallback: nil, kind: .live)
                }
            }
            flush()
        }

        var warning: String?
        if stopped {
            warning = "Liste çok büyük olduğu için ilk \(M3UParser.maxItems) öğe yüklendi."
        }
        completion(total, warning)
    }

    private func process(bytes: Data.SubSequence) {
        let data = Data(bytes)
        let line = String(data: data, encoding: .utf8)
            ?? String(data: data, encoding: .isoLatin1)
            ?? ""
        process(line: line)
    }

    private func process(line raw: String) {
        let line = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "\u{FEFF}"))
        if line.isEmpty { return }

        if line.hasPrefix("#EXTINF:") {
            let parsed = M3UParser.parseExtinf(line)
            pendingName = parsed.name
            pendingGroup = parsed.group
            pendingLogo = parsed.logo
            return
        }
        if line.hasPrefix("#EXTGRP:") {
            pendingGroup = String(line.dropFirst(8)).trimmingCharacters(in: .whitespacesAndNewlines)
            return
        }
        if line.hasPrefix("#EXT-X-TARGETDURATION") || line.hasPrefix("#EXT-X-MEDIA-SEQUENCE") {
            isMediaPlaylist = true
            return
        }
        if line.hasPrefix("#EXT-X-STREAM-INF") {
            expectVariant = true
            return
        }
        if line.hasPrefix("#") { return }

        guard let resolved = URL(string: line, relativeTo: baseURL)?.absoluteURL else {
            resetPending()
            return
        }
        guard let scheme = resolved.scheme?.lowercased(), scheme == "http" || scheme == "https" else {
            resetPending()
            return
        }

        if expectVariant {
            if hlsVariant == nil { hlsVariant = resolved }
            expectVariant = false
            resetPending()
            return
        }
        if isMediaPlaylist {
            resetPending()
            return
        }

        let name = (pendingName?.isEmpty == false ? pendingName! : "Kanal \(total + 1)")
        let group = pendingGroup.trimmingCharacters(in: .whitespacesAndNewlines)
        let kind = M3UParser.detectKind(url: resolved, group: group)
        var primary = resolved
        var fallback: String?
        if let hls = M3UParser.hlsVariant(of: resolved) {
            primary = hls
            fallback = resolved.absoluteString
        }
        append(name: name, group: group, logo: pendingLogo, url: primary,
               fallback: fallback, kind: kind)
        resetPending()
    }

    private func append(name: String,
                        group: String,
                        logo: String?,
                        url: URL,
                        fallback: String?,
                        kind: MediaKind) {
        guard total < M3UParser.maxItems else {
            stopped = true
            return
        }
        let category = group.isEmpty ? "Kategorisiz" : group
        let item = MediaItem(key: "\(account.id.uuidString)|m3u|\(url.absoluteString)",
            name: name,
            categoryID: category,
            categoryName: category,
            kind: kind,
            url: url.absoluteString,
            fallbackURL: fallback,
            logo: logo?.isEmpty == false ? logo : nil,
            accountID: account.id,
            accountName: account.name,
            seriesID: nil,
            season: nil,
            episode: nil,
            duration: nil,
            added: Date())
        batch.append(item)
        total += 1
        if batch.count >= 500 {
            flush()
        }
    }

    private func flush() {
        guard !batch.isEmpty else { return }
        let output = batch
        batch.removeAll(keepingCapacity: true)
        onBatch(output)
    }

    private func resetPending() {
        pendingName = nil
        pendingGroup = ""
        pendingLogo = nil
    }

    // MARK: - Parsing helpers

    static func parseExtinf(_ line: String) -> (name: String, group: String, logo: String?) {
        let body = String(line.dropFirst("#EXTINF:".count))
        var inQuotes = false
        var quote: Character = "\""
        var splitIndex: String.Index?

        for index in body.indices {
            let char = body[index]
            if char == "\"" || char == "'" {
                if inQuotes && char == quote {
                    inQuotes = false
                } else if !inQuotes {
                    inQuotes = true
                    quote = char
                }
            } else if char == "," && !inQuotes {
                splitIndex = index
                break
            }
        }

        let attrs: String
        var name = ""
        if let index = splitIndex {
            attrs = String(body[body.startIndex..<index])
            name = String(body[body.index(after: index)...]).trimmingCharacters(in: .whitespacesAndNewlines)
        } else {
            attrs = body
        }

        let group = attribute(attrs, key: "group-title")
        let logo = attribute(attrs, key: "tvg-logo")
        if name.isEmpty {
            name = attribute(attrs, key: "tvg-name")
        }
        return (name, group, logo)
    }

    static func attribute(_ attrs: String, key: String) -> String {
        let pattern = "(?:^|\\s)" + NSRegularExpression.escapedPattern(for: key)
            + "\\s*=\\s*(?:\"([^\"]*)\"|'([^']*)'|([^\\s,]+))"
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
            return ""
        }
        let source = attrs as NSString
        guard let match = regex.firstMatch(in: attrs, options: [],
                                           range: NSRange(location: 0, length: source.length)) else {
            return ""
        }
        for index in 1..<match.numberOfRanges {
            let range = match.range(at: index)
            if range.location != NSNotFound {
                return source.substring(with: range)
            }
        }
        return ""
    }

    static func detectKind(url: URL, group: String) -> MediaKind {
        let components = url.path.lowercased().split(separator: "/").map(String.init)
        if components.contains("series") { return .series }
        if components.contains("movie") { return .movie }
        if components.contains("live") || components.contains("hls") { return .live }

        let ext = url.pathExtension.lowercased()
        if ["mp4", "mkv", "avi", "mov", "m4v", "wmv", "flv", "webm"].contains(ext) {
            return .movie
        }
        if ["m3u8", "ts", "m3u"].contains(ext) {
            return .live
        }

        let value = group.lowercased()
        if value.contains("film") || value.contains("movie") || value.contains("vod") {
            return .movie
        }
        if value.contains("dizi") || value.contains("series") || value.contains("serie") {
            return .series
        }
        return .live
    }

    static func hlsVariant(of url: URL) -> URL? {
        guard url.pathExtension.lowercased() == "ts" else { return nil }
        let path = url.path
        guard path.contains("/live/") || path.contains("/hls/") else { return nil }
        var components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        components?.path = (path as NSString).deletingPathExtension + ".m3u8"
        return components?.url
    }
}
