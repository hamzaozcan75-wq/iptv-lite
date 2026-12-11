package com.hamzaozcan.iptvlite

import androidx.appcompat.app.AlertDialog
import android.content.Context
import android.content.Intent
import android.os.Bundle
import android.text.InputType
import android.view.View
import android.view.ViewGroup
import android.view.inputmethod.InputMethodManager
import android.widget.AdapterView
import android.widget.EditText
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.Spinner
import android.widget.TextView
import androidx.appcompat.app.AppCompatActivity
import androidx.fragment.app.Fragment
import androidx.recyclerview.widget.LinearLayoutManager
import androidx.recyclerview.widget.RecyclerView

fun playMedia(context: Context, title: String, url: String, altUrl: String?,
              kind: MediaKind, key: String, startMs: Long = 0L) {
    context.startActivity(Intent(context, PlayerActivity::class.java)
        .putExtra("title", title)
        .putExtra("url", url)
        .putExtra("altUrl", altUrl ?: "")
        .putExtra("kind", kind.code)
        .putExtra("mediaKey", key)
        .putExtra("startMs", startMs))
}

class MainActivity : AppCompatActivity() {
    private var contentId: Int = 0
    private lateinit var tabs: List<TextView>
    private val accountsFragment = AccountsFragment()
    private val libraryFragment = LibraryFragment()
    private var currentTab = -1

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        App.init(this)
        buildUi()
        showTab(savedInstanceState?.getInt("mainTab", 0) ?: 0)
        onBackPressedDispatcher.addCallback(this, object : androidx.activity.OnBackPressedCallback(true) {
            override fun handleOnBackPressed() {
                if (currentTab != 0) {
                    showTab(0)
                    return
                }
                isEnabled = false
                onBackPressedDispatcher.onBackPressed()
            }
        })
    }

    override fun onSaveInstanceState(outState: Bundle) {
        super.onSaveInstanceState(outState)
        outState.putInt("mainTab", currentTab)
    }

    private fun buildUi() {
        val root = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setBackgroundColor(Ui.background)
        }
        val content = android.widget.FrameLayout(this).apply {
            id = View.generateViewId()
        }
        contentId = content.id
        root.addView(content, LinearLayout.LayoutParams(
            ViewGroup.LayoutParams.MATCH_PARENT, 0, 1f))

        val tabBar = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            setBackgroundColor(Ui.panel)
            setPadding(0, Ui.dp(this@MainActivity, 4f), 0, Ui.dp(this@MainActivity, 4f))
        }
        tabs = listOf(
            makeTab("Hesaplar", 0),
            makeTab("Kitaplık", 1)
        )
        tabs.forEach { tabBar.addView(it, LinearLayout.LayoutParams(0, Ui.dp(this, 50f), 1f)) }
        root.addView(tabBar, LinearLayout.LayoutParams(
            ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT))
        setContentView(root)
    }

    private fun makeTab(label: String, index: Int): TextView =
        Ui.text(this, label, 13f, Ui.textFaint, bold = true).apply {
            gravity = android.view.Gravity.CENTER
            setOnClickListener { showTab(index) }
        }

    fun showTab(index: Int) {
        if (currentTab == index) return
        val target = fragmentFor(index)
        val transaction = supportFragmentManager.beginTransaction()
        listOfNotNull(
            supportFragmentManager.findFragmentByTag(TAG_ACCOUNTS),
            supportFragmentManager.findFragmentByTag(TAG_LIBRARY)
        ).forEach { fragment ->
            if (fragment !== target && fragment.isAdded) {
                transaction.hide(fragment)
            }
        }
        if (target.isAdded) {
            transaction.show(target)
        } else {
            transaction.add(contentId, target, tagFor(index))
        }
        transaction.commitNowAllowingStateLoss()
        currentTab = index
        target.view?.bringToFront()
        tabs.forEachIndexed { tabIndex, tab ->
            tab.setTextColor(if (tabIndex == index) Ui.accent else Ui.textFaint)
        }
    }

    private fun tagFor(index: Int): String = when (index) {
        0 -> TAG_ACCOUNTS
        else -> TAG_LIBRARY
    }

    private fun fragmentFor(index: Int): Fragment = when (index) {
        0 -> supportFragmentManager.findFragmentByTag(TAG_ACCOUNTS) ?: accountsFragment
        else -> supportFragmentManager.findFragmentByTag(TAG_LIBRARY) ?: libraryFragment
    }

    companion object {
        private const val TAG_ACCOUNTS = "tabAccounts"
        private const val TAG_LIBRARY = "tabLibrary"
    }
}

