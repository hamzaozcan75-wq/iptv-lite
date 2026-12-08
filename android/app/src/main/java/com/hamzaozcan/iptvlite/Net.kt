package com.hamzaozcan.iptvlite

import org.json.JSONArray
import org.json.JSONObject
import java.io.BufferedReader
import java.io.File
import java.io.IOException
import java.io.StringReader
import java.net.HttpURLConnection
import java.net.URI
import java.net.URL
import java.net.URLDecoder
import java.net.URLEncoder

/** Minimal HTTP client with manual redirect handling for http -> https. */
object Http {
    private const val USER_AGENT = "IPTVLite/1.0 (Android)"

    fun get(url: String, timeoutMs: Int = 30_000,
            headers: Map<String, String> = emptyMap()): String {
        var current = url
        var redirects = 0
        while (true) {
            val connection = (URL(current).openConnection() as HttpURLConnection)
            connection.connectTimeout = timeoutMs
            connection.readTimeout = timeoutMs
            connection.instanceFollowRedirects = false
            connection.setRequestProperty("User-Agent", USER_AGENT)
            connection.setRequestProperty("Accept", "*/*")
            headers.forEach { (key, value) -> connection.setRequestProperty(key, value) }
            val code = connection.responseCode
            if (code in 300..399) {
                val location = connection.getHeaderField("Location")
                connection.disconnect()
                if (location.isNullOrEmpty()) throw IOException("Yönlendirme hatası")
                if (++redirects > 6) throw IOException("Çok fazla yönlendirme")
                current = URI(current).resolve(location).toString()
                continue
            }
            if (code !in 200..299) {
                val message = try {
                    connection.errorStream?.bufferedReader()?.use { it.readText() } ?: ""
                } catch (e: Exception) {
                    ""
                }
                connection.disconnect()
                throw IOException("HTTP $code ${message.take(180)}")
            }
            val text = connection.inputStream.bufferedReader(Charsets.UTF_8).use { it.readText() }
            connection.disconnect()
            return text
        }
    }

    fun downloadToFile(url: String, target: File, timeoutMs: Int = 45_000) {
        var current = url
        var redirects = 0
        while (true) {
            val connection = (URL(current).openConnection() as HttpURLConnection)
            connection.connectTimeout = timeoutMs
            connection.readTimeout = timeoutMs
            connection.instanceFollowRedirects = false
            connection.setRequestProperty("User-Agent", USER_AGENT)
            connection.setRequestProperty("Accept", "*/*")
            val code = connection.responseCode
            if (code in 300..399) {
                val location = connection.getHeaderField("Location")
                connection.disconnect()
                if (location.isNullOrEmpty()) throw IOException("Yönlendirme hatası")
                if (++redirects > 6) throw IOException("Çok fazla yönlendirme")
                current = URI(current).resolve(location).toString()
                continue
            }
            if (code !in 200..299) {
                connection.disconnect()
                throw IOException("HTTP $code")
            }
            val tmp = File(target.parentFile, "${target.name}.tmp")
            connection.inputStream.use { input ->
                tmp.outputStream().use { output ->
                    val buffer = ByteArray(16 * 1024)
                    while (true) {
                        val read = input.read(buffer)
                        if (read < 0) break
                        output.write(buffer, 0, read)
                    }
                }
            }
            connection.disconnect()
            if (target.exists()) target.delete()
            tmp.renameTo(target)
            return
        }
    }

    fun postJson(url: String, body: String, headers: Map<String, String>,
                 timeoutMs: Int = 30_000): String {
        val connection = (URL(url).openConnection() as HttpURLConnection)
        try {
            connection.connectTimeout = timeoutMs
            connection.readTimeout = timeoutMs
            connection.requestMethod = "POST"
            connection.doOutput = true
            connection.setRequestProperty("User-Agent", USER_AGENT)
            connection.setRequestProperty("Content-Type", "application/json; charset=utf-8")
            connection.setRequestProperty("Accept", "application/json")
            headers.forEach { (key, value) -> connection.setRequestProperty(key, value) }
            connection.outputStream.use { it.write(body.toByteArray(Charsets.UTF_8)) }
            val code = connection.responseCode
            if (code !in 200..299) {
                val message = try {
                    connection.errorStream?.bufferedReader()?.use { it.readText() } ?: ""
                } catch (e: Exception) {
                    ""
                }
                throw IOException("HTTP $code ${message.take(180)}")
            }
            return connection.inputStream.bufferedReader(Charsets.UTF_8).use { it.readText() }
        } finally {
            connection.disconnect()
        }
    }
}

