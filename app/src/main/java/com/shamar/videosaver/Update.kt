package com.shamar.videosaver

import android.app.Activity
import android.app.Dialog
import android.content.Context
import android.content.Intent
import android.graphics.Color
import android.graphics.Typeface
import android.graphics.drawable.ColorDrawable
import android.graphics.drawable.GradientDrawable
import android.net.Uri
import android.view.Gravity
import android.view.View
import android.view.WindowManager
import android.view.animation.DecelerateInterpolator
import android.widget.FrameLayout
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView
import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.URL
import kotlin.concurrent.thread

/**
 * App updates. The app asks the license server (GET /api/update) what the newest version is:
 * {"code": 49, "name": "1.0.0", "url": "https://...apk or page...", "notes": "what is new"}
 * How the new file is delivered can be decided later: for now the "Update" button opens `url`.
 */
object Updater {
    sealed class Result {
        object UpToDate : Result()
        class Available(val name: String, val url: String, val notes: String) : Result()
        class Failed(val why: String) : Result()
    }

    fun currentCode(c: Context): Long = try {
        val i = c.packageManager.getPackageInfo(c.packageName, 0)
        if (android.os.Build.VERSION.SDK_INT >= 28) i.longVersionCode else @Suppress("DEPRECATION") i.versionCode.toLong()
    } catch (e: Exception) { 0L }

    fun currentName(c: Context): String = try {
        c.packageManager.getPackageInfo(c.packageName, 0).versionName ?: ""
    } catch (e: Exception) { "" }

    /** Call from a background thread. */
    fun check(c: Context): Result {
        return try {
            val conn = URL(License.SERVER + "/api/update").openConnection() as HttpURLConnection
            conn.connectTimeout = 10_000
            conn.readTimeout = 10_000
            val http = conn.responseCode
            if (http == 404) return Result.Failed("Update info is not set up on the server yet.")
            val text = (if (http in 200..299) conn.inputStream else conn.errorStream)
                ?.bufferedReader()?.use { it.readText() } ?: ""
            val j = JSONObject(text)
            val code = j.optLong("code", 0)
            if (code <= 0) return Result.Failed("No update has been published yet.")
            if (code > currentCode(c)) Result.Available(j.optString("name"), j.optString("url"), j.optString("notes"))
            else Result.UpToDate
        } catch (e: java.io.IOException) {
            Result.Failed("No connection. Check your internet and try again.")
        } catch (e: Exception) {
            Result.Failed("Could not read the update info.")
        }
    }
}

/** The dark grey colour used on the bottom buttons and in Settings. */
fun Activity.buttonBg(r: Float) = roundBg(Color.parseColor("#29372F"), r).apply {
    setStroke(resources.displayMetrics.density.toInt().coerceAtLeast(1), Color.parseColor("#324139"))
}

private fun Activity.roundBg(color: Int, r: Float) = GradientDrawable().apply {
    setColor(color)
    cornerRadius = r * resources.displayMetrics.density
}

