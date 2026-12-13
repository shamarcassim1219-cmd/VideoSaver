package com.shamar.videosaver

import android.content.Context
import android.content.Intent
import android.graphics.Color
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.text.format.DateUtils
import android.view.Gravity
import android.view.View
import android.widget.FrameLayout
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.ProgressBar
import android.widget.ScrollView
import android.widget.TextView
import androidx.appcompat.app.AppCompatActivity
import kotlin.concurrent.thread

/**
 * Settings → Bots → WhatsApp Bot → Chats.
 * Shows the chats of the WhatsApp the OWNER linked to their own bot (verified by their own number + token),
 * so each person sees only their own account's chats. Read-only list here; tap a chat to read / reply.
 */
class ChatsActivity : AppCompatActivity() {
    private val cBg = Color.parseColor("#000000")
    private val cCard = Color.parseColor("#1C1C1E")
    private val cText = Color.parseColor("#FFFFFF")
    private val cSub = Color.parseColor("#8E8E93")
    private val cWa = Color.parseColor("#25D366")
    private val cLine = Color.parseColor("#2C2C2E")

    private lateinit var list: LinearLayout
    private lateinit var spinner: ProgressBar
    private lateinit var empty: TextView
    private val h = Handler(Looper.getMainLooper())
    private val dp get() = resources.displayMetrics.density
    private fun px(v: Int) = (v * dp).toInt()
    private var loading = false
    private val lockedMode get() = intent.getBooleanExtra("locked", false)
    private var unlocked = false
    private var lockedCount = 0
    private var tab = "all"                       // all / unread / favs / groups
    private var lastChats: org.json.JSONArray? = null
    private var lastErr: String? = null
    private val tabViews = HashMap<String, TextView>()
    private fun favs(): MutableSet<String> = HashSet(getSharedPreferences("vidro_chat_favs", MODE_PRIVATE).getStringSet("jids", emptySet()) ?: emptySet())
    private fun setFav(jid: String, on: Boolean) {
        val f = favs(); if (on) f.add(jid) else f.remove(jid)
        getSharedPreferences("vidro_chat_favs", MODE_PRIVATE).edit().putStringSet("jids", f).apply()
    }

    override fun onCreate(s: Bundle?) {
        super.onCreate(s)
        val root = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL; setBackgroundColor(cBg) }