data class ParsedPlaylist(
    val live: List<StreamItem>,
    val vod: List<StreamItem>,
    val series: List<StreamItem>,
    val liveCategories: List<Category>,
    val vodCategories: List<Category>,
    val seriesCategories: List<Category>
) {
    fun items(kind: MediaKind): List<StreamItem> = when (kind) {
        MediaKind.LIVE -> live
        MediaKind.VOD -> vod
        MediaKind.SERIES -> series
    }

    fun categories(kind: MediaKind): List<Category> = when (kind) {
        MediaKind.LIVE -> liveCategories
        MediaKind.VOD -> vodCategories
        MediaKind.SERIES -> seriesCategories
    }
}

/** Streaming-friendly M3U/M3U8 playlist parser. Keeps the provider order. */
object M3UParser {
    private const val DEFAULT_CAP = 60_000
    private val attributeRegex = Regex("""([A-Za-z0-9_-]+)="([^"]*)"""")
    private val seriesRegex = Regex("""(?i)\bS\d{1,2}\s*E\d{1,3}\b""")
    private val vodExtensions = setOf(
        "mp4", "mkv", "avi", "mov", "m4v", "webm", "flv", "wmv", "mpg", "mpeg", "divx"
    )
    private val liveExtensions = setOf("m3u8", "ts", "m3u", "rtmp", "rtsp", "mpd")

    fun parse(text: String, account: Account, cap: Int = DEFAULT_CAP): ParsedPlaylist =
        parse(BufferedReader(StringReader(text)), account, cap)

    fun parse(file: File, account: Account, cap: Int = DEFAULT_CAP): ParsedPlaylist =
        file.bufferedReader(Charsets.UTF_8).use { parse(it, account, cap) }

    fun parse(reader: BufferedReader, account: Account, cap: Int = DEFAULT_CAP): ParsedPlaylist {
        val live = mutableListOf<StreamItem>()
        val vod = mutableListOf<StreamItem>()
        val series = mutableListOf<StreamItem>()
        val liveCats = LinkedHashMap<String, Category>()
        val vodCats = LinkedHashMap<String, Category>()
        val seriesCats = LinkedHashMap<String, Category>()

        var pending: MutableMap<String, String>? = null
        var pendingName = ""
        var pendingGroup = ""
        var currentGroup = ""
        var total = 0

        fun flush(url: String) {
            if (total >= cap) return
            val name = pendingName.ifBlank { "Öğe ${total + 1}" }
            val group = pendingGroup.ifBlank { currentGroup }.ifBlank { "Diğer" }
            val kind = detectKind(name, url)
            val categoryId = "g:${kind.code}:$group"
            val category = Category(categoryId, group)
            val item = StreamItem(
                id = url,
                name = name,
                url = url,
                kind = kind,
                categoryId = categoryId,
                categoryName = group,
                icon = pending?.get("tvg-logo")?.ifBlank { null },
                accountId = account.id
            )
            when (kind) {
                MediaKind.LIVE -> {
                    if (!liveCats.containsKey(categoryId)) liveCats[categoryId] = category
                    live.add(item)
                }
                MediaKind.VOD -> {
                    if (!vodCats.containsKey(categoryId)) vodCats[categoryId] = category
                    vod.add(item)
                }
                MediaKind.SERIES -> {
                    if (!seriesCats.containsKey(categoryId)) seriesCats[categoryId] = category
                    series.add(item)
                }
            }
            total++
        }

        reader.useLines { lines ->
            lines.forEach { rawLine ->
                val line = rawLine.trim()
                if (line.isEmpty()) return@forEach
                when {
                    line.startsWith("#EXTINF", ignoreCase = true) -> {
                        val attributes = attributeRegex.findAll(line).associate {
                            it.groupValues[1].lowercase() to it.groupValues[2]
                        }
                        pending = attributes.toMutableMap()
                        pendingName = line.substringAfterLast(",", "").trim()
                            .ifBlank { attributes["tvg-name"] ?: "" }
                        pendingGroup = attributes["group-title"] ?: ""
                    }
                    line.startsWith("#EXTGRP", ignoreCase = true) -> {
                        currentGroup = line.substringAfter(":", "").trim()
                    }
                    line.startsWith("#") -> {
                        // ignore the remaining directives
                    }
                    else -> {
                        if (pending != null || pendingName.isNotEmpty()) {
                            flush(line)
                        }
                        pending = null
                        pendingName = ""
                        pendingGroup = ""
                    }
                }
            }
        }

        return ParsedPlaylist(
            live = live,
            vod = vod,
            series = series,
            liveCategories = liveCats.values.toList(),
            vodCategories = vodCats.values.toList(),
            seriesCategories = seriesCats.values.toList()
        )
    }

    fun detectKind(name: String, url: String): MediaKind {
        val path = url.substringBefore('?').lowercase()
        val lastSegment = path.substringAfterLast('/')
        val extension = if (lastSegment.contains('.')) {
            lastSegment.substringAfterLast('.')
        } else {
            ""
        }
        return when {
            extension in vodExtensions ->
                if (seriesRegex.containsMatchIn(name)) MediaKind.SERIES else MediaKind.VOD
            extension in liveExtensions || extension.isEmpty() -> MediaKind.LIVE
            seriesRegex.containsMatchIn(name) -> MediaKind.SERIES
            else -> MediaKind.VOD
        }
    }
}

/** Xtream Codes player_api client. */
class XtreamClient(val base: String, val username: String, val password: String) {

