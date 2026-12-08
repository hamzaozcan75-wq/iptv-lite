package com.hamzaozcan.iptvlite

import android.content.Context
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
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

data class FavoriteList(
    val id: String = UUID.randomUUID().toString(),
    var name: String,
    var sortIndex: Int = 0
) {
    fun toJson(): JSONObject = JSONObject()
        .put("id", id)
        .put("name", name)
        .put("sortIndex", sortIndex)

    companion object {
        fun fromJson(o: JSONObject): FavoriteList = FavoriteList(
            id = o.optString("id").ifEmpty { UUID.randomUUID().toString() },
            name = o.optString("name", "Favoriler"),
            sortIndex = o.optInt("sortIndex", 0)
        )
    }
}

data class Favorite(
    val key: String,
    val accountId: String,
    val mediaId: String,
    val kind: MediaKind,
    val title: String,
    val url: String,
    val altUrl: String?,
    val seriesId: String?,
    var listId: String? = null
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
        .put("listId", listId ?: "")

    companion object {
        fun fromJson(o: JSONObject): Favorite = Favorite(
            key = o.optString("key"),
            accountId = o.optString("accountId"),
            mediaId = o.optString("mediaId"),
            kind = MediaKind.from(o.optString("kind")),
            title = o.optString("title"),
            url = o.optString("url"),
            altUrl = o.optString("altUrl").ifEmpty { null },
            seriesId = o.optString("seriesId").ifEmpty { null },
            listId = o.optString("listId").ifEmpty { null }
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
    private val cacheDir = File(context.cacheDir, "iptvlite").apply { mkdirs() }

    val accounts = mutableListOf<Account>()
    val favorites = mutableListOf<Favorite>()
    val favoriteLists = mutableListOf<FavoriteList>()
    val resume = mutableListOf<Resume>()

    init {
        loadAccounts()
        loadFavoriteLists()
        loadFavorites()
        loadResume()
    }

    private fun loadAccounts() {
        accounts.clear()
        readArray("accounts").forEach { accounts.add(Account.fromJson(it)) }
    }

    private fun loadFavoriteLists() {
        favoriteLists.clear()
        readArray("favoriteLists").forEach { favoriteLists.add(FavoriteList.fromJson(it)) }
        if (favoriteLists.isEmpty()) {
            favoriteLists.add(FavoriteList(name = "Favoriler", sortIndex = 0))
            writeArray("favoriteLists", favoriteLists.map { it.toJson() })
        }
        favoriteLists.sortBy { it.sortIndex }
    }

    private fun loadFavorites() {
        favorites.clear()
        readArray("favorites").forEach { favorites.add(Favorite.fromJson(it)) }
        val defaultId = favoriteLists.first().id
        var migrated = false
        for (fav in favorites) {
            if (fav.listId.isNullOrEmpty() || favoriteLists.none { it.id == fav.listId }) {
                fav.listId = defaultId
                migrated = true
            }
        }
        if (migrated) {
            writeArray("favorites", favorites.map { it.toJson() })
        }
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
        if (index >= 0) {
            val prev = accounts[index]
            if (prev.mode != account.mode ||
                prev.playlistUrl != account.playlistUrl ||
                prev.server != account.server ||
                prev.username != account.username ||
                prev.password != account.password
            ) {
                removeCatalogCaches(account.id)
            }
            accounts[index] = account
        } else {
            accounts.add(account)
        }
        writeArray("accounts", accounts.map { it.toJson() })
    }

    fun deleteAccount(accountId: String) {
        accounts.removeAll { it.id == accountId }
        favorites.removeAll { it.accountId == accountId }
        resume.removeAll { it.key.startsWith("$accountId:") }
        removeCatalogCaches(accountId)
        writeArray("accounts", accounts.map { it.toJson() })
        writeArray("favorites", favorites.map { it.toJson() })
        writeArray("resume", resume.map { it.toJson() })
    }

    fun findAccount(id: String?): Account? = accounts.firstOrNull { it.id == id }

    val activeFavoriteListId: String
        get() {
            val stored = prefs.getString("activeFavoriteListId", null)
            if (!stored.isNullOrEmpty() && favoriteLists.any { it.id == stored }) return stored
            return favoriteLists.first().id
        }

    fun setActiveFavoriteList(listId: String?) {
        val target = if (!listId.isNullOrEmpty() && favoriteLists.any { it.id == listId }) {
            listId
        } else {
            favoriteLists.first().id
        }
        prefs.edit().putString("activeFavoriteListId", target).apply()
    }

    fun favoriteList(id: String?): FavoriteList? =
        if (id.isNullOrEmpty()) null else favoriteLists.firstOrNull { it.id == id }

    fun favoriteCount(listId: String?): Int =
        if (listId.isNullOrEmpty()) favorites.size else favorites.count { it.listId == listId }

    fun createFavoriteList(rawName: String): FavoriteList? {
        val name = rawName.trim()
        if (name.isEmpty()) return null
        if (favoriteLists.any { it.name.equals(name, ignoreCase = true) }) return null
        val list = FavoriteList(name = name, sortIndex = favoriteLists.size)
        favoriteLists.add(list)
        writeArray("favoriteLists", favoriteLists.map { it.toJson() })
        return list
    }

    fun renameFavoriteList(id: String, rawName: String): Boolean {
        val name = rawName.trim()
        if (name.isEmpty()) return false
        val target = favoriteLists.firstOrNull { it.id == id } ?: return false
        if (favoriteLists.any { it.id != id && it.name.equals(name, ignoreCase = true) }) return false
        target.name = name
        writeArray("favoriteLists", favoriteLists.map { it.toJson() })
        return true
    }

    fun deleteFavoriteList(id: String): Boolean {
        if (favoriteLists.size <= 1) return false
        if (!favoriteLists.removeAll { it.id == id }) return false
        favorites.removeAll { it.listId == id }
        favoriteLists.forEachIndexed { index, list -> list.sortIndex = index }
        if (prefs.getString("activeFavoriteListId", null) == id) {
            prefs.edit().remove("activeFavoriteListId").apply()
        }
        writeArray("favoriteLists", favoriteLists.map { it.toJson() })
        writeArray("favorites", favorites.map { it.toJson() })
        return true
    }

    fun isFavorite(key: String): Boolean = favorites.any { it.key == key }

    fun favoritesInList(listId: String?): List<Favorite> =
        if (listId.isNullOrEmpty()) favorites.toList()
        else favorites.filter { it.listId == listId }

    fun toggleFavorite(item: StreamItem, listId: String? = null): Boolean {
        val targetListId = if (!listId.isNullOrEmpty() && favoriteLists.any { it.id == listId }) {
            listId
        } else {
            activeFavoriteListId
        }
        val existing = favorites.indexOfFirst { it.key == item.key }
        if (existing >= 0) {
            if (favorites[existing].listId == targetListId) {
                favorites.removeAt(existing)
                writeArray("favorites", favorites.map { it.toJson() })
                return false
            }
            favorites[existing].listId = targetListId
            writeArray("favorites", favorites.map { it.toJson() })
            return true
        }
        favorites.add(0, item.toFavorite().apply { this.listId = targetListId })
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

    // --------------------------------------------------------- catalog cache

    fun m3uCacheFile(accountId: String): File = File(cacheDir, "m3u-$accountId.m3u")

    private fun catalogCacheFile(accountId: String, kind: MediaKind): File =
        File(cacheDir, "catalog-v1-$accountId-${kind.code}.json")

    fun catalogCacheDate(accountId: String, kind: MediaKind): Long? {
        val file = catalogCacheFile(accountId, kind)
        return if (file.exists() && file.length() > 0L) file.lastModified() else null
    }

    fun saveCatalog(accountId: String, kind: MediaKind,
                    categories: List<Category>, items: List<StreamItem>) {
        try {
            val cats = JSONArray()
            categories.forEach { c ->
                cats.put(JSONObject().put("id", c.id).put("name", c.name))
            }
            val arr = JSONArray()
            items.forEach { s ->
                arr.put(JSONObject()
                    .put("id", s.id)
                    .put("name", s.name)
                    .put("url", s.url)
                    .put("categoryId", s.categoryId)
                    .put("categoryName", s.categoryName)
                    .put("icon", s.icon ?: "")
                    .put("seriesId", s.seriesId ?: "")
                    .put("container", s.container ?: "")
                    .put("altUrl", s.altUrl ?: ""))
            }
            val root = JSONObject()
                .put("categories", cats)
                .put("items", arr)
            val tmp = File(cacheDir, "catalog-tmp-$accountId-${kind.code}.json")
            tmp.writeText(root.toString(), Charsets.UTF_8)
            val target = catalogCacheFile(accountId, kind)
            if (target.exists()) target.delete()
            tmp.renameTo(target)
        } catch (_: Exception) {
        }
    }

    fun loadCatalog(accountId: String, kind: MediaKind): Pair<List<Category>, List<StreamItem>>? {
        val file = catalogCacheFile(accountId, kind)
        if (!file.exists() || file.length() <= 0L) return null
        return try {
            val root = JSONObject(file.readText(Charsets.UTF_8))
            val catsArr = root.optJSONArray("categories") ?: JSONArray()
            val categories = ArrayList<Category>(catsArr.length())
            for (i in 0 until catsArr.length()) {
                val o = catsArr.optJSONObject(i) ?: continue
                categories.add(Category(o.optString("id"), o.optString("name")))
            }
            val itemsArr = root.optJSONArray("items") ?: JSONArray()
            val items = ArrayList<StreamItem>(itemsArr.length())
            for (i in 0 until itemsArr.length()) {
                val o = itemsArr.optJSONObject(i) ?: continue
                items.add(StreamItem(
                    id = o.optString("id"),
                    name = o.optString("name"),
                    url = o.optString("url"),
                    kind = kind,
                    categoryId = o.optString("categoryId"),
                    categoryName = o.optString("categoryName"),
                    icon = o.optString("icon").ifEmpty { null },
                    seriesId = o.optString("seriesId").ifEmpty { null },
                    container = o.optString("container").ifEmpty { null },
                    altUrl = o.optString("altUrl").ifEmpty { null },
                    accountId = accountId
                ))
            }
            categories to items
        } catch (_: Exception) {
            null
        }
    }

    fun removeCatalogCaches(accountId: String) {
        cacheDir.listFiles()?.forEach { file ->
            if (file.name.startsWith("catalog-v1-$accountId-") || file.name == "m3u-$accountId.m3u") {
                file.delete()
            }
        }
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
