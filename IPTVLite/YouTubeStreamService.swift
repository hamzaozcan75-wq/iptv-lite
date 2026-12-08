import Foundation

/// One selectable audio track of a YouTube video. YouTube serves each dubbed
/// language as its own audio-only stream, so the native fallback can play the
/// chosen language without Media Source Extensions.
struct YouTubeAudioTrack {
    let id: String
    let name: String
    let url: URL
    let isDefault: Bool
}

struct YouTubeStreamInfo {
    let videoID: String
    let title: String
    let duration: TimeInterval
    let videoURL: URL
    let audioTracks: [YouTubeAudioTrack]
}

enum YouTubeStreamError: LocalizedError {
    case invalidResponse
    case unavailable(String)
    case noAudio
    case noVideo

    var errorDescription: String? {
        switch self {
        case .invalidResponse:
            return "YouTube yanıtı okunamadı."
        case .unavailable(let reason):
            return reason
        case .noAudio:
            return "Bu videonun ses akışı bulunamadı."
        case .noVideo:
            return "Bu videonun video akışı bulunamadı."
        }
    }
}

private struct AudioCandidate {
    let format: [String: Any]
    let url: URL
    let score: Int
}

/// Resolves the separate video and audio streams of a YouTube video.
///
/// iOS 12 WebKit has no Media Source Extensions at all, so YouTube's own web
/// player can only offer the single progressive audio track. The native player
/// needs the individual adaptive streams instead. The iOS innertube client
/// hands those URLs out directly (no signature cipher), which keeps this path
/// independent from the browser and from any third-party service.
final class YouTubeStreamService {
    static let shared = YouTubeStreamService()

    private let apiKey = "AIzaSyAO_FJ2SlqU8Q4STEHLGCilw_Y9_11qcW8"
    private let clientVersion = "20.10.4"
    private let userAgent = "com.google.ios.youtube/20.10.4 " +
        "(iPhone16,2; U; CPU iOS 18_1_0 like Mac OS X;)"

    private lazy var session: URLSession = {
        let configuration = URLSessionConfiguration.default
        configuration.timeoutIntervalForRequest = 25
        configuration.timeoutIntervalForResource = 40
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        return URLSession(configuration: configuration)
    }()

    private init() {}

