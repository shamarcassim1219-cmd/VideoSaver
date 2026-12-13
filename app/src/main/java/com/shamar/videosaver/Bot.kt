package com.shamar.videosaver

import android.content.Context
import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.URL
import java.net.URLEncoder

/**
 * Talks to the VIDRO-MD bot server (whatsapp-bot-server folder in this repo).
 * The bot itself runs on the server; the app only links a number, shows the pairing code and changes settings.
 * Call everything except the prefs helpers from a background thread.
 */
object Bot {
    /** Bot server address (where whatsapp-bot-server is deployed), no slash at the end.
     *  The server runs in Termux and is reached through the Cloudflare Tunnel "vidro-bot". */
    const val SERVER = "https://bot.handloom.online"

    /** Must be the same as the APP_KEY environment variable on the server. */
    const val APP_KEY = "ThinalishamarTSTEAM@2008/12/8"

    fun configured() = !SERVER.contains("YOUR-BOT-SERVER")

    class Resp(val code: Int, val json: JSONObject) {
        val ok get() = code in 200..299
        fun message(fallback: String): String {
            json.optString("message").takeIf { it.isNotBlank() }?.let { return it }
            return when (json.optString("error")) {
                "not_found" -> "This bot server is missing the required API. Update the running WhatsApp bot server and restart it."
                "not_running" -> "Your WhatsApp bot session is not running. Reconnect the bot and try again."
                "bad_token" -> "The bot login token was rejected. Reconnect the WhatsApp bot from Vidro."
                "tool_off" -> "This feature is disabled in the bot settings. Enable Chats / Deleted messages and try again."
                "not_connected" -> "Your linked WhatsApp is reconnecting. Try again after it is connected."
                else -> when (code) {
                    401 -> "The bot login was not accepted. Reconnect the WhatsApp bot from Vidro."
                    403 -> "This feature is disabled for this bot. Enable Chats in the bot settings."
                    404 -> "The running bot server does not have this API yet. Update its server.js and bot.js, then restart it."
                    409 -> "Your linked WhatsApp is reconnecting. Try again after it is connected."
                    in 500..599 -> "The WhatsApp bot server returned error $code. Please restart the bot server and try again."
                    else -> fallback
                }
            }
        }
    }

    private fun prefs(c: Context) = c.getSharedPreferences("vidro_bot", Context.MODE_PRIVATE)
    fun number(c: Context) = prefs(c).getString("number", "") ?: ""
    fun token(c: Context) = prefs(c).getString("token", "") ?: ""
    fun linked(c: Context) = token(c).isNotEmpty() && number(c).isNotEmpty()
    /** True only after WhatsApp really linked the bot (a code that was asked for but never used does not count). */
    fun confirmed(c: Context) = linked(c) && prefs(c).getBoolean("confirmed", false)
    fun setConfirmed(c: Context, v: Boolean) { prefs(c).edit().putBoolean("confirmed", v).apply() }

    /** Background check: when the bot was unlinked in WhatsApp (or the code was never used), forget it here too. */
    fun checkStillLinked(c: Context) {
        if (!linked(c)) return
        Thread {
            try {
                val r = status(c)
                val st = r.json.optString("status")
                if (r.code == 401 || st == "not_linked" || st == "logged_out" || st == "expired") clear(c)
                else if (st == "connected" || st == "reconnecting" || st == "offline" || st == "need_key") setConfirmed(c, true)
            } catch (e: Exception) { }
        }.start()
    }
    fun save(c: Context, number: String, token: String) {
        syncActive(c)   // keep the number that is active now before another one replaces it
        val p = prefs(c).edit().putString("number", number).putString("token", token)
        if (number != number(c)) p.putBoolean("confirmed", false)   // a new number is confirmed only after WhatsApp links it
        p.commit()
        syncActive(c)
    }

    /** Drops the ACTIVE number. When a second number is saved it becomes the active one. */
    fun clear(c: Context) {
        val cur = number(c)
        val rest = accounts(c).filter { it.number != cur }
        val agreed = agreed(c); val agreedAt = agreedAt(c)
        prefs(c).edit().clear().commit()
        writeAccounts(c, rest)
        val next = rest.firstOrNull { it.confirmed }
        if (next != null) {
            activate(c, next)
            if (agreed) prefs(c).edit().putBoolean("agreed", true).putLong("agreedAt", agreedAt).commit()
        }
        PlanReminder.cancel(c)
    }

