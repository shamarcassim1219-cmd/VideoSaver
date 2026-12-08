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
    /** Bot server address (where whatsapp-bot-server is deployed), no slash at the end. */
    const val SERVER = "https://YOUR-BOT-SERVER.example.com"

    /** Must be the same as the APP_KEY environment variable on the server. */
    const val APP_KEY = "change-me"

    fun configured() = !SERVER.contains("YOUR-BOT-SERVER")

    class Resp(val code: Int, val json: JSONObject) {
        val ok get() = code in 200..299
        fun message(fallback: String) = json.optString("message").ifEmpty { fallback }
    }

    private fun prefs(c: Context) = c.getSharedPreferences("vidro_bot", Context.MODE_PRIVATE)
    fun number(c: Context) = prefs(c).getString("number", "") ?: ""
    fun token(c: Context) = prefs(c).getString("token", "") ?: ""
    fun linked(c: Context) = token(c).isNotEmpty() && number(c).isNotEmpty()
    fun save(c: Context, number: String, token: String) {
        prefs(c).edit().putString("number", number).putString("token", token).apply()
    }
    fun clear(c: Context) { prefs(c).edit().clear().apply() }

    private fun enc(s: String) = URLEncoder.encode(s, "UTF-8")

    /** Throws java.io.IOException when there is no connection or the server is down. */
    private fun call(method: String, path: String, body: JSONObject? = null): Resp {
        val conn = URL(SERVER + path).openConnection() as HttpURLConnection
        conn.requestMethod = method
        conn.connectTimeout = 15_000
        conn.readTimeout = 40_000   // /api/pair waits for WhatsApp to give the code
        conn.setRequestProperty("x-app-key", APP_KEY)
        conn.setRequestProperty("Accept", "application/json")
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

    private fun auth(c: Context) = JSONObject().put("number", number(c)).put("token", token(c))

    fun pair(c: Context, number: String): Resp {
        val body = JSONObject().put("number", number).put("device", android.os.Build.MODEL ?: "")
        // resend our token if this is the number we linked before, so the server lets us back in
        if (number == number(c)) body.put("token", token(c))
        return call("POST", "/api/pair", body)
    }

    fun status(c: Context) = call("GET", "/api/status?number=${enc(number(c))}&token=${enc(token(c))}")
    fun set(c: Context, key: String, value: Any) = call("POST", "/api/settings", auth(c).put("key", key).put("value", value))
    fun logout(c: Context) = call("POST", "/api/logout", auth(c))
    fun info() = call("GET", "/api/info")
}