// ------------------------------------------------------------------ accounts

class AccountsFragment : Fragment() {
    private lateinit var recycler: RecyclerView
    private lateinit var emptyView: TextView
    private val adapter = AccountAdapter({ openAccount(it) }, { accountOptions(it) })

    override fun onCreateView(inflater: android.view.LayoutInflater,
                              container: ViewGroup?,
                              savedInstanceState: Bundle?): View {
        val context = requireContext()
        val root = LinearLayout(context).apply {
            orientation = LinearLayout.VERTICAL
            setBackgroundColor(Ui.background)
            setPadding(Ui.dp(context, 18f), Ui.dp(context, 18f),
                Ui.dp(context, 18f), Ui.dp(context, 8f))
        }

        val header = LinearLayout(context).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = android.view.Gravity.CENTER_VERTICAL
        }
        header.addView(Ui.text(context, "Hesaplar", 24f, Ui.text, bold = true),
            LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f))
        val add = Ui.button(context, "+ Hesap Ekle", accentFill = true)
        add.setOnClickListener { editAccount(null) }
        header.addView(add)
        root.addView(header)

        val hint = Ui.text(context, "M3U veya Xtream hesabı ekleyin. Bir hesaba dokunarak kanalları açın.",
            12f, Ui.textSecondary).apply {
            setPadding(0, Ui.dp(context, 8f), 0, Ui.dp(context, 12f))
        }
        root.addView(hint)

        emptyView = Ui.text(context, "Henüz hesap yok.", 15f, Ui.textFaint).apply {
            gravity = android.view.Gravity.CENTER
            setPadding(0, Ui.dp(context, 40f), 0, 0)
            visibility = View.GONE
        }
        root.addView(emptyView)

        recycler = RecyclerView(context).apply {
            layoutManager = LinearLayoutManager(context)
            adapter = this@AccountsFragment.adapter
            setBackgroundColor(Ui.background)
        }
        root.addView(recycler, LinearLayout.LayoutParams(
            ViewGroup.LayoutParams.MATCH_PARENT, 0, 1f))
        return root
    }

    override fun onResume() {
        super.onResume()
        refresh()
    }

    fun refresh() {
        if (!isAdded) return
        adapter.submit(App.store.accounts.toList())
        emptyView.visibility = if (App.store.accounts.isEmpty()) View.VISIBLE else View.GONE
    }

    private fun openAccount(account: Account) {
        startActivity(Intent(requireContext(), CatalogActivity::class.java)
            .putExtra("accountId", account.id))
    }

    private fun accountOptions(account: Account) {
        AlertDialog.Builder(requireContext())
            .setTitle(account.name)
            .setItems(arrayOf("Düzenle", "Sil")) { _, which ->
                if (which == 0) editAccount(account) else confirmDelete(account)
            }
            .show()
    }

    private fun editAccount(account: Account?) {
        showAccountDialog(requireContext(), account) { refresh() }
    }

    private fun confirmDelete(account: Account) {
        AlertDialog.Builder(requireContext())
            .setTitle("Hesabı sil")
            .setMessage("\"${account.name}\" ve ona ait favoriler silinsin mi?")
            .setPositiveButton("Sil") { _, _ ->
                App.store.deleteAccount(account.id)
                refresh()
            }
            .setNegativeButton("Vazgeç", null)
            .show()
    }
}