    // ---------------- two numbers ----------------
    /** How many WhatsApp numbers one phone can have. The 2nd one needs a bot key. */
    const val MAX_NUMBERS = 2

    class Acct(val number: String, val token: String, val confirmed: Boolean)

    private fun accPrefs(c: Context) = c.getSharedPreferences("vidro_bot_accts", Context.MODE_PRIVATE)

    private fun readAccounts(c: Context): MutableList<Acct> {
        val out = ArrayList<Acct>()
        try {
            val a = org.json.JSONArray(accPrefs(c).getString("list", "[]"))
            for (i in 0 until a.length()) {
                val o = a.getJSONObject(i)
                out.add(Acct(o.optString("number"), o.optString("token"), o.optBoolean("confirmed")))
            }
        } catch (e: Exception) { }
        return out
    }

    private fun writeAccounts(c: Context, list: List<Acct>) {
        val a = org.json.JSONArray()
        list.forEach { a.put(JSONObject().put("number", it.number).put("token", it.token).put("confirmed", it.confirmed)) }
        accPrefs(c).edit().putString("list", a.toString()).commit()
    }

    /** Every saved number (the active one is always up to date in this list). */
    fun accounts(c: Context): List<Acct> {
        val list = readAccounts(c)
        if (linked(c)) {
            val cur = Acct(number(c), token(c), prefs(c).getBoolean("confirmed", false))
            val i = list.indexOfFirst { it.number == cur.number }
            if (i >= 0) list[i] = cur else list.add(cur)
        }
        return list
    }

    private fun syncActive(c: Context) { writeAccounts(c, accounts(c)) }

    private fun activate(c: Context, a: Acct) {
        prefs(c).edit().putString("number", a.number).putString("token", a.token).putBoolean("confirmed", a.confirmed).commit()
    }

    fun canAddNumber(c: Context) = accounts(c).size < MAX_NUMBERS

    /** Makes another saved (linked) number the active one. Everything else in the app then works on that number. */
    fun switchTo(c: Context, number: String): Boolean {
        syncActive(c)
        val t = accounts(c).firstOrNull { it.number == number && it.confirmed } ?: return false
        activate(c, t)
        PlanReminder.cancel(c)   // the plan reminder is set again from the new number's status
        return true
    }

    /** Numbers a bot key was already entered for, so a code that ran out does not ask for a second key. */
    fun isKeyed(c: Context, number: String) = accPrefs(c).getStringSet("keyed", emptySet())?.contains(number) == true
    fun markKeyed(c: Context, number: String) {
        val s = HashSet(accPrefs(c).getStringSet("keyed", emptySet()) ?: emptySet())
        s.add(number)
        accPrefs(c).edit().putStringSet("keyed", s).apply()
    }

    /** The user accepted the linking terms (shown once before linking). */
    fun agreed(c: Context) = prefs(c).getBoolean("agreed", false)
    fun setAgreed(c: Context) { prefs(c).edit().putBoolean("agreed", true).putLong("agreedAt", System.currentTimeMillis()).apply() }
    fun agreedAt(c: Context) = prefs(c).getLong("agreedAt", 0L)

    private fun enc(s: String) = URLEncoder.encode(s, "UTF-8")

    /** Throws java.io.IOException when there is no connection or the server is down. */
    private fun call(method: String, path: String, body: JSONObject? = null, headers: Map<String, String> = emptyMap()): Resp {
        val conn = URL(SERVER + path).openConnection() as HttpURLConnection
        conn.requestMethod = method
        conn.connectTimeout = 15_000
        conn.readTimeout = 40_000   // /api/pair waits for WhatsApp to give the code
        conn.setRequestProperty("x-app-key", APP_KEY)
        conn.setRequestProperty("Accept", "application/json")
        conn.setRequestProperty("Cache-Control", "no-cache, no-store")
        conn.setRequestProperty("Pragma", "no-cache")
        for ((k, v) in headers) conn.setRequestProperty(k, v)
        if (body != null) {
            conn.doOutput = true
            conn.setRequestProperty("Content-Type", "application/json")
            conn.outputStream.use { it.write(body.toString().toByteArray(Charsets.UTF_8)) }
        }
        val code = conn.responseCode
        val text = (if (code in 200..299) conn.inputStream else conn.errorStream)
            ?.bufferedReader()?.use { it.readText() } ?: ""
        conn.disconnect()
        val json = try { JSONObject(text) } catch (e: Exception) { JSONObject() }
        return Resp(code, json)
    }

