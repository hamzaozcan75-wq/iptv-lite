import Foundation

struct M3ULoadResult {
    var catalogs: [MediaKind: LoadedCatalog]
    var warning: String?
    var usedCache: Bool
}

enum M3ULoader {
    static func load(account: Account) throws -> M3ULoadResult {
        guard let source = account.m3uPlaylistURL else {
            throw APIError(message: "M3U adresi geçersiz.")
        }

        let cacheURL = Store.shared.cacheFile(for: account)
        var baseURL = source
        var usedCache = false
        var networkWarning: String?

        do {
            let download = try downloadPlaylist(from: source, cacheURL: cacheURL)
            baseURL = download.finalURL
        } catch {
            let fileManager = FileManager.default
            if fileManager.fileExists(atPath: cacheURL.path) {
                usedCache = true
                networkWarning = "Liste güncellenemedi; son kaydedilen liste gösteriliyor."
            } else {
                if let api = error as? APIError {
                    throw api
                }
                throw APIError(message: "Liste indirilemedi: \(error.localizedDescription)")
            }
        }

        // Distribute items into one array per kind while parsing. The old
        // implementation built a 60k-item array and then made three filtered
        // copies of it, which doubled peak memory on the 1 GB iPad.
        var grouped: [MediaKind: [MediaItem]] = [
            .live: [],
            .movie: [],
            .series: []
        ]
        var parserWarning: String?
        M3UParser.parse(fileURL: cacheURL,
                        baseURL: baseURL,
                        account: account,
                        onBatch: { batch in
                            for item in batch {
                                grouped[item.kind, default: []].append(item)
                            }
                        },
                        isCancelled: { false },
                        completion: { _, warning in
                            parserWarning = warning
                        })

        guard grouped.values.contains(where: { !$0.isEmpty }) else {
            throw APIError(message: "Listede oynatılabilir yayın bulunamadı.")
        }

        var catalogs: [MediaKind: LoadedCatalog] = [:]
        for kind in MediaKind.allCases {
            guard let items = grouped[kind], !items.isEmpty else { continue }
            let categories = makeCategories(items: items, kind: kind)
            catalogs[kind] = LoadedCatalog(items: items,
                                           categories: categories,
                                           warning: nil)
            // Let the catalog keep the only reference to this array.
            grouped[kind] = nil
        }

        let warning = [networkWarning, parserWarning].compactMap { $0 }.joined(separator: " ")
        return M3ULoadResult(catalogs: catalogs,
                             warning: warning.isEmpty ? nil : warning,
                             usedCache: usedCache)
    }

    private static func downloadPlaylist(from url: URL,
                                         cacheURL: URL) throws -> (finalURL: URL, bytes: Int) {
        var request = URLRequest(url: url)
        request.timeoutInterval = 45
        request.setValue("IPTVLite/1.0 (iPad; iOS 12)", forHTTPHeaderField: "User-Agent")
        request.setValue("gzip, deflate", forHTTPHeaderField: "Accept-Encoding")

        let semaphore = DispatchSemaphore(value: 0)
        var outcome: Result<(URL, Int), Error>?

        let task = URLSession.shared.downloadTask(with: request) { temporaryURL, response, error in
            defer { semaphore.signal() }
            if let error = error {
                outcome = .failure(error)
                return
            }
            guard let http = response as? HTTPURLResponse else {
                outcome = .failure(APIError(message: "Sunucudan geçerli yanıt alınamadı."))
                return
            }
            guard http.statusCode >= 200 && http.statusCode < 400 else {
                outcome = .failure(APIError(message: "Liste sunucusu HTTP \(http.statusCode) döndü."))
                return
            }
            guard let temporaryURL = temporaryURL else {
                outcome = .failure(APIError(message: "Liste dosyası indirilemedi."))
                return
            }

            do {
                let fileManager = FileManager.default
                try? fileManager.createDirectory(at: cacheURL.deletingLastPathComponent(),
                                                 withIntermediateDirectories: true,
                                                 attributes: nil)
                if fileManager.fileExists(atPath: cacheURL.path) {
                    try? fileManager.removeItem(at: cacheURL)
                }
                try fileManager.copyItem(at: temporaryURL, to: cacheURL)
                let attributes = try? fileManager.attributesOfItem(atPath: cacheURL.path)
                let size = (attributes?[.size] as? NSNumber)?.intValue ?? 0
                guard size > 0 else {
                    throw APIError(message: "Liste dosyası boş.")
                }
                outcome = .success((http.url ?? url, size))
            } catch {
                outcome = .failure(error)
            }
        }
        task.resume()

        if semaphore.wait(timeout: .now() + 55) == .timedOut {
            task.cancel()
            throw APIError(message: "Liste indirme zaman aşımına uğradı.")
        }
        guard let result = outcome else {
            throw APIError(message: "Liste indirilemedi.")
        }
        switch result {
        case .success(let value):
            return value
        case .failure(let error):
            if let api = error as? APIError {
                throw api
            }
            throw APIError(message: "Liste indirilemedi: \(error.localizedDescription)")
        }
    }

    private static func makeCategories(items: [MediaItem], kind: MediaKind) -> [Category] {
        var order: [String] = []
        var counts: [String: Int] = [:]
        var names: [String: String] = [:]
        for item in items {
            if counts[item.categoryID] == nil {
                order.append(item.categoryID)
                names[item.categoryID] = item.categoryName
            }
            counts[item.categoryID, default: 0] += 1
        }
        return order.map { id in
            Category(id: id,
                     name: names[id] ?? "Kategorisiz",
                     count: counts[id] ?? 0,
                     kind: kind)
        }
    }
}
