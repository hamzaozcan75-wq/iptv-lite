package com.hamzaozcan.iptvlite

import androidx.appcompat.app.AlertDialog
import android.content.Intent
import android.os.Bundle
import android.view.Gravity
import android.view.View
import android.view.ViewGroup
import android.widget.LinearLayout
import android.widget.Spinner
import android.widget.TextView
import androidx.appcompat.app.AppCompatActivity
import androidx.recyclerview.widget.GridLayoutManager
import androidx.recyclerview.widget.RecyclerView
import java.util.concurrent.Executors

class CatalogActivity : AppCompatActivity() {
    private lateinit var account: Account
    private var xtream: XtreamClient? = null
    private var playlist: ParsedPlaylist? = null

    private val itemsByKind = HashMap<MediaKind, List<StreamItem>>()
    private val categoriesByKind = HashMap<MediaKind, List<Category>>()
    private var currentKind = MediaKind.LIVE
    private var selectedCategoryId: String? = null
    private var suppressSpinner = false

    private val executor = Executors.newSingleThreadExecutor()
    private val adapter = StreamAdapter(::onItemClick, ::onItemLongClick)

    private lateinit var titleView: TextView
    private lateinit var statusView: TextView
    private lateinit var spinner: Spinner
    private lateinit var listView: RecyclerView
    private lateinit var typeButtons: List<TextView>

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        App.init(this)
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
    }

    private fun buildUi() {
        val root = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setBackgroundColor(Ui.background)
        }

        val header = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(Ui.dp(this@CatalogActivity, 10f), Ui.dp(this@CatalogActivity, 12f),
                Ui.dp(this@CatalogActivity, 12f), Ui.dp(this@CatalogActivity, 6f))
        }
        val back = Ui.text(this, "‹ Geri", 15f, Ui.accent, bold = true).apply {
            setPadding(Ui.dp(this@CatalogActivity, 8f), Ui.dp(this@CatalogActivity, 8f),
                Ui.dp(this@CatalogActivity, 12f), Ui.dp(this@CatalogActivity, 8f))
            setOnClickListener { finish() }
        }
        header.addView(back)
        val titles = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
        }
        titleView = Ui.text(this, account.name, 19f, Ui.text, bold = true)
        titles.addView(titleView)
        titles.addView(Ui.text(this, if (account.isXtream) "Xtream Codes" else "M3U listesi",
            11f, Ui.textSecondary))
        header.addView(titles, LinearLayout.LayoutParams(0,
            ViewGroup.LayoutParams.WRAP_CONTENT, 1f))
        val refresh = Ui.button(this, "Güncelle", small = true)
        refresh.setOnClickListener { loadType(currentKind, force = true) }
        header.addView(refresh)
        root.addView(header)

        val typeRow = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            setPadding(Ui.dp(this@CatalogActivity, 14f), 0,
                Ui.dp(this@CatalogActivity, 14f), Ui.dp(this@CatalogActivity, 6f))
        }
        typeButtons = MediaKind.values().map { kind ->
            Ui.button(this, kind.label, small = true).apply {
                setOnClickListener {
                    if (currentKind != kind) {
                        currentKind = kind
                        selectedCategoryId = null
                        updateTypeButtons()
                        showKind()
                        loadType(kind, force = false)
                        listView.scrollToPosition(0)
                    }
                }
            }
        }
        typeButtons.forEach { button ->
            typeRow.addView(button, LinearLayout.LayoutParams(0,
                ViewGroup.LayoutParams.WRAP_CONTENT, 1f).apply {
                marginEnd = Ui.dp(this@CatalogActivity, 6f)
            })
        }
        root.addView(typeRow)

        val filterRow = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(Ui.dp(this@CatalogActivity, 14f), 0,
                Ui.dp(this@CatalogActivity, 14f), 0)
        }
        spinner = Spinner(this).apply {
            background = Ui.stroked(this@CatalogActivity, Ui.field, Ui.border, 10f)
        }
        filterRow.addView(spinner, LinearLayout.LayoutParams(0, Ui.dp(this, 44f), 1f))
        root.addView(filterRow)

        statusView = Ui.text(this, "Yükleniyor…", 13f, Ui.textSecondary).apply {
            gravity = Gravity.CENTER
            setPadding(0, Ui.dp(this@CatalogActivity, 10f), 0, Ui.dp(this@CatalogActivity, 4f))
        }
        root.addView(statusView)

        val columns = if (resources.configuration.screenWidthDp >= 600) 4 else 2
        listView = RecyclerView(this).apply {
            layoutManager = GridLayoutManager(this@CatalogActivity, columns)
            adapter = this@CatalogActivity.adapter
            setBackgroundColor(Ui.background)
            setPadding(Ui.dp(this@CatalogActivity, 9f), 0,
                Ui.dp(this@CatalogActivity, 9f), Ui.dp(this@CatalogActivity, 12f))
            clipToPadding = false
        }
        root.addView(listView, LinearLayout.LayoutParams(
            ViewGroup.LayoutParams.MATCH_PARENT, 0, 1f))

        spinner.onItemSelectedListener = object : android.widget.AdapterView.OnItemSelectedListener {
            override fun onItemSelected(parent: android.widget.AdapterView<*>?,
                                        view: View?, position: Int, id: Long) {
                if (suppressSpinner) return
                val categories = listOf(Category("", "Tümü")) +
                    categoriesByKind[currentKind].orEmpty()
                selectedCategoryId = categories.getOrNull(position)?.id?.ifEmpty { null }
                showCurrent()
            }
            override fun onNothingSelected(parent: android.widget.AdapterView<*>?) {}
        }

        setContentView(root)
        updateTypeButtons()
    }

    private fun updateTypeButtons() {
        typeButtons.forEachIndexed { index, button ->
            val kind = MediaKind.values()[index]
            val selected = kind == currentKind
            button.background = Ui.rounded(this, if (selected) Ui.accent else Ui.field, 10f)
            button.setTextColor(if (selected) android.graphics.Color.BLACK else Ui.textSecondary)
        }
    }

    private fun loadType(kind: MediaKind, force: Boolean) {
        if (!force && itemsByKind.containsKey(kind)) {
            showKind()
            return
        }
        statusView.visibility = View.VISIBLE
        statusView.text = "Yükleniyor…"
        executor.execute {
            try {
                var categories: List<Category> = emptyList()
                var items: List<StreamItem> = emptyList()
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
                    if (kind == currentKind) showKind()
                }
            } catch (error: Exception) {
                runOnUiThread {
                    if (isFinishing) return@runOnUiThread
                    val message = error.message ?: "Bilinmeyen hata"
                    statusView.visibility = View.VISIBLE
                    statusView.text = "Yüklenemedi: $message"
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
        val categories = listOf(Category("", "Tümü")) + categoriesByKind[currentKind].orEmpty()
        suppressSpinner = true
        spinner.adapter = DarkSpinnerAdapter(this, categories.map { it.name })
        val index = categories.indexOfFirst { it.id == (selectedCategoryId ?: "") }
            .coerceAtLeast(0)
        spinner.setSelection(index)
        suppressSpinner = false
        selectedCategoryId = categories.getOrNull(index)?.id?.ifEmpty { null }
        updateTypeButtons()
        showCurrent()
    }

    private fun showCurrent() {
        val all = itemsByKind[currentKind].orEmpty()
        val filtered = if (selectedCategoryId == null) {
            all
        } else {
            all.filter { it.categoryId == selectedCategoryId }
        }
        adapter.submit(filtered)
        if (itemsByKind.containsKey(currentKind)) {
            statusView.visibility = View.VISIBLE
            statusView.text = "${filtered.size} öğe"
        }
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
            Ui.toast(this, "Dizinin içine girip bir bölümü favorileyin.")
            return
        }
        val added = App.store.toggleFavorite(item)
        Ui.toast(this, if (added) "Favorilere eklendi." else "Favorilerden çıkarıldı.")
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

    override fun onDestroy() {
        super.onDestroy()
        executor.shutdownNow()
    }
}