    /** number + token go in headers (not in the URL, so they stay out of server logs). x-rot: this app can take a new token. */
    private fun hdr(c: Context) = mapOf("x-number" to number(c), "x-token" to token(c), "x-rot" to "1")
    private fun tgHdr(c: Context) = mapOf("x-id" to tgId(c), "x-token" to tgToken(c))

    private fun auth(c: Context) = JSONObject().put("number", number(c)).put("token", token(c))

    fun pair(c: Context, number: String): Resp {
        val body = JSONObject().put("number", number).put("device", android.os.Build.MODEL ?: "").put("did", License.deviceId(c))
            .put("agreed", agreed(c)).put("agreedAt", agreedAt(c))
        // resend our token if this is the number we linked before, so the server lets us back in
        if (number == number(c)) body.put("token", token(c))
        return call("POST", "/api/pair", body)
    }

    /** Free day: tell the server the ads start / finished (it measures the time). */
    fun trialStart(c: Context, number: String) = call("POST", "/api/trial/start", JSONObject().put("number", number).put("did", License.deviceId(c)))
    fun trialClaim(c: Context, number: String, ads: Int) = call("POST", "/api/trial/claim", JSONObject().put("number", number).put("did", License.deviceId(c)).put("ads", ads))

    /** Busy mode, auto replies and scheduled messages. */
    fun tools(c: Context) = call("GET", "/api/tools", null, hdr(c))
    fun setTools(c: Context, busy: Boolean, busyText: String, busyForward: Boolean, replies: org.json.JSONArray, busyWindow: org.json.JSONObject?) =
        call("POST", "/api/tools", auth(c).put("busy", busy).put("busyText", busyText).put("busyForward", busyForward).put("replies", replies).put("busyWindow", busyWindow ?: org.json.JSONObject.NULL))
    fun schedule(c: Context, to: String, text: String, at: Long) =
        call("POST", "/api/schedule", auth(c).put("to", to).put("text", text).put("at", at))
    fun unschedule(c: Context, id: String) = call("POST", "/api/schedule", auth(c).put("delete", id))

    /** Plans with prices (set in the admin panel). */
    fun offers() = call("GET", "/api/offers")

    /** Adds a paid bot key's days to this number. */
    fun redeem(number: String, key: String) = call("POST", "/api/redeem", JSONObject().put("number", number).put("key", key))

    /** Chats (A): the owner's OWN linked WhatsApp, shown only to the owner. */
    fun chats(c: Context, locked: Boolean = false) = call("GET", "/api/chats" + (if (locked) "?locked=1" else ""), null, hdr(c))
    /** A photo / voice / video / sticker from a chat, as bytes (null when it is gone). Background thread only. */
    fun media(c: Context, id: String): ByteArray? {
        val conn = URL("$SERVER/api/media?id=${enc(id)}").openConnection() as HttpURLConnection
        for ((k, v) in hdr(c)) conn.setRequestProperty(k, v)
        conn.connectTimeout = 15_000
        conn.readTimeout = 90_000
        conn.setRequestProperty("x-app-key", APP_KEY)
        return try {
            if (conn.responseCode != 200) null else conn.inputStream.use { it.readBytes() }
        } finally { conn.disconnect() }
    }
    /** Profile photo bytes from the bot server; never writes them to public storage. */
    fun profilePhoto(c: Context, jid: String): ByteArray? {
        val conn = URL("$SERVER/api/profile/photo?jid=${enc(jid)}").openConnection() as HttpURLConnection
        for ((k, v) in hdr(c)) conn.setRequestProperty(k, v)
        conn.setRequestProperty("x-app-key", APP_KEY)
        conn.setRequestProperty("Accept", "image/*")
        conn.connectTimeout = 15_000
        conn.readTimeout = 30_000
        return try {
            if (conn.responseCode !in 200..299 || !(conn.contentType ?: "").startsWith("image/")) null
            else conn.inputStream.use { it.readBytes().takeIf { bytes -> bytes.isNotEmpty() && bytes.size <= 8 * 1024 * 1024 } }
        } finally { conn.disconnect() }
    }

