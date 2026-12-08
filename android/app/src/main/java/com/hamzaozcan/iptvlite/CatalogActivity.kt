package com.hamzaozcan.iptvlite

import android.annotation.SuppressLint
import android.content.Intent
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.text.Editable
import android.text.TextWatcher
import android.view.Gravity
import android.view.KeyEvent
import android.view.View
import android.view.ViewGroup
import android.view.inputmethod.EditorInfo
import android.widget.Button
import android.widget.EditText
import android.widget.FrameLayout
import android.widget.HorizontalScrollView
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.ProgressBar
import android.widget.RelativeLayout
import android.widget.TextView
import android.widget.Toast
import androidx.appcompat.app.AppCompatActivity
import androidx.appcompat.widget.SearchView
import androidx.fragment.app.Fragment
import androidx.recyclerview.widget.GridLayoutManager
import androidx.recyclerview.widget.LinearLayoutManager
import androidx.recyclerview.widget.RecyclerView
import androidx.appcompat.widget.Toolbar
import com.google.android.material.chip.Chip
import com.google.android.material.chip.ChipGroup
import java.util.concurrent.Executors

class CatalogActivity : AppCompatActivity() {

    private lateinit var account: Account
    private var xtream: XtreamClient? = null
    private var playlist: ParsedPlaylist? = null

    private val itemsByKind = HashMap<MediaKind, List<StreamItem>>()
    private val categoriesByKind = HashMap<MediaKind, List<Category>>()
    private var currentKind = MediaKind.LIVE
    private var selectedCategoryId: String? = null

    private val executor = Executors.newSingleThreadExecutor()

    // --- UI ---
    private lateinit var titleView: TextView
    private lateinit var statusView: TextView
    private lateinit var chipGroup: ChipGroup
    private lateinit var searchEditText: EditText
    private lateinit var searchButton: Button
    private lateinit var clearSearchButton: ImageView
    private lateinit var listView: RecyclerView
    private lateinit var adapter: StreamAdapter