        // header
        root.addView(LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(px(8), px(12), px(14), px(12))
            addView(ImageView(this@ChatsActivity).apply {
                setImageResource(R.drawable.ic_back); setColorFilter(cText)
                setPadding(px(8), px(8), px(8), px(8))
                setOnClickListener { finish() }
            }, LinearLayout.LayoutParams(px(40), px(40)))
            addView(TextView(this@ChatsActivity).apply {
                text = if (lockedMode) "Locked chats" else "Chats"; textSize = 20f; setTextColor(cText); setTypeface(typeface, Typeface.BOLD)
                setPadding(px(6), 0, 0, 0)
            }, LinearLayout.LayoutParams(0, -2, 1f))
            if (!lockedMode) addView(TextView(this@ChatsActivity).apply {
                text = "Export all"; textSize = 13f; setTextColor(cWa); setTypeface(typeface, Typeface.BOLD)
                setPadding(px(10), px(8), px(10), px(8))
                setOnClickListener { exportAll() }
            }, LinearLayout.LayoutParams(-2, -2))
            addView(ImageView(this@ChatsActivity).apply {
                setImageResource(R.drawable.ic_reload); setColorFilter(cWa)
                setPadding(px(8), px(8), px(8), px(8))
                setOnClickListener { load() }
            }, LinearLayout.LayoutParams(px(40), px(40)))
        })
        if (!lockedMode) root.addView(android.widget.HorizontalScrollView(this).apply {
            isHorizontalScrollBarEnabled = false
            addView(LinearLayout(this@ChatsActivity).apply {
                orientation = LinearLayout.HORIZONTAL
                setPadding(px(12), px(4), px(12), px(10))
                for ((k, label) in listOf("all" to "All", "unread" to "Unread", "favs" to "Favourites", "groups" to "Groups")) {
                    val t = TextView(this@ChatsActivity).apply {
                        text = label; textSize = 14f; setTypeface(typeface, Typeface.BOLD)
                        setPadding(px(16), px(7), px(16), px(7))
                        setOnClickListener { tab = k; paintTabs(); lastJson = ""; render(lastChats, lastErr) }
                    }
                    tabViews[k] = t
                    addView(t, LinearLayout.LayoutParams(-2, -2).apply { rightMargin = px(8) })
                }
            })
        })
        paintTabs()
        root.addView(View(this).apply { setBackgroundColor(cLine) }, LinearLayout.LayoutParams(-1, 1))

        spinner = ProgressBar(this).apply { visibility = View.GONE }
        empty = TextView(this).apply {
            text = "No chats yet.\nWhen someone messages your WhatsApp, it shows up here."
            textSize = 14f; setTextColor(cSub); gravity = Gravity.CENTER
            setPadding(px(30), px(60), px(30), px(30)); visibility = View.GONE
        }
        list = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }

        root.addView(spinner, LinearLayout.LayoutParams(-2, -2).apply { topMargin = px(40); gravity = Gravity.CENTER_HORIZONTAL })
        root.addView(ScrollView(this).apply {
            isFillViewport = true
            addView(LinearLayout(this@ChatsActivity).apply {
                orientation = LinearLayout.VERTICAL
                addView(empty); addView(list)
            }, FrameLayout.LayoutParams(-1, -2))
        }, LinearLayout.LayoutParams(-1, 0, 1f))

        setContentView(root)
        if (lockedMode) askUnlock()
    }

    private var exporting = false
    /** Every chat as its own text file inside one .zip, shared through the share sheet. */
    private fun exportAll() {
        if (exporting) return
        val chats = lastChats
        if (chats == null || chats.length() == 0) { android.widget.Toast.makeText(this, "No chats to export yet.", android.widget.Toast.LENGTH_SHORT).show(); return }
        exporting = true
        android.widget.Toast.makeText(this, "Preparing ${chats.length()} chats… this can take a minute.", android.widget.Toast.LENGTH_LONG).show()
        thread {
            try {
                val files = ArrayList<Pair<String, String>>()
                for (i in 0 until chats.length()) {
                    val c = chats.optJSONObject(i) ?: continue
                    val jid = c.optString("jid"); if (jid.isEmpty()) continue
                    val r = Bot.chat(this, jid, false, 800)
                    if (!r.ok) continue
                    val arr = r.json.optJSONArray("msgs") ?: continue
                    if (arr.length() == 0) continue
                    val name = r.json.optString("name").ifEmpty { c.optString("name").ifEmpty { jid.substringBefore('@') } }
                    files.add(name to ChatExport.text(name, arr, r.json.optBoolean("group")))
                }
                if (files.isEmpty()) { h.post { android.widget.Toast.makeText(this, "Nothing to export.", android.widget.Toast.LENGTH_LONG).show() } }
                else { val f = ChatExport.writeZip(this, files); h.post { ChatExport.share(this, f, "application/zip") } }
            } catch (e: Exception) {
                h.post { android.widget.Toast.makeText(this, "Export failed. Please try again.", android.widget.Toast.LENGTH_LONG).show() }
            } finally { exporting = false }
        }
    }

    private fun paintTabs() {
        for ((k, t) in tabViews) {
            val on = k == tab
            t.setTextColor(if (on) Color.parseColor("#04220F") else cSub)
            t.background = GradientDrawable().apply { cornerRadius = px(18).toFloat(); setColor(if (on) cWa else cCard) }
        }
    }

    // Locked chats open only after the phone's own lock (fingerprint / PIN / pattern)
    private fun askUnlock() {
        val km = getSystemService(KEYGUARD_SERVICE) as android.app.KeyguardManager
        @Suppress("DEPRECATION")
        val i = if (km.isDeviceSecure) km.createConfirmDeviceCredentialIntent("Locked chats", "Unlock to see your locked chats") else null
        if (i == null) { unlocked = true; load(); return }
        @Suppress("DEPRECATION")
        startActivityForResult(i, 77)
    }

    @Deprecated("unlock result")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: android.content.Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == 77) {
            if (resultCode == RESULT_OK) { unlocked = true; load() } else finish()
        }
    }

    override fun onResume() { super.onResume(); load(); h.postDelayed(tick, 8000) }
    override fun onPause() { super.onPause(); h.removeCallbacks(tick) }
    private val tick = object : Runnable { override fun run() { load(); h.postDelayed(this, 8000) } }

    private fun load() {
        if (lockedMode && !unlocked) return
        if (loading) return
        loading = true
        if (list.childCount == 0) spinner.visibility = View.VISIBLE
        thread {
            var err: String? = null
            var chats: org.json.JSONArray? = null
            try {
                val r = Bot.chats(this, lockedMode)
                if (r.ok) { chats = r.json.optJSONArray("chats"); lockedCount = r.json.optInt("lockedCount") } else err = r.message("Couldn't load chats")
            } catch (e: Exception) { err = "No connection" }
            h.post {
                loading = false
                spinner.visibility = View.GONE
                render(chats, err)
            }
        }
    }

    private var lastJson = ""
    private fun render(all: org.json.JSONArray?, err: String?) {
        lastChats = all; lastErr = err
        val favSet = favs()
        val chats = all?.let { src ->
            val out = org.json.JSONArray()
            for (i in 0 until src.length()) {
                val c = src.optJSONObject(i) ?: continue
                val keep = when (tab) {
                    "unread" -> c.optInt("unread") > 0
                    "favs" -> c.optString("jid") in favSet
                    "groups" -> c.optBoolean("group")
                    else -> true
                }
                if (keep) out.put(c.put("fav", c.optString("jid") in favSet))
            }
            out
        }
        val key = tab + (chats?.toString() ?: ("err:" + err))
        if (key == lastJson && list.childCount > 0) return   // nothing new: keep the list as it is (no blinking)
        lastJson = key
        list.removeAllViews()
        if (chats == null) {
            empty.visibility = View.VISIBLE
            empty.text = err ?: "Couldn't load chats"
            return
        }
        if (!lockedMode && lockedCount > 0 && tab == "all") {
            list.addView(LinearLayout(this).apply {
                orientation = LinearLayout.HORIZONTAL
                gravity = Gravity.CENTER_VERTICAL
                setPadding(px(14), px(14), px(14), px(14))
                addView(android.widget.ImageView(this@ChatsActivity).apply {
                    setImageResource(R.drawable.ic_lock); setColorFilter(cText)
                }, LinearLayout.LayoutParams(px(24), px(24)).apply { leftMargin = px(10); rightMargin = px(12) })
                addView(TextView(this@ChatsActivity).apply {
                    text = "Locked chats"; textSize = 16f; setTextColor(cText); setTypeface(typeface, Typeface.BOLD)
                    setPadding(px(12), 0, 0, 0)
                }, LinearLayout.LayoutParams(0, -2, 1f))
                addView(TextView(this@ChatsActivity).apply { text = "$lockedCount  ›"; textSize = 14f; setTextColor(cSub) })
                setOnClickListener { startActivity(Intent(this@ChatsActivity, ChatsActivity::class.java).putExtra("locked", true)) }
            })
            list.addView(View(this).apply { setBackgroundColor(cLine) }, LinearLayout.LayoutParams(-1, 1))
        }
        if (chats.length() == 0) {
            empty.visibility = View.VISIBLE
            empty.text = if (tab == "favs") "No favourites yet.\nPress and hold a chat → Add to favourites."
                else if (tab == "unread") "No unread chats"
                else if (tab == "groups") "No group chats yet."
                else if (lockedMode) "No locked chats.\nChats you lock in WhatsApp (press a chat → Lock chat) show up here."
                else "No chats yet.\nWhen someone messages your WhatsApp, it shows up here."
            return
        }
        empty.visibility = View.GONE
        for (i in 0 until chats.length()) {
            val c = chats.optJSONObject(i) ?: continue
            list.addView(chatRow(c, i < 80))
            if (i < chats.length() - 1)
                list.addView(View(this).apply { setBackgroundColor(cLine) }, LinearLayout.LayoutParams(-1, 1).apply { leftMargin = px(74) })
        }
    }

    private fun chatRow(c: org.json.JSONObject, loadAvatar: Boolean): View {
        val name = c.optString("name")
        val last = c.optString("last")
        val at = c.optLong("at")
        val unread = c.optInt("unread")
        val group = c.optBoolean("group")
        val jid = c.optString("jid")
        val fromMe = c.optBoolean("fromMe")
        val me = c.optBoolean("me")
        val pic = c.optString("pic")
        val fav = c.optBoolean("fav")
        return LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(px(14), px(12), px(14), px(12))
            isClickable = true; isFocusable = true
            // avatar: profile photo (when WhatsApp gives one), otherwise a circle with the first letter
            addView(FrameLayout(this@ChatsActivity).apply {
                background = GradientDrawable().apply { shape = GradientDrawable.OVAL; setColor(if (group) Color.parseColor("#3A3A3C") else if (me) Color.parseColor("#0A84FF") else cWa) }
                clipToOutline = true
                outlineProvider = android.view.ViewOutlineProvider.BACKGROUND
                addView(TextView(this@ChatsActivity).apply {
                    text = when { me -> ""; group -> "#"; else -> name.firstOrNull { it.isLetter() }?.uppercase() ?: "?" }
                    setTextColor(Color.WHITE); textSize = 18f; setTypeface(typeface, Typeface.BOLD); gravity = Gravity.CENTER
                }, FrameLayout.LayoutParams(-1, -1))
                if (loadAvatar && !group && !me && jid.endsWith("@s.whatsapp.net")) {
                    val iv = ImageView(this@ChatsActivity).apply { scaleType = ImageView.ScaleType.CENTER_CROP }
                    addView(iv, FrameLayout.LayoutParams(-1, -1))
                    Avatars.loadContact(this@ChatsActivity, jid, iv)
                }
            }, LinearLayout.LayoutParams(px(46), px(46)))
            addView(LinearLayout(this@ChatsActivity).apply {
                orientation = LinearLayout.VERTICAL
                setPadding(px(12), 0, px(8), 0)
                addView(TextView(this@ChatsActivity).apply {
                    text = if (fav) "$name" else name; textSize = 16f; setTextColor(cText)
                    if (unread > 0) setTypeface(typeface, Typeface.BOLD)
                    maxLines = 1; ellipsize = android.text.TextUtils.TruncateAt.END
                })
                addView(TextView(this@ChatsActivity).apply {
                    text = (if (fromMe) "You: " else "") + last
                    textSize = 13f; setTextColor(if (unread > 0) cText else cSub)
                    maxLines = 1; ellipsize = android.text.TextUtils.TruncateAt.END
                    setPadding(0, px(2), 0, 0)
                })
            }, LinearLayout.LayoutParams(0, -2, 1f))
            addView(LinearLayout(this@ChatsActivity).apply {
                orientation = LinearLayout.VERTICAL
                gravity = Gravity.END
                addView(TextView(this@ChatsActivity).apply {
                    text = if (at > 0) DateUtils.getRelativeTimeSpanString(at, System.currentTimeMillis(), DateUtils.MINUTE_IN_MILLIS).toString() else ""
                    textSize = 11f; setTextColor(if (unread > 0) cWa else cSub)
                })
                if (unread > 0) addView(TextView(this@ChatsActivity).apply {
                    text = if (unread > 99) "99+" else unread.toString()
                    setTextColor(Color.WHITE); textSize = 11f; setTypeface(typeface, Typeface.BOLD)
                    gravity = Gravity.CENTER
                    background = GradientDrawable().apply { shape = GradientDrawable.OVAL; setColor(cWa) }
                    val s = px(20); minWidth = s; minHeight = s
                    setPadding(px(6), px(2), px(6), px(2))
                }, LinearLayout.LayoutParams(-2, -2).apply { topMargin = px(4); gravity = Gravity.END })
            }, LinearLayout.LayoutParams(-2, -2))
            setOnLongClickListener {
                android.app.AlertDialog.Builder(this@ChatsActivity)
                    .setTitle(name)
                    .setItems(arrayOf(if (fav) "Remove from favourites" else "Add to favourites")) { _, _ ->
                        setFav(jid, !fav); lastJson = ""; render(lastChats, lastErr)
                    }.show()
                true
            }
            setOnClickListener {
                startActivity(Intent(this@ChatsActivity, ChatThreadActivity::class.java)
                    .putExtra("jid", jid).putExtra("name", name).putExtra("pic", pic))
            }
        }
    }
}

