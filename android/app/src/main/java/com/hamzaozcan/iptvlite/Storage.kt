package com.hamzaozcan.iptvlite

import android.content.Context
import org.json.JSONArray
import org.json.JSONObject
import java.util.UUID

/** The three catalog types used across the whole app. */
enum class MediaKind(val code: String, val label: String) {
    LIVE("live", "Canlı"),
    VOD("vod", "Film"),
    SERIES("series", "Dizi");

    companion object {
        fun from(code: String?): MediaKind =
            values().firstOrNull { it.code == code } ?: LIVE
    }
}

data class Account(
    var id: String = UUID.randomUUID().toString(),
    var name: String = "",
    var mode: String = MODE_M3U,
    var playlistUrl: String = "",
    var server: String = "",
    var username: String = "",
    var password: String = ""
) {
    val isXtream: Boolean get() = mode == MODE_XTREAM

    fun toJson(): JSONObject = JSONObject()
        .put("id", id)
        .put("name", name)
        .put("mode", mode)
        .put("playlistUrl", playlistUrl)
        .put("server", server)
        .put("username", username)
        .put("password", password)

    companion object {
        const val MODE_M3U = "m3u"
        const val MODE_XTREAM = "xtream"

        fun fromJson(o: JSONObject): Account = Account(
            id = o.optString("id", UUID.randomUUID().toString()),
            name = o.optString("name", "Hesap"),
            mode = o.optString("mode", MODE_M3U),
            playlistUrl = o.optString("playlistUrl", ""),
            server = o.optString("server", ""),
            username = o.optString("username", ""),
            password = o.optString("password", "")
        )
    }
}

data class Category(val id: String, val name: String)

data class StreamItem(
    val id: String,
    val name: String,
    val url: String,
    val kind: MediaKind,
    val categoryId: String,
    val categoryName: String,
    val icon: String? = null,
    val seriesId: String? = null,
    val container: String? = null,
    val altUrl: String? = null,
    val accountId: String = ""
) {
    val key: String get() = "$accountId:${kind.code}:$id"

    fun toFavorite(): Favorite = Favorite(
        key = key,
        accountId = accountId,
        mediaId = id,
        kind = kind,
        title = name,
        url = url,
        altUrl = altUrl,
        seriesId = seriesId
    )
}

data class Episode(
    val id: String,
    val title: String,
    val season: Int,
    val episode: Int,
    val url: String,
    val duration: String = ""
)

data class Favorite(
    val key: String,
    val accountId: String,
    val mediaId: String,
    val kind: MediaKind,
    val title: String,
    val url: String,
    val altUrl: String?,
    val seriesId: String?
) {
    fun toJson(): JSONObject = JSONObject()
        .put("key", key)
        .put("accountId", accountId)
        .put("mediaId", mediaId)
        .put("kind", kind.code)
        .put("title", title)
        .put("url", url)
        .put("altUrl", altUrl ?: "")
        .put("seriesId", seriesId ?: "")

    companion object {
        fun fromJson(o: JSONObject): Favorite = Favorite(
            key = o.optString("key"),
            accountId = o.optString("accountId"),
            mediaId = o.optString("mediaId"),
            kind = MediaKind.from(o.optString("kind")),
            title = o.optString("title"),
            url = o.optString("url"),
            altUrl = o.optString("altUrl").ifEmpty { null },
            seriesId = o.optString("seriesId").ifEmpty { null }
        )
    }
}

data class Resume(
    val key: String,
    val title: String,
    val url: String,
    val kind: MediaKind,
    val position: Long,
    val duration: Long,
    val updatedAt: Long
) {
    fun toJson(): JSONObject = JSONObject()
        .put("key", key)
        .put("title", title)
        .put("url", url)
        .put("kind", kind.code)
        .put("position", position)
        .put("duration", duration)
        .put("updatedAt", updatedAt)

    companion object {
        fun fromJson(o: JSONObject): Resume = Resume(
            key = o.optString("key"),
            title = o.optString("title"),
            url = o.optString("url"),
            kind = MediaKind.from(o.optString("kind")),
            position = o.optLong("position"),
            duration = o.optLong("duration"),
            updatedAt = o.optLong("updatedAt")
        )
    }
}