class AccountAdapter(
    private val onClick: (Account) -> Unit,
    private val onLongClick: (Account) -> Unit
) : RecyclerView.Adapter<AccountAdapter.Holder>() {
    private val items = mutableListOf<Account>()

    fun submit(values: List<Account>) {
        items.clear()
        items.addAll(values)
        notifyDataSetChanged()
    }

    override fun onCreateViewHolder(parent: ViewGroup, viewType: Int): Holder {
        val context = parent.context
        val root = LinearLayout(context).apply {
            orientation = LinearLayout.VERTICAL
            background = Ui.stroked(context, Ui.panel, Ui.border, 12f)
            setPadding(Ui.dp(context, 16f), Ui.dp(context, 14f),
                Ui.dp(context, 16f), Ui.dp(context, 14f))
            layoutParams = RecyclerView.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.WRAP_CONTENT).apply {
                setMargins(0, 0, 0, Ui.dp(context, 10f))
            }
        }
        val name = Ui.text(context, "", 17f, Ui.text, bold = true)
        val subtitle = Ui.text(context, "", 12f, Ui.textSecondary)
        root.addView(name)
        root.addView(subtitle, LinearLayout.LayoutParams(
            ViewGroup.LayoutParams.MATCH_PARENT,
            ViewGroup.LayoutParams.WRAP_CONTENT).apply {
            topMargin = Ui.dp(context, 5f)
        })
        return Holder(root, name, subtitle)
    }

    override fun onBindViewHolder(holder: Holder, position: Int) {
        val account = items[position]
        holder.name.text = account.name
        holder.subtitle.text = if (account.isXtream) {
            "Xtream · ${account.server}"
        } else {
            "M3U · ${account.playlistUrl.take(60)}"
        }
        holder.root.setOnClickListener { onClick(account) }
        holder.root.setOnLongClickListener {
            onLongClick(account)
            true
        }
    }

    override fun getItemCount(): Int = items.size

    class Holder(val root: LinearLayout, val name: TextView, val subtitle: TextView) :
        RecyclerView.ViewHolder(root)
}