    /** Blocked contacts of the owner's own WhatsApp; [unblock] = jid to unblock first. */
    fun blocked(c: Context) = call("GET", "/api/blocked", null, hdr(c))
    fun unblock(c: Context, jid: String) = call("POST", "/api/blocked", auth(c).put("unblock", jid))
    /** Call log and statuses seen by the bot (Calls / Statuses screens). */
    fun calls(c: Context) = call("GET", "/api/calls", null, hdr(c))
    /** Daily ('day') or weekly ('week') summary for the Reports screen. */
    fun report(c: Context, period: String) = call("GET", "/api/report?period=" + enc(period), null, hdr(c))
    fun statuses(c: Context) = call("GET", "/api/statuses", null, hdr(c))
    /** View-once photos / videos / voices the bot kept (View once screen). */
    fun viewOnce(c: Context) = call("GET", "/api/viewonce", null, hdr(c))
    fun viewOnceDelete(c: Context, id: String) = call("POST", "/api/viewonce/delete", auth(c).put("id", id))
    fun language(c: Context) = call("POST", "/api/language", auth(c))
    fun setLanguage(c: Context, lang: String) = call("POST", "/api/language", auth(c).put("lang", lang))
    /** Contacts who never see this account as online, even while Track online/offline is on.
     *  Carried on the existing /api/presence/mode route (not a new path). A timestamp is added to every
     *  call (GET and POST) so no edge/CDN cache ever serves a stale response for this URL. */
    fun hiddenOnline(c: Context) = call("GET", "/api/presence/mode?t=" + System.currentTimeMillis(), null, hdr(c))
    fun hideOnlineAdd(c: Context, jid: String) = call("POST", "/api/presence/mode?t=" + System.currentTimeMillis(), auth(c).put("hide", jid))
    fun hideOnlineRemove(c: Context, jid: String) = call("POST", "/api/presence/mode?t=" + System.currentTimeMillis(), auth(c).put("unhide", jid))
    /** Presence history from the linked WhatsApp account; only status updates WhatsApp shares are returned. */
    fun presence(c: Context) = call("GET", "/api/presence?t=" + System.currentTimeMillis(), null, hdr(c))
    fun presenceMode(c: Context, on: Boolean) = call("POST", "/api/presence/mode", auth(c).put("online", on), hdr(c))
    /** "X online ආවා" alerts. Carried on the existing /api/presence/mode route. */
    fun onlineAlert(c: Context, jid: String, on: Boolean) =
        call("POST", "/api/presence/mode", auth(c).put(if (on) "alertAdd" else "alertRemove", jid), hdr(c))
    fun onlineAlertConfig(c: Context, mode: String? = null, token: String? = null) =
        call("POST", "/api/presence/mode", auth(c).apply { mode?.let { put("alertMode", it) }; token?.let { put("alertToken", it) } }, hdr(c))
    /** Favorite chats: add by jid / by typed number (with an optional time window in minutes of the day), change the window, clear history. */
    private fun win(o: JSONObject, from: Int?, to: Int?): JSONObject { if (from != null && to != null) o.put("from", from).put("to", to); return o }
    fun favAddJid(c: Context, jid: String, from: Int?, to: Int?) = call("POST", "/api/presence/mode", win(auth(c).put("alertAdd", jid), from, to), hdr(c))
    fun favAddNumber(c: Context, number: String, from: Int?, to: Int?) = call("POST", "/api/presence/mode", win(auth(c).put("favNumber", number), from, to), hdr(c))
    fun favWindow(c: Context, jid: String, from: Int?, to: Int?) = call("POST", "/api/presence/mode", win(auth(c).put("favWindow", jid), from, to), hdr(c))
    fun favKinds(c: Context, status: Boolean, profile: Boolean) =
        call("POST", "/api/presence/mode", auth(c).put("alertKinds", JSONObject().put("status", status).put("profile", profile)), hdr(c))
    fun favClearHistory(c: Context) = call("POST", "/api/presence/mode", auth(c).put("favClearHistory", true), hdr(c))
    fun watchPresence(c: Context, jid: String) = call("POST", "/api/presence", auth(c).put("jid", jid), hdr(c))
    /** One contact: full size photo, about text and last seen / online. */
    fun profile(c: Context, jid: String) = call("GET", "/api/profile?jid=" + enc(jid), null, hdr(c))
    /** Deleted messages the bot caught. */
    fun deleted(c: Context) = call("GET", "/api/deleted", null, hdr(c))
    /** Explicitly named accessors used by the contact/deleted-message screens. */
    fun loadDeletedMessages(c: Context): Resp = call("GET", "/api/deleted", null, hdr(c))
    fun loadContactProfile(c: Context, jid: String): Resp =
        call("GET", "/api/profile?jid=" + enc(jid), null, hdr(c))
    fun chat(c: Context, jid: String, read: Boolean = false, limit: Int = 200) =
        call("POST", "/api/chat", auth(c).put("jid", jid).put("read", read).put("limit", limit))
    /** Switches typing / recording / edit alerts on or off for one chat. The answer is the chat itself (field "watch"). */
    fun chatWatch(c: Context, jid: String, on: Boolean) =
        call("POST", "/api/chat", auth(c).put("jid", jid).put("watch", on).put("limit", 20))
    /** Asks the owner's phone for 50 older messages of this chat (they show up a few seconds later). */
    fun chatOlder(c: Context, jid: String) = call("POST", "/api/chat/older", auth(c).put("jid", jid))
    /** Photo (kind "image", JPEG bytes) or voice note (kind "audio", any recorded format) sent from the chat screen. */
    fun sendChatMedia(c: Context, jid: String, kind: String, data: ByteArray, caption: String, secs: Int) =
        call("POST", "/api/chat/send-media", auth(c).put("jid", jid).put("kind", kind)
            .put("data", android.util.Base64.encodeToString(data, android.util.Base64.NO_WRAP)).put("caption", caption).put("secs", secs))
    fun sendChat(c: Context, jid: String, text: String) =
        call("POST", "/api/chat/send", auth(c).put("jid", jid).put("text", text))