    func load(videoID: String,
              completion: @escaping (Result<YouTubeStreamInfo, Error>) -> Void) {
        guard let url = URL(string: "https://www.youtube.com/youtubei/v1/player?" +
                            "key=\(apiKey)&prettyPrint=false") else {
            completion(.failure(YouTubeStreamError.invalidResponse))
            return
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("5", forHTTPHeaderField: "X-Youtube-Client-Name")
        request.setValue(clientVersion, forHTTPHeaderField: "X-Youtube-Client-Version")
        request.setValue("https://www.youtube.com", forHTTPHeaderField: "Origin")
        request.setValue("tr-TR,tr;q=0.9", forHTTPHeaderField: "Accept-Language")

        let body: [String: Any] = [
            "context": [
                "client": [
                    "clientName": "IOS",
                    "clientVersion": clientVersion,
                    "hl": "tr",
                    "gl": "TR",
                    "deviceMake": "Apple",
                    "deviceModel": "iPhone16,2",
                    "osName": "iPhone",
                    "osVersion": "18.1.0.22B83"
                ]
            ],
            "videoId": videoID,
            "contentCheckOk": true,
            "racyCheckOk": true
        ]
        request.httpBody = try? JSONSerialization.data(withJSONObject: body, options: [])

        session.dataTask(with: request) { [weak self] data, _, error in
            guard let self = self else { return }
            if let error = error {
                completion(.failure(error))
                return
            }
            guard let data = data else {
                completion(.failure(YouTubeStreamError.invalidResponse))
                return
            }
            do {
                completion(.success(try self.parse(videoID: videoID, data: data)))
            } catch {
                completion(.failure(error))
            }
        }.resume()
    }

    // MARK: - Parsing

    private func parse(videoID: String, data: Data) throws -> YouTubeStreamInfo {
        guard let root = try JSONSerialization.jsonObject(with: data, options: []) as? [String: Any] else {
            throw YouTubeStreamError.invalidResponse
        }

        if let status = root["playabilityStatus"] as? [String: Any] {
            let code = status["status"] as? String ?? ""
            if code != "OK" {
                let reason = status["reason"] as? String ?? "Video şu anda oynatılamıyor."
                throw YouTubeStreamError.unavailable(reason)
            }
        }

        let details = root["videoDetails"] as? [String: Any] ?? [:]
        let title = details["title"] as? String ?? "YouTube"
        var duration = TimeInterval(Int(details["lengthSeconds"] as? String ?? "") ?? 0)

        guard let streaming = root["streamingData"] as? [String: Any],
              let formats = streaming["adaptiveFormats"] as? [[String: Any]] else {
            throw YouTubeStreamError.noVideo
        }

        if duration <= 0,
           let firstAudio = formats.first(where: { ($0["itag"] as? Int) == 140 }),
           let milliseconds = firstAudio["approxDurationMs"] as? String,
           let value = Double(milliseconds) {
            duration = value / 1000.0
        }

        let audioTracks = try self.audioTracks(from: formats)
        let videoURL = try self.videoURL(from: formats)

        return YouTubeStreamInfo(videoID: videoID,
                                 title: title,
                                 duration: duration,
                                 videoURL: videoURL,
                                 audioTracks: audioTracks)
    }

    private func audioTracks(from formats: [[String: Any]]) throws -> [YouTubeAudioTrack] {
        var order: [String] = []
        var best: [String: AudioCandidate] = [:]

        for format in formats {
            guard let mime = format["mimeType"] as? String,
                  mime.hasPrefix("audio/mp4"),
                  let urlString = format["url"] as? String,
                  let url = URL(string: urlString),
                  let track = format["audioTrack"] as? [String: Any],
                  let id = track["id"] as? String, !id.isEmpty else { continue }

            if !order.contains(id) { order.append(id) }

            // itag 140 is 128 kbps AAC and decodes on every iOS 12 iPad.
            // 139 is the 48 kbps fallback with the same audio track.
            let itag = format["itag"] as? Int ?? 0
            let bitrate = format["bitrate"] as? Int ?? 0
            let score = (itag == 140 ? 1_000_000 : 0) + bitrate
            if let current = best[id], current.score >= score { continue }
            best[id] = AudioCandidate(format: format, url: url, score: score)
        }

        var result: [YouTubeAudioTrack] = []
        for id in order {
            guard let candidate = best[id] else { continue }
            let track = candidate.format["audioTrack"] as? [String: Any] ?? [:]
            var name = track["displayName"] as? String ?? ""
            if name.isEmpty { name = YouTubeStreamService.languageName(for: id) }
            let isDefault = track["audioIsDefault"] as? Bool ?? false
            result.append(YouTubeAudioTrack(id: id,
                                            name: name,
                                            url: candidate.url,
                                            isDefault: isDefault))
        }

        guard !result.isEmpty else { throw YouTubeStreamError.noAudio }
        return result
    }

    private func videoURL(from formats: [[String: Any]]) throws -> URL {
        // Prefer 720p H.264 (itag 136); 1080p (137) is the next choice. The
        // lower ones keep very old devices usable on slow connections.
        for itag in [136, 137, 135, 134, 133, 160] {
            if let format = formats.first(where: {
                ($0["itag"] as? Int) == itag &&
                ($0["mimeType"] as? String)?.hasPrefix("video/mp4") == true &&
                ($0["url"] as? String) != nil
            }),
               let value = format["url"] as? String,
               let url = URL(string: value) {
                return url
            }
        }

        if let format = formats.first(where: {
            ($0["mimeType"] as? String)?.hasPrefix("video/mp4") == true &&
            ($0["url"] as? String) != nil
        }),
           let value = format["url"] as? String,
           let url = URL(string: value) {
            return url
        }

        throw YouTubeStreamError.noVideo
    }

    private static func languageName(for id: String) -> String {
        let code = id.split(separator: ".").first.map(String.init) ?? id
        switch code {
        case "ar": return "Arapça"
        case "de": return "Almanca"
        case "en": return "İngilizce"
        case "es": return "İspanyolca"
        case "fr": return "Fransızca"
        case "hi": return "Hintçe"
        case "id": return "Endonezce"
        case "it": return "İtalyanca"
        case "ja": return "Japonca"
        case "ko": return "Korece"
        case "pt": return "Portekizce"
        case "ru": return "Rusça"
        case "tr": return "Türkçe"
        case "uk": return "Ukraynaca"
        case "vi": return "Vietnamca"
        case "zh": return "Çince"
        default: return code.uppercased()
        }
    }
}