fun showAccountDialog(context: Context, existing: Account?, onSaved: () -> Unit) {
    val form = LinearLayout(context).apply {
        orientation = LinearLayout.VERTICAL
        setPadding(Ui.dp(context, 20f), Ui.dp(context, 8f),
            Ui.dp(context, 20f), Ui.dp(context, 8f))
    }

    fun labelView(text: String): TextView =
        Ui.text(context, text, 12f, Ui.textSecondary).apply {
            setPadding(0, Ui.dp(context, 8f), 0, Ui.dp(context, 4f))
        }

    fun fieldView(value: String, hint: String, password: Boolean = false): EditText =
        EditText(context).apply {
            setText(value)
            this.hint = hint
            setTextColor(Ui.text)
            setHintTextColor(Ui.textFaint)
            textSize = 14f
            setSingleLine(true)
            setPadding(Ui.dp(context, 12f), Ui.dp(context, 10f),
                Ui.dp(context, 12f), Ui.dp(context, 10f))
            background = Ui.stroked(context, Ui.field, Ui.border, 10f)
            inputType = if (password) {
                InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_VARIATION_PASSWORD
            } else {
                InputType.TYPE_CLASS_TEXT
            }
        }

    fun group(labelText: String, value: String, hint: String,
              password: Boolean = false): Pair<LinearLayout, EditText> {
        val container = LinearLayout(context).apply { orientation = LinearLayout.VERTICAL }
        container.addView(labelView(labelText))
        val edit = fieldView(value, hint, password)
        container.addView(edit, LinearLayout.LayoutParams(
            ViewGroup.LayoutParams.MATCH_PARENT,
            ViewGroup.LayoutParams.WRAP_CONTENT))
        form.addView(container, LinearLayout.LayoutParams(
            ViewGroup.LayoutParams.MATCH_PARENT,
            ViewGroup.LayoutParams.WRAP_CONTENT))
        return container to edit
    }

    form.addView(labelView("Hesap adı"))
    val nameInput = fieldView(existing?.name ?: "", "Örn. Ana hesap")
    form.addView(nameInput, LinearLayout.LayoutParams(
        ViewGroup.LayoutParams.MATCH_PARENT,
        ViewGroup.LayoutParams.WRAP_CONTENT))

    form.addView(labelView("Hesap türü"))
    val typeSpinner = Spinner(context).apply {
        adapter = DarkSpinnerAdapter(context, listOf("M3U listesi", "Xtream Codes"))
        setSelection(if (existing?.isXtream == true) 1 else 0)
        background = Ui.stroked(context, Ui.field, Ui.border, 10f)
    }
    form.addView(typeSpinner, LinearLayout.LayoutParams(
        ViewGroup.LayoutParams.MATCH_PARENT, Ui.dp(context, 46f)))

    val (urlGroup, urlInput) = group("M3U / get.php adresi",
        existing?.playlistUrl ?: "", "http://sunucu:8080/get.php?username=...")
    val (serverGroup, serverInput) = group("Sunucu (Xtream)",
        existing?.server ?: "", "http://sunucu:8080")
    val (userGroup, userInput) = group("Kullanıcı adı",
        existing?.username ?: "", "Kullanıcı adı")
    val (passGroup, passInput) = group("Şifre",
        existing?.password ?: "", "Şifre", password = true)

    fun updateVisibility() {
        val xtream = typeSpinner.selectedItemPosition == 1
        urlGroup.visibility = if (xtream) View.GONE else View.VISIBLE
        serverGroup.visibility = if (xtream) View.VISIBLE else View.GONE
        userGroup.visibility = if (xtream) View.VISIBLE else View.GONE
        passGroup.visibility = if (xtream) View.VISIBLE else View.GONE
    }
    typeSpinner.onItemSelectedListener = object : AdapterView.OnItemSelectedListener {
        override fun onItemSelected(parent: AdapterView<*>?, view: View?, position: Int, id: Long) {
            updateVisibility()
        }
        override fun onNothingSelected(parent: AdapterView<*>?) {}
    }
    updateVisibility()

    val scroll = ScrollView(context).apply { addView(form) }
    val dialog = AlertDialog.Builder(context)
        .setTitle(if (existing == null) "Hesap Ekle" else "Hesabı Düzenle")
        .setView(scroll)
        .setPositiveButton("Kaydet", null)
        .setNegativeButton("Vazgeç", null)
        .create()

    dialog.setOnShowListener {
        dialog.getButton(AlertDialog.BUTTON_POSITIVE).setOnClickListener {
            val account = existing?.copy() ?: Account()
            account.name = nameInput.text.toString().trim()
            account.mode = if (typeSpinner.selectedItemPosition == 1) {
                Account.MODE_XTREAM
            } else {
                Account.MODE_M3U
            }
            account.playlistUrl = urlInput.text.toString().trim()
            account.server = serverInput.text.toString().trim()
            account.username = userInput.text.toString().trim()
            account.password = passInput.text.toString().trim()

            if (account.name.isEmpty()) {
                Ui.toast(context, "Hesap adı girin.")
                return@setOnClickListener
            }
            if (account.isXtream && (account.server.isEmpty() || account.username.isEmpty())) {
                Ui.toast(context, "Sunucu ve kullanıcı adı gerekli.")
                return@setOnClickListener
            }
            if (!account.isXtream && account.playlistUrl.isEmpty()) {
                Ui.toast(context, "M3U adresi gerekli.")
                return@setOnClickListener
            }
            App.store.addOrUpdate(account)
            (context.getSystemService(Context.INPUT_METHOD_SERVICE) as? InputMethodManager)
                ?.hideSoftInputFromWindow(nameInput.windowToken, 0)
            dialog.dismiss()
            onSaved()
        }
    }
    dialog.show()
}

// ------------------------------------------------------------------ library

data class LibraryRow(
    val key: String,
    val title: String,
    val subtitle: String,
    val kind: MediaKind,
    val url: String,
    val altUrl: String?,
    val startMs: Long,
    val isFavorite: Boolean
)