    private fun api(action: String, extra: String = ""): String {
        val url = "$base/player_api.php" +
            "?username=${encode(username)}&password=${encode(password)}" +
            "&action=$action$extra"
        return Http.get(url)
    }

    fun categories(kind: MediaKind): List<Category> {
        val action = when (kind) {
            MediaKind.LIVE -> "get_live_categories"
            MediaKind.VOD -> "get_vod_categories"
            MediaKind.SERIES -> "get_series_categories"
        }
        val array = JSONArray(api(action))
        val result = mutableListOf<Category>()
        for (i in 0 until array.length()) {
            val o = array.optJSONObject(i) ?: continue
            val id = o.optString("category_id")
            if (id.isEmpty()) continue
            result.add(Category(id, o.optString("category_name", "Kategori")))
        }
        return result
    }

    fun streams(kind: MediaKind, accountId: String, categories: List<Category>,
                cap: Int = 60_000): List<StreamItem> {
        val action = when (kind) {
            MediaKind.LIVE -> "get_live_streams"
            MediaKind.VOD -> "get_vod_streams"
            MediaKind.SERIES -> "get_series"
        }
        val array = JSONArray(api(action))
        val categoryNames = categories.associate { it.id to it.name }
        val result = mutableListOf<StreamItem>()
        for (i in 0 until array.length()) {
            if (result.size >= cap) break
            val o = array.optJSONObject(i) ?: continue
            val categoryId = o.optString("category_id")
            val categoryName = categoryNames[categoryId] ?: "Diğer"
            when (kind) {
                MediaKind.LIVE -> {
                    val id = o.optString("stream_id")
                    if (id.isEmpty()) continue
                    val url = "$base/live/${encode(username)}/${encode(password)}/$id.m3u8"
                    val alt = "$base/live/${encode(username)}/${encode(password)}/$id.ts"
                    result.add(StreamItem(
                        id = id,
                        name = o.optString("name", "Kanal $id"),
                        url = url,
                        kind = kind,
                        categoryId = categoryId,
                        categoryName = categoryName,
                        icon = o.optString("stream_icon").ifBlank { null },
                        altUrl = alt,
                        accountId = accountId
                    ))
                }
                MediaKind.VOD -> {
                    val id = o.optString("stream_id")
                    if (id.isEmpty()) continue
                    val container = o.optString("container_extension").ifBlank { "mp4" }
                    val url = "$base/movie/${encode(username)}/${encode(password)}/$id.$container"
                    result.add(StreamItem(
                        id = id,
                        name = o.optString("name", "Film $id"),
                        url = url,
                        kind = kind,
                        categoryId = categoryId,
                        categoryName = categoryName,
                        icon = o.optString("stream_icon").ifBlank { null },
                        container = container,
                        accountId = accountId
                    ))
                }
                MediaKind.SERIES -> {
                    val id = o.optString("series_id")
                    if (id.isEmpty()) continue
                    result.add(StreamItem(
                        id = id,
                        name = o.optString("name", "Dizi $id"),
                        url = "",
                        kind = kind,
                        categoryId = categoryId,
                        categoryName = categoryName,
                        icon = o.optString("cover").ifBlank { null },
                        seriesId = id,
                        accountId = accountId
                    ))
                }
            }
        }
        return result
    }

