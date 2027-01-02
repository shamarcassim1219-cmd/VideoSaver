package com.shamar.videosaver

import android.content.Context
import org.json.JSONArray
import org.json.JSONObject

/** What Game Mode keeps on the phone: the games, the settings, the macros of each game and the last games. Nothing of it is sent. */
object GameStore {
    fun prefs(c: Context) = c.getSharedPreferences("zgame", Context.MODE_PRIVATE)
    private fun arr(c: Context, k: String) = try { JSONArray(prefs(c).getString(k, "[]")) } catch (_: Exception) { JSONArray() }

    fun games(c: Context): List<String> = arr(c, "games").let { a -> (0 until a.length()).map { a.getString(it) } }
    fun add(c: Context, id: String) { if (id !in games(c)) prefs(c).edit().putString("games", JSONArray(games(c) + id).toString()).apply() }
    fun remove(c: Context, id: String) { prefs(c).edit().putString("games", JSONArray(games(c) - id).toString()).apply() }

    private val first = mapOf<String, Any>("stats" to true, "heat" to true, "heatAt" to 43, "rest" to 0, "cross" to false, "crossStyle" to 0, "crossColor" to 0, "crossSize" to 50, "crossX" to 0, "crossY" to 0, "zoom" to 2, "silence" to false, "quality" to 1, "ball" to 50)
    fun all(c: Context): Map<String, Any> = first.mapValues { (k, v) -> val p = prefs(c); when (v) { is Boolean -> p.getBoolean("s_$k", v); else -> p.getInt("s_$k", v as Int) } }
    fun bool(c: Context, k: String) = all(c)[k] == true
    fun int(c: Context, k: String) = (all(c)[k] as? Int) ?: 0
    fun set(c: Context, k: String, v: Any?) {
        val e = prefs(c).edit()
        when (first[k]) { is Boolean -> e.putBoolean("s_$k", v == true); is Int -> e.putInt("s_$k", (v as? Number)?.toInt() ?: return); else -> return }
        e.apply()
    }

    // ---- macros: {id, name, kind: macro | combo, game, on, x, y, again, gap, ev: [[ms, act, finger, x, y]]}; places are parts of the screen (0 to 1)
    fun macros(c: Context): List<JSONObject> = arr(c, "macros").let { a -> (0 until a.length()).map { a.getJSONObject(it) } }
    fun macros(c: Context, game: String) = macros(c).filter { it.optString("game") == game }
    private fun keep(c: Context, l: List<JSONObject>) = prefs(c).edit().putString("macros", JSONArray(l).toString()).apply()
    fun put(c: Context, m: JSONObject) { val l = macros(c).toMutableList(); val i = l.indexOfFirst { it.optString("id") == m.optString("id") }; if (i < 0) l.add(m) else l[i] = m; keep(c, l.takeLast(60)) }
    fun drop(c: Context, id: String) = keep(c, macros(c).filter { it.optString("id") != id })

    // ---- the last games ----
    fun sessions(c: Context) = arr(c, "sessions").toString()
    fun session(c: Context, s: JSONObject) { val a = arr(c, "sessions"); val l = (0 until a.length()).map { a.getJSONObject(it) } + s; prefs(c).edit().putString("sessions", JSONArray(l.takeLast(30)).toString()).apply() }

    // ---- changed on the phone for the game, and how it goes back (kept, so that it also goes back after a restart) ----
    private fun undos(c: Context) = try { JSONObject(prefs(c).getString("undo", "{}")!!) } catch (_: Exception) { JSONObject() }
    fun undo(c: Context) = undos(c).let { o -> o.keys().asSequence().toList().joinToString("; ") { o.getString(it) } }
    fun undo(c: Context, k: String, cmd: String?) { val o = undos(c); if (cmd == null) o.remove(k) else o.put(k, cmd); prefs(c).edit().putString("undo", o.toString()).commit() }
    fun undone(c: Context) { prefs(c).edit().remove("undo").commit() }
}