class LibraryFragment : Fragment() {
    private lateinit var recycler: RecyclerView
    private lateinit var emptyView: TextView
    private lateinit var searchEditText: EditText
    private lateinit var clearSearchButton: TextView
    private val adapter = LibraryAdapter({ open(it) }, { remove(it) })
    private val handler = android.os.Handler(android.os.Looper.getMainLooper())
    private var searchRunnable: Runnable? = null

    override fun onCreateView(inflater: android.view.LayoutInflater,
                              container: ViewGroup?,
                              savedInstanceState: Bundle?): View {
        val context = requireContext()
        val root = LinearLayout(context).apply {
            orientation = LinearLayout.VERTICAL
            setBackgroundColor(Ui.background)
            setPadding(Ui.dp(context, 18f), Ui.dp(context, 18f),
                Ui.dp(context, 18f), Ui.dp(context, 8f))
        }
        root.addView(Ui.text(context, "Kitaplık", 24f, Ui.text, bold = true))
        root.addView(Ui.text(context, "Favoriler ve yarım kalan yayınlar", 12f, Ui.textSecondary).apply {
            setPadding(0, Ui.dp(context, 8f), 0, Ui.dp(context, 12f))
        })
        
        // Search bar
        val searchBar = LinearLayout(context).apply {
            orientation = LinearLayout.HORIZONTAL
            setPadding(0, Ui.dp(context, 8f), 0, Ui.dp(context, 12f))
        }
        
        searchEditText = EditText(context).apply {
            hint = "Kitaplıkta ara..."
            setHintTextColor(Ui.textFaint)
            setTextColor(Ui.text)
            textSize = 14f
            setSingleLine(true)
            setPadding(Ui.dp(context, 12f), Ui.dp(context, 10f),
                Ui.dp(context, 12f), Ui.dp(context, 10f))
            background = Ui.stroked(context, Ui.field, Ui.border, 9f)
            addTextChangedListener(object : android.text.TextWatcher {
                override fun afterTextChanged(s: android.text.Editable?) {
                    val hasText = !s.isNullOrEmpty()
                    clearSearchButton.visibility = if (hasText) View.VISIBLE else View.GONE
                    searchRunnable?.let { handler.removeCallbacks(it) }
                    val task = Runnable { refresh() }
                    searchRunnable = task
                    handler.postDelayed(task, 180L)
                }
                override fun beforeTextChanged(s: CharSequence?, start: Int, count: Int, after: Int) {}
                override fun onTextChanged(s: CharSequence?, start: Int, before: Int, count: Int) {}
            })
        }
        
        clearSearchButton = Ui.button(context, "Temizle", small = true).apply {
            visibility = View.GONE
            setOnClickListener {
                searchEditText.setText("")
                val imm = context.getSystemService(Context.INPUT_METHOD_SERVICE) as? InputMethodManager
                imm?.hideSoftInputFromWindow(searchEditText.windowToken, 0)
            }
        }
        
        searchBar.addView(searchEditText, LinearLayout.LayoutParams(
            0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f))
        searchBar.addView(clearSearchButton, LinearLayout.LayoutParams(
            ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
            marginStart = Ui.dp(context, 8f)
        })
        root.addView(searchBar)
        
        emptyView = Ui.text(context, "Henüz favori veya devam eden yayın yok.", 15f, Ui.textFaint).apply {
            gravity = android.view.Gravity.CENTER
            setPadding(0, Ui.dp(context, 40f), 0, 0)
            visibility = View.GONE
        }
        root.addView(emptyView)
        recycler = RecyclerView(context).apply {
            layoutManager = LinearLayoutManager(context)
            adapter = this@LibraryFragment.adapter
        }
        root.addView(recycler, LinearLayout.LayoutParams(
            ViewGroup.LayoutParams.MATCH_PARENT, 0, 1f))
        return root
    }

    override fun onResume() {
        super.onResume()
        refresh()
    }

