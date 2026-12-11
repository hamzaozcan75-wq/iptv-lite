package com.hamzaozcan.iptvlite

import android.content.Context
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.text.Editable
import android.text.TextWatcher
import android.view.Gravity
import android.view.View
import android.view.ViewGroup
import android.view.inputmethod.EditorInfo
import android.view.inputmethod.InputMethodManager
import android.widget.EditText
import android.widget.LinearLayout
import android.widget.TextView
import androidx.appcompat.app.AlertDialog
import androidx.appcompat.app.AppCompatActivity
import androidx.recyclerview.widget.GridLayoutManager
import androidx.recyclerview.widget.RecyclerView
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.concurrent.Executors

class CatalogActivity : AppCompatActivity() {

    private sealed class FilterMode {
        object All : FilterMode()
        object Favorites : FilterMode()
        object ContinueWatching : FilterMode()
        data class CategoryFilter(val id: String) : FilterMode()
    }

    private lateinit var account: Account
    private var xtream: XtreamClient? = null
    private var playlist: ParsedPlaylist? = null

    private val itemsByKind = HashMap<MediaKind, List<StreamItem>>()
    private val categoriesByKind = HashMap<MediaKind, List<Category>>()
    private var currentKind = MediaKind.LIVE
    private var filterMode: FilterMode = FilterMode.All
    private var selectedFavoriteListId: String? = null
    private var isLoading = false

    private val executor = Executors.newSingleThreadExecutor()
    private val handler = Handler(Looper.getMainLooper())
    private var searchRunnable: Runnable? = null
    private val adapter = StreamAdapter(::onItemClick, ::onItemLongClick)

    private lateinit var titleView: TextView
    private lateinit var subtitleView: TextView
    private lateinit var listsButton: TextView
    private lateinit var refreshButton: TextView
    private lateinit var kindRow: LinearLayout
    private lateinit var typeButtons: List<TextView>
    private lateinit var searchEditText: EditText
    private lateinit var clearSearchButton: TextView
    private lateinit var chipGroup: LinearLayout
    private lateinit var statusView: TextView
    private lateinit var listView: RecyclerView

    private val dateFormatter = SimpleDateFormat("dd MMM HH:mm", Locale("tr", "TR"))

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        App.init(this)
        setContentView(R.layout.activity_catalog)

        val accountId = intent.getStringExtra("accountId")
        val found = App.store.findAccount(accountId)
        if (found == null) {
            finish()
            return
        }
        account = found
        xtream = XtreamClient.derive(found)
        selectedFavoriteListId = App.store.activeFavoriteListId

        if (savedInstanceState != null) {
            currentKind = MediaKind.from(savedInstanceState.getString("kind"))
            selectedFavoriteListId = savedInstanceState.getString("favListId")
        }

