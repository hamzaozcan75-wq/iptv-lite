import Foundation

final class M3UParser {
    #if MODERN
    // Modern iOS devices have enough RAM for the complete playlist, so the
    // 60k safety cap used on the 1 GB iPad Air is not applied.
    static let maxItems = Int.max
    #else
    static let maxItems = 60000
    #endif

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
                // Drain per-line temporaries. A large playlist has hundreds of
                // thousands of lines; without this the autoreleased strings,
                // URLs and regex objects accumulate until iOS kills the app.
                autoreleasepool {
                    process(bytes: parts[index])
                }
                if stopped || isCancelled() { break }
            }
            carry = Data(parts[parts.count - 1])
        }

        if !stopped && !carry.isEmpty && !isCancelled() {
            autoreleasepool {
                process(bytes: carry)
            }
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
        let kind = M3UParser.detectKind(url: resolved, group: group, name: name)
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

        // Parse all attributes in a single pass. The old code compiled a new
        // NSRegularExpression for every attribute of every line, which was both
        // slow and left a huge amount of autoreleased memory behind on large
        // playlists.
        let values = parseAttributes(attrs)
        let group = values["group-title"] ?? ""
        let logo = values["tvg-logo"] ?? ""
        if name.isEmpty {
            name = values["tvg-name"] ?? ""
        }
        return (name, group, logo)
    }

    private static func parseAttributes(_ attrs: String) -> [String: String] {
        var result: [String: String] = [:]
        var index = attrs.startIndex

        while index < attrs.endIndex {
            while index < attrs.endIndex, attrs[index].isWhitespace {
                index = attrs.index(after: index)
            }
            guard index < attrs.endIndex else { break }

            let keyStart = index
            while index < attrs.endIndex, attrs[index] != "=", !attrs[index].isWhitespace {
                index = attrs.index(after: index)
            }
            let key = String(attrs[keyStart..<index]).lowercased()

            while index < attrs.endIndex, attrs[index].isWhitespace {
                index = attrs.index(after: index)
            }
            guard index < attrs.endIndex, attrs[index] == "=" else { continue }
            index = attrs.index(after: index)

            while index < attrs.endIndex, attrs[index].isWhitespace {
                index = attrs.index(after: index)
            }
            guard index < attrs.endIndex else {
                if !key.isEmpty { result[key] = "" }
                break
            }

            let first = attrs[index]
            if first == "\"" || first == "'" {
                index = attrs.index(after: index)
                let valueStart = index
                while index < attrs.endIndex, attrs[index] != first {
                    index = attrs.index(after: index)
                }
                if !key.isEmpty {
                    result[key] = String(attrs[valueStart..<index])
                }
                if index < attrs.endIndex {
                    index = attrs.index(after: index)
                }
            } else {
                let valueStart = index
                while index < attrs.endIndex, !attrs[index].isWhitespace, attrs[index] != "," {
                    index = attrs.index(after: index)
                }
                if !key.isEmpty {
                    result[key] = String(attrs[valueStart..<index])
                }
            }
        }
        return result
    }

    static func detectKind(url: URL, group: String, name: String = "") -> MediaKind {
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

        // No type segment and no container extension. Xtream live streams use
        // exactly this shape: http://host/<user>/<password>/<id>. Their group
        // names often contain "Film", "VOD", "Dizi" or "Serien" (movie and
        // 24/7 channel bouquets), so classifying by the group name moved live
        // channels into the movie/series tabs. Only an episode-style title is
        // a reliable series signal here; everything else stays live.
        if looksLikeEpisode(name) { return .series }
        return .live
    }

    private static let episodePattern = try! NSRegularExpression(
        pattern: "(?i)\\bS\\d{1,2}\\s*E\\d{1,3}\\b")

    static func looksLikeEpisode(_ name: String) -> Bool {
        guard !name.isEmpty else { return false }
        let range = NSRange(name.startIndex..<name.endIndex, in: name)
        return episodePattern.firstMatch(in: name, options: [], range: range) != nil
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