/** Settings panel: slides in from the left and covers 3/4 of the screen. */
fun Activity.showSettingsDialog() {
    val dp = resources.displayMetrics.density
    fun px(v: Int) = (v * dp).toInt()
    val panelW = (resources.displayMetrics.widthPixels * 0.75f).toInt()
    val cPanel = Color.parseColor("#F4F1EA")
    val cCard = Color.parseColor("#FFFFFF")
    val cLine = Color.parseColor("#E4E0D6")
    val cSub = Color.parseColor("#6B756F")
    val cText = Color.parseColor("#16231E")

    var closeAnimated: () -> Unit = {}
    val d = object : Dialog(this, android.R.style.Theme_Material_NoActionBar) {
        @Deprecated("Deprecated in Java")
        override fun onBackPressed() = closeAnimated()
    }

    fun tv(t: String, size: Float, color: Int, bold: Boolean = false) = TextView(this).apply {
        text = t; textSize = size; setTextColor(color)
        if (bold) setTypeface(typeface, Typeface.BOLD)
    }

    // header: title + close icon on the right
    val closeBtn = ImageView(this).apply {
        setImageResource(R.drawable.ic_close)
        setColorFilter(cText)
        contentDescription = "Close"
        scaleType = ImageView.ScaleType.CENTER
        background = roundBg(cCard, 14f)
        setOnClickListener { closeAnimated() }
    }
    val header = LinearLayout(this).apply {
        orientation = LinearLayout.HORIZONTAL
        gravity = Gravity.CENTER_VERTICAL
        setPadding(px(12), px(12), px(12), px(12))
        addView(tv("Settings", 20f, cText, true).apply { setPadding(px(6), 0, 0, 0) },
            LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f))
        addView(closeBtn, LinearLayout.LayoutParams(px(35), px(35)))
    }

    // compact top-aligned logo + app name + live key time
    val keyLabel = tv("KEY VALID TIME", 9f, cSub, true).apply {
        letterSpacing = 0.12f
        gravity = Gravity.CENTER
    }
    val keyTime = tv(License.timeLeftLive(this), 16f, cText, true).apply {
        gravity = Gravity.CENTER
        typeface = Typeface.MONOSPACE
        setTypeface(typeface, Typeface.BOLD)
    }
    val keyDate = tv("", 10f, cSub).apply { gravity = Gravity.CENTER }
    fun refreshKey() {
        val t = License.timeLeftLive(this@showSettingsDialog)
        keyTime.text = t
        keyTime.setTextColor(
            when (t) {
                "Expired", "No active key" -> Color.parseColor("#C0392B")
                "Lifetime" -> Color.parseColor("#0F9D6E")
                else -> cText
            }
        )
        val dt = License.expiryDateText(this@showSettingsDialog)
        keyDate.text = if (dt.isEmpty()) "" else "Ends " + dt
        keyDate.visibility = if (dt.isEmpty()) View.GONE else View.VISIBLE
    }
    refreshKey()
    val versionCard = LinearLayout(this).apply {
        orientation = LinearLayout.VERTICAL
        gravity = Gravity.CENTER_HORIZONTAL
        addView(ImageView(this@showSettingsDialog).apply {
            setImageResource(R.mipmap.ic_launcher)
            scaleType = ImageView.ScaleType.CENTER_CROP
            // round logo instead of a square box
            outlineProvider = object : android.view.ViewOutlineProvider() {
                override fun getOutline(v: View, o: android.graphics.Outline) { o.setOval(0, 0, v.width, v.height) }
            }
            clipToOutline = true
        }, LinearLayout.LayoutParams(px(51), px(51)))
        addView(tv("Vidro", 16f, cText, true).apply {
            gravity = Gravity.CENTER
            setPadding(0, px(4), 0, 0)
        }, LinearLayout.LayoutParams(-2, -2))
        addView(LinearLayout(this@showSettingsDialog).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER_HORIZONTAL
            background = roundBg(cCard, 20f)
            setPadding(px(18), px(8), px(18), px(8))
            addView(keyLabel, LinearLayout.LayoutParams(-2, -2))
            addView(keyTime, LinearLayout.LayoutParams(-2, -2).apply { topMargin = px(1) })
            addView(keyDate, LinearLayout.LayoutParams(-2, -2).apply { topMargin = px(1) })
        }, LinearLayout.LayoutParams(-2, -2).apply { topMargin = px(10) })
    }

    // ---------------------------------------------------------------------------------------------
    //  Layout: search box, a 2-column grid of tiles (tap a tile and its flow opens right under its row),
    //  then a short list of cards (same idea: tap and the flow opens inside the card). One open at a time.
    //  Colours are the same ones the Settings panel always used.
    // ---------------------------------------------------------------------------------------------
    val act = this
    val green = Color.parseColor("#0F9D6E")
    val cardClosers = ArrayList<() -> Unit>()
    lateinit var scroll: ScrollView
    lateinit var closeTile: () -> Unit
    lateinit var renderTiles: (Boolean) -> Unit
    var openTile: String? = null
    var query = ""
    val cardViews = ArrayList<Pair<View, String>>()
    val cardsBox = LinearLayout(this).apply {
        orientation = LinearLayout.VERTICAL
        layoutTransition = android.animation.LayoutTransition().apply { enableTransitionType(android.animation.LayoutTransition.CHANGING) }
    }
    val gridBox = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }

    fun detach(v: View) { (v.parent as? android.view.ViewGroup)?.removeView(v) }
    fun note(t: String) = tv(t, 12f, cSub).apply { setLineSpacing(0f, 1.15f) }
    fun section(t: String) = tv(t, 14f, cText, true).apply { setPadding(px(4), px(2), 0, px(8)) }

    fun button(label: String, filled: Boolean, onClick: () -> Unit) = tv(label, 13f, if (filled) Color.WHITE else cText, true).apply {
        gravity = Gravity.CENTER
        minimumHeight = px(40)
        background = roundBg(if (filled) green else cPanel, 12f)
        isClickable = true
        isFocusable = true
        setOnClickListener { onClick() }
    }

    /** A small on/off switch. */
    fun pill(isOn: () -> Boolean, flip: () -> Unit): FrameLayout {
        val knob = View(act).apply { background = GradientDrawable().apply { shape = GradientDrawable.OVAL; setColor(Color.WHITE) } }
        val f = FrameLayout(act)
        fun paint(animate: Boolean) {
            val on = isOn()
            f.background = roundBg(if (on) green else cLine, 13f)
            val x = if (on) px(24).toFloat() else px(2).toFloat()
            if (animate) knob.animate().translationX(x).setDuration(120).start() else knob.translationX = x
        }
        f.addView(knob, FrameLayout.LayoutParams(px(22), px(22)).apply { topMargin = px(2) })
        f.setOnClickListener { flip(); paint(true) }
        paint(false)
        return f
    }

    fun twoButtons(a: View, b: View) = LinearLayout(act).apply {
        orientation = LinearLayout.HORIZONTAL
        addView(a, LinearLayout.LayoutParams(0, px(40), 1f).apply { rightMargin = px(8) })
        addView(b, LinearLayout.LayoutParams(0, px(40), 1f))
    }

    fun stack(vararg v: View) = LinearLayout(act).apply {
        orientation = LinearLayout.VERTICAL
        v.forEachIndexed { i, x -> addView(x, LinearLayout.LayoutParams(-1, -2).apply { if (i > 0) topMargin = px(10) }) }
    }

    /** A wide card (used for the list under the tiles). Tap: its flow opens inside it. */
    fun card(icon: Int, title: String, sub: TextView, content: View): LinearLayout {
        val arrow = tv("›", 22f, cSub)
        val body = LinearLayout(act).apply {
            orientation = LinearLayout.VERTICAL
            visibility = View.GONE
            setPadding(px(14), 0, px(14), px(14))
            addView(View(act).apply { setBackgroundColor(cLine) }, LinearLayout.LayoutParams(-1, 1).apply { bottomMargin = px(12) })
            addView(content, LinearLayout.LayoutParams(-1, -2))
        }
        val head = LinearLayout(act).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(px(12), px(10), px(14), px(10))
            minimumHeight = px(58)
            isClickable = true
            isFocusable = true
            addView(FrameLayout(act).apply {
                background = GradientDrawable().apply { shape = GradientDrawable.OVAL; setColor(cPanel) }
                addView(ImageView(act).apply {
                    setImageResource(icon)
                    setColorFilter(green)
                }, FrameLayout.LayoutParams(px(20), px(20), Gravity.CENTER))
            }, LinearLayout.LayoutParams(px(38), px(38)))
            addView(LinearLayout(act).apply {
                orientation = LinearLayout.VERTICAL
                setPadding(px(12), 0, px(6), 0)
                addView(tv(title, 15f, cText, true))
                addView(sub.apply { setPadding(0, px(2), 0, 0) })
            }, LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f))
            addView(arrow)
        }
        val card = LinearLayout(act).apply {
            orientation = LinearLayout.VERTICAL
            background = roundBg(cCard, 16f)
            layoutTransition = android.animation.LayoutTransition().apply { enableTransitionType(android.animation.LayoutTransition.CHANGING) }
            addView(head, LinearLayout.LayoutParams(-1, -2))
            addView(body, LinearLayout.LayoutParams(-1, -2))
        }
        fun setOpen(open: Boolean) {
            if (open == (body.visibility == View.VISIBLE)) return
            body.visibility = if (open) View.VISIBLE else View.GONE
            arrow.animate().rotation(if (open) 90f else 0f).setDuration(150).start()
        }
        cardClosers.add { setOpen(false) }
        head.setOnClickListener {
            val open = body.visibility != View.VISIBLE
            if (open) { cardClosers.forEach { c -> c() }; closeTile() }
            setOpen(open)
            if (open) card.postDelayed({ scroll.smoothScrollTo(0, (cardsBox.top + card.top - px(10)).coerceAtLeast(0)) }, 220)
        }
        cardViews.add(card to title.lowercase())
        cardsBox.addView(card, LinearLayout.LayoutParams(-1, -2).apply { bottomMargin = px(10) })
        return card
    }

    // ---- contents of every setting -------------------------------------------------------------
    // Paste link: the link box opens in the tile, "Download" continues in the download page
    val linkBox = android.widget.EditText(this).apply {
        hint = "Paste a video link"
        textSize = 14f
        setTextColor(cText)
        setHintTextColor(cSub)
        setSingleLine(true)
        inputType = android.text.InputType.TYPE_CLASS_TEXT or android.text.InputType.TYPE_TEXT_VARIATION_URI
        background = roundBg(cPanel, 12f)
        setPadding(px(12), px(10), px(12), px(10))
    }
    val pasteMsg = note("Paste a link, then tap Download.")
    val pasteContent = stack(
        linkBox,
        twoButtons(
            button("Paste", false) {
                try {
                    val cm = act.getSystemService(Context.CLIPBOARD_SERVICE) as android.content.ClipboardManager
                    val t = cm.primaryClip?.getItemAt(0)?.coerceToText(act)?.toString() ?: ""
                    if (t.isNotBlank()) { linkBox.setText(t.trim()); pasteMsg.text = "Paste a link, then tap Download."; pasteMsg.setTextColor(cSub) }
                    else android.widget.Toast.makeText(act, "Nothing copied yet", android.widget.Toast.LENGTH_SHORT).show()
                } catch (e: Exception) { }
            },
            button("Download", true) {
                val m = Regex("https?://\\S+").find(linkBox.text.toString())
                if (m == null) {
                    pasteMsg.text = "That is not a link. It must start with http"
                    pasteMsg.setTextColor(Color.parseColor("#C0392B"))
                } else {
                    closeAnimated()
                    startActivity(Intent(act, MainActivity::class.java)
                        .setAction(Intent.ACTION_SEND).setType("text/plain")
                        .putExtra(Intent.EXTRA_TEXT, m.value)
                        .addFlags(Intent.FLAG_ACTIVITY_REORDER_TO_FRONT or Intent.FLAG_ACTIVITY_SINGLE_TOP))
                }
            }
        ),
        pasteMsg
    )

    // Bots: the bots show up inside the opened tile
    fun botItem(title: String, sub: String, subColor: Int, iconBg: Int, open: () -> Unit) = LinearLayout(this).apply {
        orientation = LinearLayout.HORIZONTAL
        gravity = Gravity.CENTER_VERTICAL
        background = roundBg(cPanel, 12f)
        setPadding(px(10), px(10), px(10), px(10))
        isClickable = true
        isFocusable = true
        addView(FrameLayout(act).apply {
            background = GradientDrawable().apply { shape = GradientDrawable.OVAL; setColor(iconBg) }
            addView(ImageView(act).apply {
                setImageResource(R.drawable.ic_wa_bot)
                setColorFilter(Color.WHITE)
            }, FrameLayout.LayoutParams(px(15), px(15), Gravity.CENTER))
        }, LinearLayout.LayoutParams(px(28), px(28)))
        addView(LinearLayout(act).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(px(10), 0, 0, 0)
            addView(tv(title, 14f, cText, true))
            addView(tv(sub, 11f, subColor).apply { setPadding(0, px(1), 0, 0) })
        }, LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f))
        addView(tv("›", 20f, cSub))
        setOnClickListener { open() }
    }
    Bot.checkStillLinked(applicationContext)
    val waItem = botItem("WhatsApp Bot",
        if (Bot.confirmed(this)) "Linked • +" + Bot.number(this) else "Not linked",
        if (Bot.confirmed(this)) green else cSub,
        Color.parseColor("#25D366")) { startActivity(Intent(act, BotActivity::class.java)) }
    val tgItem = botItem("Telegram Bot",
        if (Bot.tgLinked(this)) "Connected • @" + Bot.tgUsername(this) else "Not connected",
        if (Bot.tgLinked(this)) Color.parseColor("#2AABEE") else cSub,
        Color.parseColor("#2AABEE")) { startActivity(Intent(act, TelegramBotActivity::class.java)) }
    val linkedCount = (if (Bot.confirmed(this)) 1 else 0) + (if (Bot.tgLinked(this)) 1 else 0)
    val botsContent = stack(waItem, tgItem)

    // Floating button
    fun bubbleWord() = if (BubbleService.isOn(act)) "On" else "Off"
    val bubbleBadge = tv(bubbleWord(), 11f, if (BubbleService.isOn(this)) green else cSub)
    val bubblePill = pill({ BubbleService.isOn(act) }) {
        BubbleService.toggle(act)
        bubbleBadge.text = bubbleWord()
        bubbleBadge.setTextColor(if (BubbleService.isOn(act)) green else cSub)
    }
    val bubbleContent = stack(
        note("A small button that floats over other apps. Copy a link, tap it, and the video is downloaded for you."),
        LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            addView(tv("Show the button", 13f, cText, true), LinearLayout.LayoutParams(0, -2, 1f))
            addView(bubblePill, LinearLayout.LayoutParams(px(48), px(26)))
        }
    )
    val vaultContent = stack(
        note("Keep videos locked away from the gallery. Only you can open them."),
        button("Open vault", true) { startActivity(Intent(act, VaultActivity::class.java)) })
    val statusContent = stack(
        note("See the statuses your contacts posted and save the ones you like."),
        button("Open status saver", true) { startActivity(Intent(act, StatusActivity::class.java)) })
    val inviteContent = stack(
        note("Share your invite. For every friend who joins you get 1 day of free key time."),
        button("Invite now", true) { startActivity(Intent(act, InviteActivity::class.java)) })

    // ---- the tile grid -------------------------------------------------------------------------
    class TileDef(val title: String, val icon: Int, val words: String, val badge: TextView, val content: View)
    fun badge(t: String, c: Int = cSub) = tv(t, 11f, c)
    val tiles = listOf(
        TileDef("Paste link", R.drawable.ic_copy, "download url video", badge("Download"), pasteContent),
        TileDef("Bots", R.drawable.ic_wa_bot, "whatsapp telegram bot",
            badge(when (linkedCount) { 0 -> "None linked"; 1 -> "1 linked"; else -> "$linkedCount linked" }, if (linkedCount > 0) green else cSub), botsContent),
        TileDef("Floating button", R.drawable.ic_go, "bubble overlay", bubbleBadge, bubbleContent),
        TileDef("Private vault", R.drawable.ic_lock, "locked hidden secret", badge("Locked"), vaultContent),
        TileDef("Status saver", R.drawable.ic_share, "whatsapp status save", badge("WhatsApp"), statusContent),
        TileDef("Invite friends", R.drawable.ic_invite, "free key share", badge("+1 day free"), inviteContent)
    )
    val tileViews = HashMap<String, LinearLayout>()
    fun tileView(t: TileDef): LinearLayout = tileViews.getOrPut(t.title) {
        LinearLayout(act).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER
            setPadding(px(6), px(10), px(6), px(8))
            isClickable = true
            isFocusable = true
            addView(FrameLayout(act).apply {
                background = GradientDrawable().apply { shape = GradientDrawable.OVAL; setColor(cPanel) }
                addView(ImageView(act).apply {
                    setImageResource(t.icon)
                    setColorFilter(green)
                }, FrameLayout.LayoutParams(px(19), px(19), Gravity.CENTER))
            }, LinearLayout.LayoutParams(px(38), px(38)))
            addView(tv(t.title, 13f, cText, true).apply { gravity = Gravity.CENTER; maxLines = 1; setPadding(0, px(8), 0, 0) })
            detach(t.badge)
            addView(t.badge.apply { gravity = Gravity.CENTER; maxLines = 1; setPadding(0, px(1), 0, 0) })
            setOnClickListener {
                cardClosers.forEach { c -> c() }
                openTile = if (openTile == t.title) null else t.title
                renderTiles(openTile != null)
            }
        }
    }
    fun detailView(t: TileDef) = LinearLayout(act).apply {
        orientation = LinearLayout.VERTICAL
        background = roundBg(cCard, 16f)
        setPadding(px(14), px(12), px(14), px(14))
        addView(LinearLayout(act).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            addView(tv(t.title, 15f, cText, true), LinearLayout.LayoutParams(0, -2, 1f))
            addView(tv("✕", 14f, cSub).apply {
                setPadding(px(10), px(4), px(2), px(4))
                setOnClickListener { closeTile() }
            })
        })
        addView(View(act).apply { setBackgroundColor(cLine) }, LinearLayout.LayoutParams(-1, 1).apply { topMargin = px(10); bottomMargin = px(12) })
        detach(t.content)
        addView(t.content, LinearLayout.LayoutParams(-1, -2))
    }
    val emptyNote = note("Nothing found").apply { gravity = Gravity.CENTER; visibility = View.GONE; setPadding(0, px(10), 0, px(10)) }
    fun render(scrollTo: Boolean) {
        gridBox.removeAllViews()
        val q = query.trim().lowercase()
        val vis = tiles.filter { q.isEmpty() || (it.title + " " + it.words).lowercase().contains(q) }
        var i = 0
        while (i < vis.size) {
            val pair = vis.subList(i, minOf(i + 2, vis.size))
            val row = LinearLayout(act).apply { orientation = LinearLayout.HORIZONTAL }
            pair.forEachIndexed { k, t ->
                val v = tileView(t)
                detach(v)
                v.background = roundBg(cCard, 16f).apply { if (openTile == t.title) setStroke(px(2), green) }
                row.addView(v, LinearLayout.LayoutParams(0, px(86), 1f).apply { if (k == 0) rightMargin = px(5) else leftMargin = px(5) })
            }
            if (pair.size == 1) row.addView(View(act), LinearLayout.LayoutParams(0, px(86), 1f).apply { leftMargin = px(5) })
            gridBox.addView(row, LinearLayout.LayoutParams(-1, -2).apply { bottomMargin = px(10) })
            val open = pair.firstOrNull { it.title == openTile }
            if (open != null) {
                val dv = detailView(open)
                gridBox.addView(dv, LinearLayout.LayoutParams(-1, -2).apply { bottomMargin = px(10) })
                if (scrollTo) dv.postDelayed({ scroll.smoothScrollTo(0, (gridBox.top + dv.top - px(10)).coerceAtLeast(0)) }, 120)
            }
            i += 2
        }
        var cardShown = 0
        for ((v, name) in cardViews) {
            val show = q.isEmpty() || name.contains(q)
            v.visibility = if (show) View.VISIBLE else View.GONE
            if (show) cardShown++
        }
        emptyNote.visibility = if (vis.isEmpty() && cardShown == 0) View.VISIBLE else View.GONE
    }
    renderTiles = { sc -> render(sc) }
    closeTile = { if (openTile != null) { openTile = null; renderTiles(false) } }

    // ---- the list under the grid ---------------------------------------------------------------
    // Hide app icon
    val hideSub = note(if (HideIcon.isHidden(this)) "Hidden • tap to show" else "Remove the icon from the home screen")
    lateinit var hideBtn: TextView
    fun refreshHideBtn() { hideBtn.text = if (HideIcon.isHidden(act)) "Show icon again" else "Hide icon" }
    hideBtn = button("", true) {
        if (HideIcon.isHidden(act)) {
            HideIcon.set(act, false)
            hideSub.text = "Remove the icon from the home screen"
            refreshHideBtn()
            android.widget.Toast.makeText(act, "Icon is back", android.widget.Toast.LENGTH_SHORT).show()
        } else {
            android.app.AlertDialog.Builder(act)
                .setTitle("Hide app icon?")
                .setMessage("The icon disappears from the home screen and app list. The app keeps working.\n\nTo open it again, dial " + HideIcon.CODE + " in the Phone app. If that does not work on your phone, open Settings > Apps > Vidro > Open.")
                .setPositiveButton("Hide") { _, _ ->
                    HideIcon.set(act, true)
                    hideSub.text = "Hidden • tap to show"
                    refreshHideBtn()
                    android.widget.Toast.makeText(act, "Icon hidden. Dial " + HideIcon.CODE + " to open", android.widget.Toast.LENGTH_LONG).show()
                }
                .setNegativeButton("Cancel", null)
                .show()
        }
    }
    refreshHideBtn()
    card(R.drawable.ic_lock, "Hide app icon", hideSub, stack(
        note("Removes the icon from the home screen and the app list. The app keeps working. To open it, dial " + HideIcon.CODE + " in the Phone app."),
        hideBtn
    ))

    // Check update: shows the live state (version / downloading with speed / ready)
    val updSub = note("Version " + Updater.currentName(this))
    fun refreshUpdateRow() { updSub.text = AppUpdater.statusLine(act) }
    val updListener: () -> Unit = { refreshUpdateRow() }
    AppUpdater.listen(updListener)
    refreshUpdateRow()
    card(R.drawable.ic_reload, "Check update", updSub, stack(
        note("Look for a newer version of Vidro. If there is one you can download and install it here."),
        button("Check now", true) { AppUpdater.onRowClick(act) }
    ))

    val search = android.widget.EditText(this).apply {
        hint = "Search settings"
        textSize = 14f
        setTextColor(cText)
        setHintTextColor(cSub)
        setSingleLine(true)
        background = roundBg(cCard, 14f)
        setPadding(px(16), px(11), px(16), px(11))
        addTextChangedListener(object : android.text.TextWatcher {
            override fun afterTextChanged(s: android.text.Editable?) { query = s?.toString() ?: ""; renderTiles(false) }
            override fun beforeTextChanged(s: CharSequence?, st: Int, c: Int, a: Int) {}
            override fun onTextChanged(s: CharSequence?, st: Int, b: Int, c: Int) {}
        })
    }
    render(false)

    val body = LinearLayout(this).apply {
        orientation = LinearLayout.VERTICAL
        setPadding(px(14), px(10), px(14), px(14))
        addView(versionCard, LinearLayout.LayoutParams(-1, -2).apply { bottomMargin = px(14) })
        addView(search, LinearLayout.LayoutParams(-1, -2).apply { bottomMargin = px(16) })
        addView(section("My tools"), LinearLayout.LayoutParams(-1, -2))
        addView(gridBox, LinearLayout.LayoutParams(-1, -2))
        addView(emptyNote, LinearLayout.LayoutParams(-1, -2))
        addView(section("App"), LinearLayout.LayoutParams(-1, -2).apply { topMargin = px(6) })
        addView(cardsBox, LinearLayout.LayoutParams(-1, -2))
    }
    scroll = ScrollView(this).apply { isFillViewport = true; addView(body, FrameLayout.LayoutParams(-1, -2)) }

    val panel = LinearLayout(this).apply {
        orientation = LinearLayout.VERTICAL
        setBackgroundColor(cPanel)
        isClickable = true   // taps on the panel must not close it
        addView(header, LinearLayout.LayoutParams(-1, -2))
        addView(View(this@showSettingsDialog).apply { setBackgroundColor(cLine) },
            LinearLayout.LayoutParams(-1, 1))
        addView(scroll, LinearLayout.LayoutParams(-1, 0, 1f))
    }
    // dark area on the right; tapping it closes the panel
    val scrim = View(this).apply {
        setBackgroundColor(Color.parseColor("#99000000"))
        alpha = 0f
        setOnClickListener { closeAnimated() }
    }
    val root = FrameLayout(this).apply {
        addView(scrim, FrameLayout.LayoutParams(-1, -1))
        addView(panel, FrameLayout.LayoutParams(panelW, -1, Gravity.START))
    }
    var closing = false
    closeAnimated = {
        if (!closing) {
            closing = true
            scrim.animate().alpha(0f).setDuration(180).start()
            panel.animate().translationX(-panelW.toFloat()).setDuration(180)
                .withEndAction { if (!isFinishing && !isDestroyed) d.dismiss() }.start()
        }
    }

    // real-time countdown: updates every second while the panel is open
    val ticker = android.os.Handler(android.os.Looper.getMainLooper())
    val tick = object : Runnable {
        override fun run() { refreshKey(); ticker.postDelayed(this, 1000) }
    }
    d.setOnShowListener { ticker.postDelayed(tick, 1000) }
    d.setOnDismissListener { ticker.removeCallbacks(tick); AppUpdater.unlisten(updListener) }

    d.setContentView(root)
    d.window?.apply {
        setBackgroundDrawable(ColorDrawable(Color.TRANSPARENT))
        clearFlags(WindowManager.LayoutParams.FLAG_DIM_BEHIND)
        setLayout(WindowManager.LayoutParams.MATCH_PARENT, WindowManager.LayoutParams.MATCH_PARENT)
        setWindowAnimations(0)
        setSoftInputMode(WindowManager.LayoutParams.SOFT_INPUT_ADJUST_RESIZE or WindowManager.LayoutParams.SOFT_INPUT_STATE_ALWAYS_HIDDEN)
        statusBarColor = cPanel
        navigationBarColor = cPanel
        androidx.core.view.WindowCompat.getInsetsController(this, decorView).apply { isAppearanceLightStatusBars = true; isAppearanceLightNavigationBars = true }
    }
    panel.translationX = -panelW.toFloat()
    d.show()
    scrim.animate().alpha(1f).setDuration(220).start()
    panel.animate().translationX(0f).setDuration(220)
        .setInterpolator(DecelerateInterpolator()).start()
}