    fun episodes(seriesId: String, accountId: String): List<Episode> {
        val root = JSONObject(api("get_series_info", "&series_id=${encode(seriesId)}"))
        val result = mutableListOf<Episode>()

        fun addEpisode(o: JSONObject, seasonHint: Int) {
            val id = o.optString("id")
            if (id.isEmpty()) return
            val season = o.optString("season").toIntOrNull() ?: seasonHint
            val number = o.optString("episode_num").toIntOrNull()
                ?: o.optString("episode").toIntOrNull() ?: (result.size + 1)
            val container = o.optString("container_extension").ifBlank { "mp4" }
            val title = o.optString("title").ifBlank { "Bölüm $number" }
            val url = "$base/series/${encode(username)}/${encode(password)}/$id.$container"
            result.add(Episode(id, title, season, number, url,
                o.optString("duration")))
        }

        val episodes = root.opt("episodes")
        if (episodes is JSONObject) {
            val keys = episodes.keys()
            while (keys.hasNext()) {
                val key = keys.next()
                val seasonNumber = key.toIntOrNull() ?: 0
                val array = episodes.optJSONArray(key) ?: continue
                for (i in 0 until array.length()) {
                    val o = array.optJSONObject(i) ?: continue
                    addEpisode(o, seasonNumber)
                }
            }
        } else if (episodes is JSONArray) {
            for (i in 0 until episodes.length()) {
                val o = episodes.optJSONObject(i) ?: continue
                addEpisode(o, o.optString("season").toIntOrNull() ?: 0)
            }
        }

        return result.sortedWith(compareBy({ it.season }, { it.episode }))
    }

    companion object {
        fun encode(value: String): String =
            try { URLEncoder.encode(value, "UTF-8") } catch (e: Exception) { value }

        fun baseOf(raw: String): String {
            var value = raw.trim()
            if (value.isEmpty()) return value
            if (!value.startsWith("http://") && !value.startsWith("https://")) {
                value = "http://$value"
            }
            return try {
                val uri = URI(value)
                val scheme = uri.scheme ?: "http"
                val host = uri.host ?: return value.trimEnd('/')
                val port = if (uri.port > 0) ":${uri.port}" else ""
                "$scheme://$host$port"
            } catch (e: Exception) {
                value.trimEnd('/')
            }
        }

        /**
         * get.php based M3U accounts usually carry the same username/password
         * that the Xtream player_api accepts. Deriving them lets those accounts
         * use the richer API catalog while the stored account stays M3U.
         */
        fun derive(account: Account): XtreamClient? {
            if (account.isXtream) {
                if (account.server.isBlank() || account.username.isBlank()) return null
                return XtreamClient(baseOf(account.server), account.username, account.password)
            }
            val raw = account.playlistUrl
            if (raw.isBlank()) return null
            return try {
                val uri = URI(raw)
                val query = uri.rawQuery ?: return null
                val params = query.split('&').mapNotNull { pair ->
                    val index = pair.indexOf('=')
                    if (index <= 0) null else {
                        val key = URLDecoder.decode(pair.substring(0, index), "UTF-8")
                        val value = URLDecoder.decode(pair.substring(index + 1), "UTF-8")
                        key to value
                    }
                }.toMap()
                val user = params["username"] ?: return null
                val pass = params["password"] ?: ""
                XtreamClient(baseOf(raw), user, pass)
            } catch (e: Exception) {
                null
            }
        }
    }
}

// ---------------------------------------------------------------- YouTube

data class YTAudioTrack(
    val id: String,
    val name: String,
    val url: String,
    val isDefault: Boolean
)

data class YTStreamInfo(
    val videoId: String,
    val title: String,
    val durationMs: Long,
    val videoUrl: String,
    val audioTracks: List<YTAudioTrack>
)

/**
 * Resolves the separate video and dubbed audio streams of a YouTube video.
 * The iOS innertube client hands out direct URLs without a signature cipher,
 * which is what makes native audio-track switching possible on old WebViews
 * that cannot use YouTube's Media Source based player.
 */
object YouTubeStreamService {
    private const val API_KEY = "AIzaSyAO_FJ2SlqU8Q4STEHLGCilw_Y9_11qcW8"
    private const val CLIENT_VERSION = "20.10.4"
    private const val USER_AGENT =
        "com.google.ios.youtube/20.10.4 (iPhone16,2; U; CPU iOS 18_1_0 like Mac OS X;)"