        bindUi()
        showCachedOrFetch(currentKind)
    }

    override fun onSaveInstanceState(outState: Bundle) {
        super.onSaveInstanceState(outState)
        outState.putString("kind", currentKind.code)
        outState.putString("favListId", selectedFavoriteListId)
    }

    override fun onResume() {
        super.onResume()
        if (itemsByKind.containsKey(currentKind)) {
            showCurrent()
        }
    }

    private fun bindUi() {
        findViewById<View>(R.id.backButton).setOnClickListener { finish() }

        titleView = findViewById(R.id.titleView)
        subtitleView = findViewById(R.id.subtitleView)
        listsButton = findViewById(R.id.listsButton)
        refreshButton = findViewById(R.id.refreshButton)
        kindRow = findViewById(R.id.kindRow)
        searchEditText = findViewById(R.id.searchEditText)
        clearSearchButton = findViewById(R.id.clearSearchButton)
        chipGroup = findViewById(R.id.chipGroup)
        statusView = findViewById(R.id.statusView)
        listView = findViewById(R.id.listView)

        titleView.text = account.name
        subtitleView.text = if (account.isXtream) "Xtream Codes" else "M3U listesi"

        listsButton.background = Ui.rounded(this, Ui.field, 8f)
        listsButton.setOnClickListener { showFavoriteListsDialog() }
        updateListsButton()

        refreshButton.background = Ui.rounded(this, Ui.accent, 8f)
        refreshButton.setOnClickListener {
            if (!isLoading) loadType(currentKind, force = true)
        }

        typeButtons = MediaKind.values().map { kind ->
            Ui.button(this, kind.label, small = true).apply {
                setOnClickListener {
                    if (currentKind != kind) {
                        currentKind = kind
                        filterMode = FilterMode.All
                        updateTypeButtons()
                        listView.scrollToPosition(0)
                        showCachedOrFetch(kind)
                    }
                }
            }
        }
        typeButtons.forEachIndexed { index, button ->
            kindRow.addView(button, LinearLayout.LayoutParams(0,
                ViewGroup.LayoutParams.WRAP_CONTENT, 1f).apply {
                if (index < typeButtons.lastIndex) marginEnd = Ui.dp(this@CatalogActivity, 6f)
            })
        }
        updateTypeButtons()

        searchEditText.background = Ui.stroked(this, Ui.field, Ui.border, 9f)
        clearSearchButton.background = Ui.rounded(this, Ui.field, 9f)
        clearSearchButton.setOnClickListener {
            searchEditText.setText("")
            hideKeyboard()
        }
        searchEditText.addTextChangedListener(object : TextWatcher {
            override fun beforeTextChanged(s: CharSequence?, start: Int, count: Int, after: Int) {}
            override fun onTextChanged(s: CharSequence?, start: Int, before: Int, count: Int) {
                val hasText = !s.isNullOrEmpty()
                clearSearchButton.visibility = if (hasText) View.VISIBLE else View.GONE
                searchRunnable?.let { handler.removeCallbacks(it) }
                val task = Runnable { 
                    buildCategoryChips()
                    showCurrent() 
                }
                searchRunnable = task
                handler.postDelayed(task, 180L)
            }
            override fun afterTextChanged(s: Editable?) {}
        })
        searchEditText.setOnEditorActionListener { _, actionId, _ ->
            if (actionId == EditorInfo.IME_ACTION_SEARCH) {
                searchRunnable?.let { handler.removeCallbacks(it) }
                hideKeyboard()
                showCurrent()
                true
            } else {
                false
            }
        }

        listView.adapter = adapter
        val columns = if (resources.configuration.screenWidthDp >= 600) 4 else 2
        listView.layoutManager = GridLayoutManager(this, columns)
    }

    private fun hideKeyboard() {
        val imm = getSystemService(Context.INPUT_METHOD_SERVICE) as? InputMethodManager
        imm?.hideSoftInputFromWindow(searchEditText.windowToken, 0)
    }

    private fun updateTypeButtons() {
        val kinds = MediaKind.values()
        typeButtons.forEachIndexed { index, button ->
            val selected = kinds[index] == currentKind
            button.background = Ui.rounded(this, if (selected) Ui.accent else Ui.field, 9f)
            button.setTextColor(if (selected) 0xFF000000.toInt() else Ui.text)
        }
    }

    private fun updateListsButton() {
        val list = App.store.favoriteList(selectedFavoriteListId)
        listsButton.text = if (list != null) "★ ${list.name}" else "★ Tümü"
    }

    private fun showCachedOrFetch(kind: MediaKind) {
        if (itemsByKind.containsKey(kind)) {
            buildCategoryChips()
            showCurrent()
            return
        }
        val cached = App.store.loadCatalog(account.id, kind)
        if (cached != null) {
            categoriesByKind[kind] = cached.first
            itemsByKind[kind] = cached.second
            buildCategoryChips()
            showCurrent()
            return
        }
        buildCategoryChips()
        loadType(kind, force = true)
    }

    private fun loadType(kind: MediaKind, force: Boolean) {
        if (!force && itemsByKind.containsKey(kind)) {
            buildCategoryChips()
            showCurrent()
            return
        }
        isLoading = true
        refreshButton.isEnabled = false
        refreshButton.alpha = 0.55f
        statusView.text = "Yükleniyor…"

        executor.execute {
            try {
                var categories: List<Category> = emptyList()
                var items: List<StreamItem> = emptyList()
                if (xtream != null) {
                    try {
                        categories = xtream!!.categories(kind)
                        items = xtream!!.streams(kind, account.id, categories)
                        App.store.saveCatalog(account.id, kind, categories, items)
                    } catch (apiError: Exception) {
                        if (account.isXtream) throw apiError
                        val parsed = loadPlaylistFromNetwork()
                        categories = parsed.categories(kind)
                        items = parsed.items(kind)
                        saveAllPlaylistCaches(parsed)
                    }
                } else {
                    val parsed = loadPlaylistFromNetwork()
                    categories = parsed.categories(kind)
                    items = parsed.items(kind)
                    saveAllPlaylistCaches(parsed)
                }

                runOnUiThread {
                    if (isFinishing || isDestroyed) return@runOnUiThread
                    isLoading = false
                    refreshButton.isEnabled = true
                    refreshButton.alpha = 1f
                    categoriesByKind[kind] = categories
                    itemsByKind[kind] = items
                    if (kind == currentKind) {
                        buildCategoryChips()
                        showCurrent()
                    }
                }
            } catch (error: Exception) {
                runOnUiThread {
                    if (isFinishing || isDestroyed) return@runOnUiThread
                    isLoading = false
                    refreshButton.isEnabled = true
                    refreshButton.alpha = 1f
                    val msg = error.message ?: "Bilinmeyen hata"
                    if (itemsByKind[kind].isNullOrEmpty()) {
                        statusView.text = "Yüklenemedi: $msg"
                    } else {
                        showCurrent()
                    }
                    Ui.toast(this@CatalogActivity, "Liste yüklenemedi. Mevcut liste korunuyor.")
                }
            }
        }
    }

    private fun loadPlaylistFromNetwork(): ParsedPlaylist {
        val cacheFile = App.store.m3uCacheFile(account.id)
        Http.downloadToFile(account.playlistUrl, cacheFile)
        val parsed = M3UParser.parse(cacheFile, account)
        playlist = parsed
        return parsed
    }

    private fun saveAllPlaylistCaches(parsed: ParsedPlaylist) {
        MediaKind.values().forEach { mediaKind ->
            val cats = parsed.categories(mediaKind)
            val items = parsed.items(mediaKind)
            categoriesByKind[mediaKind] = cats
            itemsByKind[mediaKind] = items
            App.store.saveCatalog(account.id, mediaKind, cats, items)
        }
    }

    private fun buildCategoryChips() {
        chipGroup.removeAllViews()
        addChip("Tümü", FilterMode.All, filterMode == FilterMode.All)
        addChip("★ Favoriler", FilterMode.Favorites, filterMode == FilterMode.Favorites)
        addChip("▶ Devam Et", FilterMode.ContinueWatching, filterMode == FilterMode.ContinueWatching)

        val categories = categoriesByKind[currentKind].orEmpty()
        val query = searchEditText.text.toString().trim().lowercase(Locale("tr", "TR"))
        
        // Kategori arama: Eğer arama varsa, kategorileri de filtrele
        val filteredCategories = if (query.isEmpty()) {
            categories
        } else {
            val tr = Locale("tr", "TR")
            categories.filter { category ->
                category.name.lowercase(tr).contains(query)
            }
        }
        
        filteredCategories.forEach { category ->
            val selected = filterMode is FilterMode.CategoryFilter &&
                (filterMode as FilterMode.CategoryFilter).id == category.id
            addChip(category.name, FilterMode.CategoryFilter(category.id), selected)
        }
    }

    private fun addChip(label: String, mode: FilterMode, selected: Boolean) {
        val chip = TextView(this).apply {
            text = label
            textSize = 12f
            gravity = Gravity.CENTER
            setTextColor(if (selected) 0xFF000000.toInt() else Ui.text)
            isSelected = selected
            setBackgroundResource(R.drawable.chip_background)
            setPadding(Ui.dp(this@CatalogActivity, 12f), Ui.dp(this@CatalogActivity, 6f),
                Ui.dp(this@CatalogActivity, 12f), Ui.dp(this@CatalogActivity, 6f))
            setOnClickListener {
                filterMode = mode
                buildCategoryChips()
                showCurrent()
                listView.scrollToPosition(0)
            }
        }
        val params = LinearLayout.LayoutParams(
            ViewGroup.LayoutParams.WRAP_CONTENT,
            ViewGroup.LayoutParams.WRAP_CONTENT
        ).apply {
            marginEnd = Ui.dp(this@CatalogActivity, 6f)
        }
        chipGroup.addView(chip, params)
    }

    private fun showCurrent() {
        val all = itemsByKind[currentKind].orEmpty()
        val byCategory = when (val mode = filterMode) {
            FilterMode.All -> all
            FilterMode.Favorites -> {
                val favKeys = App.store.favoritesInList(selectedFavoriteListId)
                    .mapTo(HashSet()) { it.key }
                all.filter { favKeys.contains(it.key) }
            }
            FilterMode.ContinueWatching -> {
                val resumeKeys = App.store.resume.mapTo(HashSet()) { it.key }
                all.filter { resumeKeys.contains(it.key) }
            }
            is FilterMode.CategoryFilter -> all.filter { it.categoryId == mode.id }
        }

        val query = searchEditText.text.toString().trim().lowercase(Locale("tr", "TR"))
        val filtered = if (query.isEmpty()) {
            byCategory
        } else {
            val tr = Locale("tr", "TR")
            byCategory.filter { item ->
                item.name.lowercase(tr).contains(query) ||
                    item.categoryName.lowercase(tr).contains(query)
            }
        }

        adapter.submit(filtered)
        val cacheTime = App.store.catalogCacheDate(account.id, currentKind)
        val updatedSuffix = if (cacheTime != null) {
            " · Güncelleme: ${dateFormatter.format(Date(cacheTime))}"
        } else ""
        statusView.text = "${filtered.size} öğe$updatedSuffix"
    }

    private fun onItemClick(item: StreamItem) {
        if (item.kind == MediaKind.SERIES) {
            loadEpisodes(item)
            return
        }
        val resume = App.store.resumeFor(item.key)
        if (resume != null && resume.position > 15_000L) {
            AlertDialog.Builder(this)
                .setTitle(item.name)
                .setMessage("Kaldığınız yerden devam etmek ister misiniz?")
                .setPositiveButton("Devam et") { _, _ ->
                    playMedia(this, item.name, item.url, item.altUrl, item.kind, item.key, resume.position)
                }
                .setNegativeButton("Baştan") { _, _ ->
                    playMedia(this, item.name, item.url, item.altUrl, item.kind, item.key, 0L)
                }
                .setNeutralButton("Vazgeç", null)
                .show()
            return
        }
        playMedia(this, item.name, item.url, item.altUrl, item.kind, item.key, 0L)
    }

    private fun onItemLongClick(item: StreamItem) {
        if (item.url.isEmpty()) {
            Ui.toast(this, "Dizinin içine girip bir bölümü favorileyin.")
            return
        }
        val targetList = selectedFavoriteListId ?: App.store.activeFavoriteListId
        val added = App.store.toggleFavorite(item, targetList)
        val listName = App.store.favoriteList(targetList)?.name ?: "Favoriler"
        Ui.toast(this, if (added) "\"$listName\" listesine eklendi." else "Favorilerden çıkarıldı.")
        showCurrent()
    }

    private fun loadEpisodes(item: StreamItem) {
        val client = xtream
        val seriesId = item.seriesId ?: item.id
        if (client == null) {
            Ui.toast(this, "Bu liste için bölüm bilgisi yok.")
            return
        }
        statusView.text = "Bölümler yükleniyor…"
        executor.execute {
            try {
                val episodes = client.episodes(seriesId, account.id)
                runOnUiThread {
                    if (isFinishing || isDestroyed) return@runOnUiThread
                    showCurrent()
                    if (episodes.isEmpty()) {
                        Ui.toast(this@CatalogActivity, "Bu dizide bölüm bulunamadı.")
                        return@runOnUiThread
                    }
                    val labels = episodes.map {
                        "S${it.season.toString().padStart(2, '0')} " +
                            "B${it.episode.toString().padStart(2, '0')} · ${it.title}"
                    }.toTypedArray()
                    AlertDialog.Builder(this@CatalogActivity)
                        .setTitle(item.name)
                        .setItems(labels) { _, which ->
                            val episode = episodes[which]
                            val key = "${account.id}:series:$seriesId:${episode.id}"
                            val resume = App.store.resumeFor(key)
                            playMedia(this@CatalogActivity, episode.title, episode.url,
                                null, MediaKind.SERIES, key, resume?.position ?: 0L)
                        }
                        .setNegativeButton("Kapat", null)
                        .show()
                }
            } catch (error: Exception) {
                runOnUiThread {
                    if (isFinishing || isDestroyed) return@runOnUiThread
                    showCurrent()
                    Ui.toast(this@CatalogActivity,
                        "Bölümler yüklenemedi: ${error.message ?: ""}")
                }
            }
        }
    }

    // --------------------------------------------------------- Favorite lists

    private fun showFavoriteListsDialog() {
        val lists = App.store.favoriteLists.toList()
        val labels = mutableListOf<String>()
        val actions = mutableListOf<() -> Unit>()

        labels.add((if (selectedFavoriteListId == null) "✓ " else "") +
            "Tüm listeler (${App.store.favorites.size})")
        actions.add {
            selectedFavoriteListId = null
            updateListsButton()
            showCurrent()
        }

        for (list in lists) {
            val count = App.store.favoriteCount(list.id)
            val prefix = if (selectedFavoriteListId == list.id) "✓ " else ""
            labels.add("$prefix${list.name} ($count)")
            actions.add {
                selectedFavoriteListId = list.id
                App.store.setActiveFavoriteList(list.id)
                updateListsButton()
                showCurrent()
            }
        }

        labels.add("+ Yeni liste oluştur…")
        actions.add { promptCreateList() }

        if (lists.size > 1 || selectedFavoriteListId != null) {
            labels.add("Listeleri yönet")
            actions.add { showManageListsDialog() }
        }

        AlertDialog.Builder(this)
            .setTitle("Favori Listeleri")
            .setItems(labels.toTypedArray()) { _, which ->
                actions.getOrNull(which)?.invoke()
            }
            .setNegativeButton("Kapat", null)
            .show()
    }

    private fun promptCreateList() {
        val input = EditText(this).apply {
            hint = "Örn. Filmler, Diziler, Çocuk"
            setSingleLine(true)
        }
        AlertDialog.Builder(this)
            .setTitle("Yeni Favori Listesi")
            .setView(input)
            .setPositiveButton("Oluştur") { _, _ ->
                val created = App.store.createFavoriteList(input.text.toString())
                if (created != null) {
                    selectedFavoriteListId = created.id
                    App.store.setActiveFavoriteList(created.id)
                    updateListsButton()
                    showCurrent()
                } else {
                    Ui.toast(this, "Geçersiz veya zaten var olan liste adı.")
                }
            }
            .setNegativeButton("Vazgeç", null)
            .show()
    }

    private fun showManageListsDialog() {
        val lists = App.store.favoriteLists.toList()
        val labels = lists.map { "${it.name} (${App.store.favoriteCount(it.id)})" }.toTypedArray()
        AlertDialog.Builder(this)
            .setTitle("Liste Seç")
            .setItems(labels) { _, which ->
                val target = lists.getOrNull(which) ?: return@setItems
                val options = if (lists.size > 1) arrayOf("Yeniden adlandır", "Sil")
                else arrayOf("Yeniden adlandır")
                AlertDialog.Builder(this)
                    .setTitle(target.name)
                    .setItems(options) { _, actionIndex ->
                        if (actionIndex == 0) promptRenameList(target)
                        else confirmDeleteList(target)
                    }
                    .setNegativeButton("Vazgeç", null)
                    .show()
            }
            .setNegativeButton("Kapat", null)
            .show()
    }

    private fun promptRenameList(list: FavoriteList) {
        val input = EditText(this).apply {
            setText(list.name)
            setSingleLine(true)
        }
        AlertDialog.Builder(this)
            .setTitle("Listeyi Yeniden Adlandır")
            .setView(input)
            .setPositiveButton("Kaydet") { _, _ ->
                if (App.store.renameFavoriteList(list.id, input.text.toString())) {
                    updateListsButton()
                } else {
                    Ui.toast(this, "Liste adı güncellenemedi.")
                }
            }
            .setNegativeButton("Vazgeç", null)
            .show()
    }

    private fun confirmDeleteList(list: FavoriteList) {
        AlertDialog.Builder(this)
            .setTitle("Listeyi Sil")
            .setMessage("\"${list.name}\" ve içindeki favoriler silinsin mi?")
            .setPositiveButton("Sil") { _, _ ->
                if (App.store.deleteFavoriteList(list.id)) {
                    if (selectedFavoriteListId == list.id) {
                        selectedFavoriteListId = App.store.activeFavoriteListId
                    }
                    updateListsButton()
                    showCurrent()
                }
            }
            .setNegativeButton("Vazgeç", null)
            .show()
    }

    override fun onDestroy() {
        super.onDestroy()
        handler.removeCallbacksAndMessages(null)
        executor.shutdownNow()
    }
}
