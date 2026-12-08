package com.hamzaozcan.iptvlite

import android.content.Context
import android.graphics.Color
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.util.TypedValue
import android.view.Gravity
import android.view.View
import android.view.ViewGroup
import android.widget.ArrayAdapter
import android.widget.LinearLayout
import android.widget.TextView
import android.widget.Toast
import androidx.recyclerview.widget.RecyclerView

object Ui {
    val background = 0xFF0B0D12.toInt()
    val panel = 0xFF12151C.toInt()
    val panelRaised = 0xFF191D27.toInt()
    val field = 0xFF1F2430.toInt()
    val border = 0x14FFFFFF
    val accent = 0xFF51AFFF.toInt()
    val accentSoft = 0x2E51AFFF.toInt()
    val text = 0xFFF5F6F8.toInt()
    val textSecondary = 0xFFA6B0C2.toInt()
    val textFaint = 0xFF8A93A6.toInt()
    val live = 0xFFFF525F.toInt()
    val success = 0xFF52D98F.toInt()

    fun dp(context: Context, value: Float): Int =
        (value * context.resources.displayMetrics.density + 0.5f).toInt()

    fun text(context: Context, value: String, sizeSp: Float,
             color: Int = text, bold: Boolean = false): TextView =
        TextView(context).apply {
            text = value
            setTextColor(color)
            setTextSize(TypedValue.COMPLEX_UNIT_SP, sizeSp)
            if (bold) typeface = Typeface.create("sans-serif-medium", Typeface.NORMAL)
            includeFontPadding = false
        }

    fun button(context: Context, value: String, accentFill: Boolean = false,
               small: Boolean = false): TextView =
        text(context, value, if (small) 13f else 14f,
            if (accentFill) Color.BLACK else text, bold = true).apply {
            gravity = Gravity.CENTER
            setPadding(dp(context, 14f), dp(context, if (small) 8f else 10f),
                dp(context, 14f), dp(context, if (small) 8f else 10f))
            background = rounded(context, if (accentFill) accent else field, 10f)
            isClickable = true
            isFocusable = true
        }

    fun rounded(context: Context, color: Int, radiusDp: Float): GradientDrawable =
        GradientDrawable().apply {
            setColor(color)
            cornerRadius = dp(context, radiusDp).toFloat()
        }

    fun stroked(context: Context, fill: Int, strokeColor: Int, radiusDp: Float,
                strokeWidthDp: Float = 1f): GradientDrawable =
        GradientDrawable().apply {
            setColor(fill)
            cornerRadius = dp(context, radiusDp).toFloat()
            setStroke(dp(context, strokeWidthDp), strokeColor)
        }

    fun divider(context: Context): View =
        View(context).apply {
            setBackgroundColor(0x1AFFFFFF)
            layoutParams = LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, dp(context, 1f))
        }

    fun toast(context: Context, message: String) {
        Toast.makeText(context, message, Toast.LENGTH_SHORT).show()
    }

    fun spacer(context: Context, heightDp: Float): View =
        View(context).apply {
            layoutParams = LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, dp(context, heightDp))
        }
}

class DarkSpinnerAdapter(context: Context, items: List<String>) :
    ArrayAdapter<String>(context, android.R.layout.simple_spinner_item, items) {

    override fun getView(position: Int, convertView: View?, parent: ViewGroup): View {
        val view = super.getView(position, convertView, parent) as TextView
        view.setTextColor(Ui.textSecondary)
        view.textSize = 14f
        view.gravity = Gravity.CENTER_VERTICAL
        view.setPadding(Ui.dp(context, 10f), Ui.dp(context, 8f),
            Ui.dp(context, 10f), Ui.dp(context, 8f))
        return view
    }

    override fun getDropDownView(position: Int, convertView: View?, parent: ViewGroup): View {
        val view = super.getDropDownView(position, convertView, parent) as TextView
        view.setTextColor(Ui.text)
        view.textSize = 14f
        view.setBackgroundColor(Ui.panelRaised)
        view.setPadding(Ui.dp(context, 14f), Ui.dp(context, 12f),
            Ui.dp(context, 14f), Ui.dp(context, 12f))
        return view
    }
}

/** Grid/list row for catalog streams. */
class StreamAdapter(
    private val onClick: (StreamItem) -> Unit,
    private val onLongClick: (StreamItem) -> Unit
) : RecyclerView.Adapter<StreamAdapter.Holder>() {

    private val items = mutableListOf<StreamItem>()

    fun submit(values: List<StreamItem>) {
        items.clear()
        items.addAll(values)
        notifyDataSetChanged()
    }

    override fun onCreateViewHolder(parent: ViewGroup, viewType: Int): Holder {
        val context = parent.context
        val root = LinearLayout(context).apply {
            orientation = LinearLayout.VERTICAL
            background = Ui.stroked(context, Ui.panel, Ui.border, 10f)
            setPadding(Ui.dp(context, 12f), Ui.dp(context, 10f),
                Ui.dp(context, 12f), Ui.dp(context, 10f))
            layoutParams = RecyclerView.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.WRAP_CONTENT)
            (layoutParams as RecyclerView.LayoutParams).setMargins(
                Ui.dp(context, 5f), Ui.dp(context, 5f),
                Ui.dp(context, 5f), Ui.dp(context, 5f))
            minimumHeight = Ui.dp(context, 66f)
        }
        val name = Ui.text(context, "", 14f, Ui.text, bold = true).apply {
            maxLines = 2
            ellipsize = android.text.TextUtils.TruncateAt.END
        }
        val meta = Ui.text(context, "", 11f, Ui.textSecondary).apply {
            maxLines = 1
            ellipsize = android.text.TextUtils.TruncateAt.END
        }
        root.addView(name, LinearLayout.LayoutParams(
            ViewGroup.LayoutParams.MATCH_PARENT,
            ViewGroup.LayoutParams.WRAP_CONTENT))
        root.addView(meta, LinearLayout.LayoutParams(
            ViewGroup.LayoutParams.MATCH_PARENT,
            ViewGroup.LayoutParams.WRAP_CONTENT).apply {
            topMargin = Ui.dp(context, 5f)
        })
        return Holder(root, name, meta)
    }

    override fun onBindViewHolder(holder: Holder, position: Int) {
        val item = items[position]
        val favPrefix = if (App.store.isFavorite(item.key)) "★ " else ""
        holder.name.text = "$favPrefix${item.name}"
        val kindLabel = when (item.kind) {
            MediaKind.LIVE -> "CANLI"
            MediaKind.VOD -> "FİLM"
            MediaKind.SERIES -> "DİZİ"
        }
        val color = when (item.kind) {
            MediaKind.LIVE -> Ui.live
            MediaKind.VOD -> Ui.accent
            MediaKind.SERIES -> 0xFF9B8CFF.toInt()
        }
        holder.meta.text = "$kindLabel · ${item.categoryName}"
        holder.meta.setTextColor(color)
        holder.root.setOnClickListener { onClick(item) }
        holder.root.setOnLongClickListener {
            onLongClick(item)
            true
        }
    }

    override fun getItemCount(): Int = items.size

    class Holder(val root: LinearLayout, val name: TextView, val meta: TextView) :
        RecyclerView.ViewHolder(root)
}
