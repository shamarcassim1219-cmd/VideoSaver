package com.shamar.videosaver

import android.content.Context
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import java.net.ConnectException
import java.net.NoRouteToHostException
import java.net.SocketTimeoutException
import java.net.UnknownHostException

/**
 * Turns any error into one short, plain message for the person.
 * Technical details (exception names, HTTP codes, yt-dlp output) are never shown.
 */
object Err {
    const val TRY = "Please try again in a moment."
    const val NO_NET = "No internet connection. Turn on mobile data or Wi-Fi."
    const val SERVER = "Server error. $TRY"
    const val APP = "App error. $TRY"

    fun online(c: Context): Boolean = try {
        val cm = c.getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager
        cm.getNetworkCapabilities(cm.activeNetwork)?.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET) == true
    } catch (e: Exception) { true }

    private fun isNet(e: Throwable?): Boolean {
        var x = e
        var n = 0
        while (x != null && n++ < 6) {
            if (x is UnknownHostException || x is ConnectException || x is SocketTimeoutException || x is NoRouteToHostException) return true
            val m = x.message?.lowercase() ?: ""
            if (m.contains("unable to resolve host") || m.contains("failed to connect") || m.contains("timed out") ||
                m.contains("network is unreachable") || m.contains("connection reset") || m.contains("name resolution") ||
                m.contains("no address associated")) return true
            x = x.cause
        }
        return false
    }

    private fun isServer(e: Throwable?): Boolean {
        var x = e
        var n = 0
        while (x != null && n++ < 6) {
            val m = x.message?.lowercase() ?: ""
            if (Regex("http( error)? ?[45]\\d\\d").containsMatchIn(m) || m.contains("server") || m.contains("forbidden") ||
                m.contains("not found") || m.contains("unavailable") || m.startsWith("error:") || m.contains("youtube-dl") ||
                m.contains("yt-dlp") || m.contains("unsupported url") || m.contains("unable to extract")) return true
            x = x.cause
        }
        return false
    }

    fun text(c: Context?, e: Throwable?): String = when {
        (c != null && !online(c)) || isNet(e) -> NO_NET
        isServer(e) -> SERVER
        else -> APP
    }
}