    fun load(videoId: String): YTStreamInfo {
        val body = JSONObject()
            .put("context", JSONObject()
                .put("client", JSONObject()
                    .put("clientName", "IOS")
                    .put("clientVersion", CLIENT_VERSION)
                    .put("hl", "tr")
                    .put("gl", "TR")
                    .put("deviceMake", "Apple")
                    .put("deviceModel", "iPhone16,2")
                    .put("osName", "iPhone")
                    .put("osVersion", "18.1.0.22B83")))
            .put("videoId", videoId)
            .put("contentCheckOk", true)
            .put("racyCheckOk", true)

        val headers = mapOf(
            "X-Youtube-Client-Name" to "5",
            "X-Youtube-Client-Version" to CLIENT_VERSION,
            "Origin" to "https://www.youtube.com",
            "Accept-Language" to "tr-TR,tr;q=0.9"
        )
        val url = "https://www.youtube.com/youtubei/v1/player?key=$API_KEY&prettyPrint=false"
        val raw = Http.postJson(url, body.toString(), headers)
        val root = JSONObject(raw)

        val status = root.optJSONObject("playabilityStatus")
        val statusCode = status?.optString("status") ?: ""
        if (statusCode.isNotEmpty() && statusCode != "OK") {
            val reason = status?.optString("reason").orEmpty()
            throw IOException(reason.ifBlank { "Video şu anda oynatılamıyor." })
        }

        val details = root.optJSONObject("videoDetails") ?: JSONObject()
        val title = details.optString("title", "YouTube")
        var durationMs = (details.optString("lengthSeconds").toLongOrNull() ?: 0L) * 1000L

        val streaming = root.optJSONObject("streamingData")
            ?: throw IOException("Video akışı bulunamadı.")
        val formats = streaming.optJSONArray("adaptiveFormats")
            ?: throw IOException("Video akışı bulunamadı.")

        val audioOrder = mutableListOf<String>()
        val bestAudio = HashMap<String, Pair<String, Int>>() // id -> url, score
        val bestAudioTrack = HashMap<String, JSONObject>()

        var videoUrl: String? = null
        var fallbackVideo: String? = null
        val videoPriority = listOf(136, 137, 135, 134, 133, 160)
        val videoUrls = HashMap<Int, String>()

        for (i in 0 until formats.length()) {
            val format = formats.optJSONObject(i) ?: continue
            val mime = format.optString("mimeType")
            val directUrl = format.optString("url")
            if (directUrl.isEmpty()) continue

            if (mime.startsWith("audio/")) {
                val track = format.optJSONObject("audioTrack")
                val id = track?.optString("id").orEmpty().ifBlank { "default" }
                if (!audioOrder.contains(id)) audioOrder.add(id)
                val itag = format.optInt("itag")
                val score = (if (itag == 140) 1_000_000 else 0) + format.optInt("bitrate")
                val current = bestAudio[id]
                if (current == null || current.second < score) {
                    bestAudio[id] = directUrl to score
                    bestAudioTrack[id] = track ?: JSONObject()
                }
                if (durationMs <= 0) {
                    durationMs = format.optString("approxDurationMs").toLongOrNull() ?: 0L
                }
            } else if (mime.startsWith("video/mp4")) {
                if (fallbackVideo == null) fallbackVideo = directUrl
                videoUrls[format.optInt("itag")] = directUrl
            }
        }

        if (durationMs <= 0) {
            val first = formats.optJSONObject(0)
            durationMs = first?.optString("approxDurationMs")?.toLongOrNull() ?: 0L
        }

        for (itag in videoPriority) {
            val candidate = videoUrls[itag]
            if (!candidate.isNullOrEmpty()) {
                videoUrl = candidate
                break
            }
        }
        if (videoUrl == null) videoUrl = fallbackVideo
        if (videoUrl == null) throw IOException("Bu videonun video akışı bulunamadı.")

        val tracks = mutableListOf<YTAudioTrack>()
        for (id in audioOrder) {
            val pair = bestAudio[id] ?: continue
            val track = bestAudioTrack[id] ?: JSONObject()
            var name = track.optString("displayName")
            if (name.isBlank() && id != "default") name = languageName(id)
            if (name.isBlank()) name = "Ses"
            val isDefault = track.optBoolean("audioIsDefault", false)
            tracks.add(YTAudioTrack(id, name, pair.first, isDefault))
        }
        if (tracks.isEmpty()) throw IOException("Bu videonun ses akışı bulunamadı.")

        return YTStreamInfo(
            videoId = videoId,
            title = title,
            durationMs = durationMs,
            videoUrl = videoUrl,
            audioTracks = tracks
        )
    }

    private fun languageName(id: String): String {
        val code = id.substringBefore('.')
        return when (code) {
            "ar" -> "Arapça"
            "de" -> "Almanca"
            "en" -> "İngilizce"
            "es" -> "İspanyolca"
            "fr" -> "Fransızca"
            "hi" -> "Hintçe"
            "id" -> "Endonezce"
            "it" -> "İtalyanca"
            "ja" -> "Japonca"
            "ko" -> "Korece"
            "pt" -> "Portekizce"
            "ru" -> "Rusça"
            "tr" -> "Türkçe"
            "uk" -> "Ukraynaca"
            "vi" -> "Vietnamca"
            "zh" -> "Çince"
            else -> code.uppercase()
        }
    }
}