/** Small JSON-backed store. Accounts and favorites survive restarts. */
class Store(context: Context) {
    private val prefs = context.getSharedPreferences("iptvlite", Context.MODE_PRIVATE)

    val accounts = mutableListOf<Account>()
    val favorites = mutableListOf<Favorite>()
    val resume = mutableListOf<Resume>()

    init {
        loadAccounts()
        loadFavorites()
        loadResume()
    }

    private fun loadAccounts() {
        accounts.clear()
        readArray("accounts").forEach { accounts.add(Account.fromJson(it)) }
    }

    private fun loadFavorites() {
        favorites.clear()
        readArray("favorites").forEach { favorites.add(Favorite.fromJson(it)) }
    }

    private fun loadResume() {
        resume.clear()
        readArray("resume").forEach { resume.add(Resume.fromJson(it)) }
    }

    private fun readArray(key: String): List<JSONObject> {
        val raw = prefs.getString(key, null) ?: return emptyList()
        return try {
            val array = JSONArray(raw)
            (0 until array.length()).mapNotNull { index ->
                array.optJSONObject(index)
            }
        } catch (e: Exception) {
            emptyList()
        }
    }

    private fun writeArray(key: String, values: List<JSONObject>) {
        val array = JSONArray()
        values.forEach { array.put(it) }
        prefs.edit().putString(key, array.toString()).apply()
    }

    fun addOrUpdate(account: Account) {
        val index = accounts.indexOfFirst { it.id == account.id }
        if (index >= 0) accounts[index] = account else accounts.add(account)
        writeArray("accounts", accounts.map { it.toJson() })
    }

    fun deleteAccount(accountId: String) {
        accounts.removeAll { it.id == accountId }
        favorites.removeAll { it.accountId == accountId }
        resume.removeAll { it.key.startsWith("$accountId:") }
        writeArray("accounts", accounts.map { it.toJson() })
        writeArray("favorites", favorites.map { it.toJson() })
        writeArray("resume", resume.map { it.toJson() })
    }

    fun findAccount(id: String?): Account? = accounts.firstOrNull { it.id == id }

    fun isFavorite(key: String): Boolean = favorites.any { it.key == key }

    fun toggleFavorite(item: StreamItem): Boolean {
        val existing = favorites.indexOfFirst { it.key == item.key }
        if (existing >= 0) {
            favorites.removeAt(existing)
            writeArray("favorites", favorites.map { it.toJson() })
            return false
        }
        favorites.add(item.toFavorite())
        writeArray("favorites", favorites.map { it.toJson() })
        return true
    }

    fun removeFavorite(key: String) {
        favorites.removeAll { it.key == key }
        writeArray("favorites", favorites.map { it.toJson() })
    }

    fun resumeFor(key: String): Resume? = resume.firstOrNull { it.key == key }

    fun saveResume(key: String, title: String, url: String, kind: MediaKind,
                   position: Long, duration: Long) {
        if (position < 15_000 || duration <= 0 || kind == MediaKind.LIVE) {
            resume.removeAll { it.key == key }
        } else {
            resume.removeAll { it.key == key }
            resume.add(Resume(key, title, url, kind, position, duration,
                System.currentTimeMillis()))
        }
        val capped = resume.sortedByDescending { it.updatedAt }.take(80)
        resume.clear()
        resume.addAll(capped)
        writeArray("resume", resume.map { it.toJson() })
    }

    fun removeResume(key: String) {
        resume.removeAll { it.key == key }
        writeArray("resume", resume.map { it.toJson() })
    }
}

object App {
    lateinit var store: Store
        private set

    fun init(context: Context) {
        if (!::store.isInitialized) {
            store = Store(context.applicationContext)
        }
    }
}

/**
 * Playback coordination between the IPTV and YouTube screens. Exactly one of
 * them may play at a time; a tab switch only pauses IPTV.
 */
object PlaybackBus {
    var pauseIptv: (() -> Unit)? = null
    var pauseYoutubeWeb: (() -> Unit)? = null
    var pauseYoutubeNative: (() -> Unit)? = null

    fun youtubeStarted() {
        pauseIptv?.invoke()
    }

    fun iptvStarted() {
        pauseYoutubeWeb?.invoke()
        pauseYoutubeNative?.invoke()
    }
}