    /** Meme sticker: webp sticker (+ voice) sent by the bot to your own chat, or to [to] when given. */
    fun meme(c: Context, stickerB64: String, audioB64: String?, to: String) =
        call("POST", "/api/meme", auth(c).put("sticker", stickerB64).put("audio", audioB64 ?: JSONObject.NULL).put("to", to))

    fun status(c: Context): Resp {
        val r = call("GET", "/api/status?t=" + System.currentTimeMillis(), null, hdr(c))
        // the server renews the token every 30 days: keep the new one at once
        val nt = r.json.optString("newToken")
        if (r.ok && nt.isNotEmpty()) prefs(c).edit().putString("token", nt).apply()
        // 1 hour before the free day / bot key ends the phone shows a notification (set here from the plan time)
        if (r.ok) PlanReminder.sync(c, r.json.optJSONObject("plan"))
        return r
    }
    fun set(c: Context, key: String, value: Any) = call("POST", "/api/settings", auth(c).put("key", key).put("value", value))
    fun logout(c: Context) = call("POST", "/api/logout", auth(c))
    fun info() = call("GET", "/api/info")

    // ---------------- Telegram bot ----------------
    private fun tgPrefs(c: Context) = c.getSharedPreferences("vidro_tg_bot", Context.MODE_PRIVATE)
    fun tgId(c: Context) = tgPrefs(c).getString("id", "") ?: ""
    fun tgToken(c: Context) = tgPrefs(c).getString("token", "") ?: ""
    fun tgUsername(c: Context) = tgPrefs(c).getString("username", "") ?: ""
    fun tgLinked(c: Context) = tgId(c).isNotEmpty() && tgToken(c).isNotEmpty()
    fun tgSave(c: Context, id: String, token: String, username: String) {
        tgPrefs(c).edit().putString("id", id).putString("token", token).putString("username", username).apply()
    }
    fun tgClear(c: Context) { tgPrefs(c).edit().clear().apply() }
    private fun tgAuth(c: Context) = JSONObject().put("id", tgId(c)).put("token", tgToken(c))

    fun tgLink(botToken: String) = call("POST", "/api/tg/link", JSONObject().put("botToken", botToken))
    fun tgStatus(c: Context) = call("GET", "/api/tg/status?t=" + System.currentTimeMillis(), null, tgHdr(c))
    fun tgSet(c: Context, key: String, value: Boolean) = call("POST", "/api/tg/settings", tgAuth(c).put("key", key).put("value", value))
    fun tgLogout(c: Context) = call("POST", "/api/tg/logout", tgAuth(c))
    fun tgTexts(c: Context, welcome: String, rules: String) = call("POST", "/api/tg/texts", tgAuth(c).put("welcome", welcome).put("rules", rules))
    fun tgBroadcast(c: Context, text: String, target: String) = call("POST", "/api/tg/broadcast", tgAuth(c).put("text", text).put("target", target))
}