/** Small in-memory cache for WhatsApp profile photos. Images are requested only when a visible
 * contact row needs them; failed requests expire so a temporary network issue can be retried. */
object Avatars {
    private val cache = android.util.LruCache<String, android.graphics.Bitmap>(150)
    private val failedUntil = java.util.concurrent.ConcurrentHashMap<String, Long>()
    private val inFlight = java.util.Collections.newSetFromMap(java.util.concurrent.ConcurrentHashMap<String, Boolean>())
    private val pool = java.util.concurrent.Executors.newFixedThreadPool(3)
    private val main = Handler(Looper.getMainLooper())

    fun loadContact(context: Context, jid: String, into: ImageView) {
        val key = "contact:$jid"
        into.tag = key
        cache.get(key)?.let { into.setImageBitmap(it); return }
        if ((failedUntil[key] ?: 0L) > System.currentTimeMillis() || !inFlight.add(key)) return
        pool.execute {
            val bmp = try {
                val bytes = Bot.profilePhoto(context.applicationContext, jid) ?: throw java.io.IOException("no photo")
                val o = android.graphics.BitmapFactory.Options().apply { inJustDecodeBounds = true }
                android.graphics.BitmapFactory.decodeByteArray(bytes, 0, bytes.size, o)
                var sample = 1
                while (o.outWidth / (sample * 2) >= 160) sample *= 2
                android.graphics.BitmapFactory.decodeByteArray(bytes, 0, bytes.size,
                    android.graphics.BitmapFactory.Options().apply { inSampleSize = sample })
                    ?: throw java.io.IOException("bad image")
            } catch (_: Exception) { null } finally { inFlight.remove(key) }
            if (bmp == null) {
                failedUntil[key] = System.currentTimeMillis() + 60_000
                return@execute
            }
            failedUntil.remove(key)
            cache.put(key, bmp)
            main.post { if (into.tag == key) into.setImageBitmap(bmp) }
        }
    }