    // --- Favorites state ---
    private var favoriteLists: Map<String, List<StreamItem>> = mapOf() // listName -> items
    private var currentFavoriteList: String = "Tümü"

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
        buildUi()
        loadType(currentKind, force = false)
        // Restore favorite list selection
        val savedList = savedInstanceState?.getString("favList") ?: "Tümü"
        if (savedList != currentFavoriteList) {
            currentFavoriteList = savedList
            applyFavoriteList()
        }
    }

    override fun onSaveInstanceState(outState: Bundle) {
        super.onSaveInstanceState(outState)
        outState.putInt("mainTab", 0) // not used but kept
        outState.putString("favList", currentFavoriteList)
    }

    private fun buildUi() {

        // Toolbar with category chips and search
        val toolbar = findViewById<Toolbar>(R.id.toolbar)
        setSupportActionBar(toolbar)

        // Category chip group
        chipGroup = findViewById<ChipGroup>(R.id.chipGroup)
        chipGroup.setOnCheckedChangeListener { _, id ->
            val chip = chipGroup.findViewById<Chip>(id)
            if (chip != null) {
                selectCategoryByChip(chip)
            }
        }

        // Search view
        searchEditText = findViewById(R.id.searchEditText)
        searchButton = findViewById(R.id.searchButton)
        clearSearchButton = findViewById(R.id.clearSearchButton)

        searchButton.setOnClickListener { performSearch() }
        clearSearchButton.setOnClickListener { clearSearch() }
        searchEditText.setOnEditorListener { _, actionId ->
            if (actionId == EditorInfo.IME_ACTION_SEARCH) {
                performSearch()
                true
            } else false
        }

        // Recycler view
        listView = findViewById(R.id.listView)
        adapter = StreamAdapter(::onItemClick, ::onItemLongClick)
        listView.adapter = adapter
        val columns = if (resources.configuration.screenWidthDp >= 600) 4 else 2
        listView.layoutManager = GridLayoutManager(this, columns)

        statusView = findViewById(R.id.statusView)

        // Load categories initially
        loadCategories()
    }

    private fun loadCategories() {
        showStatus("Yükleniyor…")
        executor.execute {
            try {
                val categories: List<Category>
                if (xtream != null) {
                    try {
                        categories = xtream!!.categories(currentKind)
                    } catch (e: Exception) {
                        if (account.isXtream) throw e
                        val parsed = loadPlaylist()
                        categories = parsed.categories(currentKind)
                    }
                } else {
                    val parsed = loadPlaylist()
                    categories = parsed.categories(currentKind)
                }
                runOnUiThread {
                    if (isFinishing) return@runOnUiThread
                    categoriesByKind[currentKind] = categories
                    setupCategoryChips(categories)
                    setupSearch()
                    showCurrent()
                }
            } catch (error: Exception) {
                runOnUiThread {
                    if (isFinishing) return@runOnUiThread
                    statusView.visibility = View.VISIBLE
                    statusView.text = "Yüklenemedi: ${error.message ?: ""}"
                    Ui.toast(this@CatalogActivity, "Liste yüklenemedi. Eski liste korunuyor.")
                }
            }
        }
    }

    private fun setupCategoryChips(categories: List<Category>) {
        chipGroup.removeAllViews()
        // Add "Tümü" chip
        addChip("Tümü", "")

        // Add category chips
        categories.forEach { category ->
            addChip(category.name, category.id)
        }

        // Select current chip
        selectChipById(selectedCategoryId ?: "")
    }

    private fun addChip(name: String, categoryId: String?) {
        val chip = Chip(this).apply {
            text = name
            setPadding(Ui.dp(this, 8f), Ui.dp(this, 6f),
                Ui.dp(this, 8f), Ui.dp(this, 6f))
            textColor = Ui.text
            textSize = 12f
            tag = categoryId
            // Use the selector drawable
            if (categoryId == selectedCategoryId) {
                chip.isSelected = true
            } else {
                chip.isSelected = false
            }
            chip.setBackgroundResource(R.drawable.chip_background)
            chip.setOnClickListener { selectCategoryByChip(chip) }
        }
        chipGroup.addView(chip)
    }

    private fun selectCategoryByChip(chip: Chip) {
        val categoryId = chip.tag?.toString()
        selectedCategoryId = categoryId
        // Update chip selection - deselect all, select this one
        for (i in 0 until chipGroup.getChipCount()) {
            val c = chipGroup.getChipAtIndex(i)
            c.isSelected = (c.text.toString() == "Tümü" || c.tag?.toString() == categoryId)
        }
        showCurrent()
    }

    private fun selectChipById(categoryId: String?) {
        for (i in 0 until chipGroup.getChipCount()) {
            val chip = chipGroup.getChipAtIndex(i)
            val isSelected = chip.text.toString() == "Tümü" || chip.tag?.toString() == categoryId
            chip.isSelected = isSelected
            if (isSelected) {
                selectedCategoryId = categoryId
                break
            }
        }
        showCurrent()
    }

    private fun setupSearch() {
        // Setup search text change listener
        searchEditText.addTextChangedListener(object : TextWatcher {
            override fun afterTextChanged(s: CharSequence?) {
                // Filter items based on search
            }

            override fun beforeTextChanged(s: CharSequence?, start: Int, count: Int, after: Int) {}

            override fun onTextChanged(s: CharSequence?, start: Int, before: Int, count: Int) {
                filterItemsBySearch(s.toString())
            }
        })

        // Initial clear
        clearSearch()
    }

    private fun filterItemsBySearch(query: String) {
        val all = itemsByKind[currentKind].orEmpty()
        val categoryFiltered = if (selectedCategoryId == null) {
            all
        } else {
            all.filter { it.categoryId == selectedCategoryId }
        }
        val filtered = if (query.isNotEmpty()) {
            categoryFiltered.filter { item ->
                item.name.toLowerCase().contains(query.lowerCase()) ||
                    item.categoryName.toLowerCase().contains(query.lowerCase())
            }
        } else categoryFiltered
        adapter.submit(filtered)
        statusView.visibility = View.VISIBLE
        statusView.text = "${filtered.size} öğe"
    }

    private fun clearSearch() {
        searchEditText.setText("")
        searchEditText.isFocusable = false
        searchEditText.isFocusableInTouchMode = false
        filterItemsBySearch("")
        clearSearchButton.visibility = View.GONE
    }

    private fun performSearch() {
        val query = searchEditText.text.toString().trim()
        if (query.isNotEmpty()) {
            searchEditText.isFocusable = true
            searchEditText.isFocusableInTouchMode = true
            searchEditText.requestFocus()
            val imm = getSystemService(INPUT_METHOD_SERVICE) as android.view.inputmethod.InputMethodManager
            imm.showSoftInput(searchEditText, 0)
            clearSearchButton.visibility = View.VISIBLE
        }
        filterItemsBySearch(query)
    }

    private fun showStatus(message: String) {
        statusView.visibility = View.VISIBLE
        statusView.text = message
    }

    private fun hideStatus() {
        statusView.visibility = View.GONE
    }

    private fun loadType(kind: MediaKind, force: Boolean) {
        if (!force && itemsByKind.containsKey(kind)) {
            showCurrent()
            return
        }
        hideStatus()
        executor.execute {
            try {
                val categories: List<Category>
                val items: List<StreamItem>
                if (xtream != null) {
                    try {
                        categories = xtream!!.categories(kind)
                        items = xtream!!.streams(kind, account.id, categories)
                    } catch (apiError: Exception) {
                        if (account.isXtream) throw apiError
                        val parsed = loadPlaylist()
                        categories = parsed.categories(kind)
                        items = parsed.items(kind)
                    }
                } else {
                    val parsed = loadPlaylist()
                    categories = parsed.categories(kind)
                    items = parsed.items(kind)
                }
                runOnUiThread {
                    if (isFinishing) return@runOnUiThread
                    categoriesByKind[kind] = categories
                    itemsByKind[kind] = items
                    // Update category chips for this kind
                    setupCategoryChips(categories)
                    // Apply current favorite list filter
                    applyFavoriteList()
                    showCurrent()
                }
            } catch (error: Exception) {
                runOnUiThread {
                    if (isFinishing) return@runOnUiThread
                    showStatus("Yüklenemedi: ${error.message ?: ""}")
                    Ui.toast(this@CatalogActivity, "Liste yüklenemedi. Eski liste korunuyor.")
                }
            }
        }
    }

    private fun loadPlaylist(): ParsedPlaylist {
        playlist?.let { return it }
        val text = Http.get(account.playlistUrl)
        val parsed = M3UParser.parse(text, account)
        playlist = parsed
        return parsed
    }

    private fun showKind() {
        // Already handled by chips
    }

    private fun showCurrent() {
        val all = itemsByKind[currentKind].orEmpty()
        val categoryFiltered = if (selectedCategoryId == null) {
            all
        } else {
            all.filter { it.categoryId == selectedCategoryId }
        }

        // Apply favorite list filter
        val finalFiltered = when (currentFavoriteList) {
            "Tümü" -> categoryFiltered
            else -> favoriteLists[currentFavoriteList]?.filter { it.categoryId == selectedCategoryId }
                ?.takeIf { it.isNotEmpty() } ?? categoryFiltered
        }

        adapter.submit(finalFiltered)
        statusView.visibility = View.VISIBLE
        statusView.text = "${finalFiltered.size} öğe"
    }

    private fun applyFavoriteList() {
        val items = when (currentFavoriteList) {
            "Tümü" -> itemsByKind[currentKind].orEmpty()
            else -> favoriteLists[currentFavoriteList]?.toList() ?: emptyList()
        }
        adapter.submit(items)
        statusView.visibility = View.VISIBLE
        statusView.text = "${items.size} öğe"
    }

    private fun onItemClick(item: StreamItem) {
        if (item.kind == MediaKind.SERIES) {
            loadEpisodes(item)
            return
        }
        val resume = App.store.resumeFor(item.key)
        playMedia(this, item.name, item.url, item.altUrl, item.kind, item.key,
            resume?.position ?: 0L)
    }

    private fun onItemLongClick(item: StreamItem) {
        if (item.url.isEmpty()) {
            Ui.toast(this, "Dizinin içine girip bir bölümümü favorileyin.")
            return
        }
        val added = App.store.toggleFavorite(item)
        // Update favorite lists
        updateFavoriteLists(item, added)
        Ui.toast(this, if (added) "Favorilere eklendi." else "Favorilerden çıkarıldı.")
        // Refresh current view
        applyFavoriteList()
    }

    private fun updateFavoriteLists(item: StreamItem, added: Boolean) {
        val key = item.key
        when (currentFavoriteList) {
            "Tümü" -> {
                // "Tümü" list just uses global favorites - no separate list needed
            }
            else -> {
                // Update custom list
                if (added) {
                    favoriteLists.getOrPut(currentFavoriteList) { mutableListOf() }.add(item)
                } else {
                    favoriteLists[currentFavoriteList]?.remove(item)
                }
            }
        }
    }

    private fun loadEpisodes(item: StreamItem) {
        val client = xtream
        val seriesId = item.seriesId ?: item.id
        if (client == null) {
            Ui.toast(this, "Bu liste için bölüm bilgisi yok.")
            return
        }
        statusView.visibility = View.VISIBLE
        statusView.text = "Bölümler yükleniyor…"
        executor.execute {
            try {
                val episodes = client.episodes(seriesId, account.id)
                runOnUiThread {
                    if (isFinishing) return@runOnUiThread
                    statusView.visibility = View.GONE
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
                            val key = "${account.id}:series:${seriesId}:${episode.id}"
                            val resume = App.store.resumeFor(key)
                            playMedia(this@CatalogActivity, episode.title, episode.url,
                                null, MediaKind.SERIES, key, resume?.position ?: 0L)
                        }
                        .setNegativeButton("Kapat", null)
                        .show()
                }
            } catch (error: Exception) {
                runOnUiThread {
                    if (isFinishing) return@runOnUiThread
                    statusView.visibility = View.GONE
                    Ui.toast(this@CatalogActivity,
                        "Bölümler yüklenemedi: ${error.message ?: ""}")
                }
            }
        }
    }

    // ------------------------------------------------------------- Favorite lists dialog

    private fun showFavoriteListsDialog() {
        val dialog = AlertDialog.Builder(this)
            .setTitle("Favori Listeleri")
            .setSingleChoiceItems(arrayOf("Tümü", "Drama", "Film", "Sport", "Çocuk"), 
                when (currentFavoriteList) {
                    "Drama" -> 1
                    "Film" -> 2
                    "Sport" -> 3
                    "Çocuk" -> 4
                    else -> 0
                }) { _, which ->
                val listNames = arrayOf("Tümü", "Drama", "Film", "Sport", "Çocuk")
                currentFavoriteList = listNames[which]
                applyFavoriteList()
                // Save selection
                val prefs = getSharedPreferences("catalog_prefs", MODE_PRIVATE)
                prefs.edit().putString("current_fav_list", currentFavoriteList).apply()
                dialog.dismiss()
            }
            .setNegativeButton("Vazgeç", null)
            .show()
    }

    override fun onDestroy() {
        super.onDestroy()
        executor.shutdownNow()
    }
}