    fun refresh() {
        if (!isAdded) return
        val query = if (this::searchEditText.isInitialized) {
            searchEditText.text.toString().trim().lowercase(java.util.Locale("tr", "TR"))
        } else ""
        
        val rows = mutableListOf<LibraryRow>()
        App.store.resume.sortedByDescending { it.updatedAt }.forEach { entry ->
            val minutes = (entry.position / 60_000).toInt()
            val seconds = ((entry.position / 1000) % 60).toInt()
            rows.add(LibraryRow(
                key = entry.key,
                title = entry.title,
                subtitle = "Devam Et · %d:%02d".format(minutes, seconds),
                kind = entry.kind,
                url = entry.url,
                altUrl = null,
                startMs = entry.position,
                isFavorite = false
            ))
        }
        App.store.favorites.forEach { favorite ->
            rows.add(LibraryRow(
                key = favorite.key,
                title = favorite.title,
                subtitle = "Favori · ${favorite.kind.label}",
                kind = favorite.kind,
                url = favorite.url,
                altUrl = favorite.altUrl,
                startMs = 0,
                isFavorite = true
            ))
        }
        
        val filtered = if (query.isEmpty()) {
            rows
        } else {
            val tr = java.util.Locale("tr", "TR")
            rows.filter { row ->
                row.title.lowercase(tr).contains(query) ||
                row.subtitle.lowercase(tr).contains(query)
            }
        }
        
        adapter.submit(filtered)
        emptyView.visibility = if (filtered.isEmpty()) View.VISIBLE else View.GONE
    }

    private fun open(row: LibraryRow) {
        if (row.url.isEmpty()) {
            Ui.toast(requireContext(), "Bu öğe için oynatma adresi yok.")
            return
        }
        playMedia(requireContext(), row.title, row.url, row.altUrl,
            row.kind, row.key, row.startMs)
    }

    private fun remove(row: LibraryRow) {
        if (row.isFavorite) {
            App.store.removeFavorite(row.key)
        } else {
            App.store.removeResume(row.key)
        }
        refresh()
    }
}

class LibraryAdapter(
    private val onClick: (LibraryRow) -> Unit,
    private val onLongClick: (LibraryRow) -> Unit
) : RecyclerView.Adapter<LibraryAdapter.Holder>() {
    private val items = mutableListOf<LibraryRow>()

    fun submit(values: List<LibraryRow>) {
        items.clear()
        items.addAll(values)
        notifyDataSetChanged()
    }

    override fun onCreateViewHolder(parent: ViewGroup, viewType: Int): Holder {
        val context = parent.context
        val root = LinearLayout(context).apply {
            orientation = LinearLayout.VERTICAL
            background = Ui.stroked(context, Ui.panel, Ui.border, 12f)
            setPadding(Ui.dp(context, 16f), Ui.dp(context, 13f),
                Ui.dp(context, 16f), Ui.dp(context, 13f))
            layoutParams = RecyclerView.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.WRAP_CONTENT).apply {
                setMargins(0, 0, 0, Ui.dp(context, 10f))
            }
        }
        val title = Ui.text(context, "", 16f, Ui.text, bold = true).apply {
            maxLines = 1
            ellipsize = android.text.TextUtils.TruncateAt.END
        }
        val subtitle = Ui.text(context, "", 12f, Ui.textSecondary)
        root.addView(title)
        root.addView(subtitle, LinearLayout.LayoutParams(
            ViewGroup.LayoutParams.MATCH_PARENT,
            ViewGroup.LayoutParams.WRAP_CONTENT).apply {
            topMargin = Ui.dp(context, 5f)
        })
        return Holder(root, title, subtitle)
    }

    override fun onBindViewHolder(holder: Holder, position: Int) {
        val row = items[position]
        holder.title.text = row.title
        holder.subtitle.text = row.subtitle
        holder.root.setOnClickListener { onClick(row) }
        holder.root.setOnLongClickListener {
            onLongClick(row)
            true
        }
    }

    override fun getItemCount(): Int = items.size

    class Holder(val root: LinearLayout, val title: TextView, val subtitle: TextView) :
        RecyclerView.ViewHolder(root)
}