    /** Legacy URL loader retained for existing non-contact image URLs. */
    fun load(url: String, into: ImageView) {
        if (url.isEmpty()) return
        into.tag = url
        cache.get(url)?.let { into.setImageBitmap(it); return }
        if ((failedUntil[url] ?: 0L) > System.currentTimeMillis()) return
        pool.execute {
            val bmp = try {
                val conn = java.net.URL(url).openConnection() as java.net.HttpURLConnection
                conn.connectTimeout = 10_000; conn.readTimeout = 15_000
                val bytes = conn.inputStream.use { it.readBytes() }
                conn.disconnect()
                val o = android.graphics.BitmapFactory.Options().apply { inJustDecodeBounds = true }
                android.graphics.BitmapFactory.decodeByteArray(bytes, 0, bytes.size, o)
                var sample = 1
                while (o.outWidth / (sample * 2) >= 160) sample *= 2
                android.graphics.BitmapFactory.decodeByteArray(bytes, 0, bytes.size,
                    android.graphics.BitmapFactory.Options().apply { inSampleSize = sample })
            } catch (_: Exception) { null }
            if (bmp == null) { failedUntil[url] = System.currentTimeMillis() + 60_000; return@execute }
            failedUntil.remove(url)
            cache.put(url, bmp)
            main.post { if (into.tag == url) into.setImageBitmap(bmp) }
        }
    }
}
