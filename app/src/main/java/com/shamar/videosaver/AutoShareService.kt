package com.shamar.videosaver

import android.accessibilityservice.AccessibilityService
import android.os.Handler
import android.os.Looper
import android.view.accessibility.AccessibilityEvent
import android.view.accessibility.AccessibilityNodeInfo

/**
 * Optional helper for the floating button: while a video plays in TikTok / Instagram / Facebook it taps that app's
 * own Share button and then "Copy link", so the person does not have to. Only acts when the floating button is tapped.
 */
class AutoShareService : AccessibilityService() {
    companion object {
        var inst: AutoShareService? = null
            private set
    }

    private val h = Handler(Looper.getMainLooper())

    override fun onServiceConnected() { inst = this }
    override fun onDestroy() { inst = null; super.onDestroy() }
    override fun onAccessibilityEvent(e: AccessibilityEvent?) {}
    override fun onInterrupt() {}

    private fun label(n: AccessibilityNodeInfo) = ((n.contentDescription ?: n.text)?.toString() ?: "").trim().lowercase()

    private fun findAll(root: AccessibilityNodeInfo?, test: (AccessibilityNodeInfo) -> Boolean): List<AccessibilityNodeInfo> {
        val out = ArrayList<AccessibilityNodeInfo>()
        if (root == null) return out
        val q = ArrayDeque<AccessibilityNodeInfo>()
        q.add(root)
        var seen = 0
        while (q.isNotEmpty() && seen < 3000) {
            val n = q.removeFirst(); seen++
            if (n.isVisibleToUser && test(n)) out.add(n)
            for (i in 0 until n.childCount) n.getChild(i)?.let { q.add(it) }
        }
        return out
    }

    private fun click(n: AccessibilityNodeInfo): Boolean {
        var c: AccessibilityNodeInfo? = n
        var up = 0
        while (c != null && !c.isClickable && up < 4) { c = c.parent; up++ }
        return c?.performAction(AccessibilityNodeInfo.ACTION_CLICK) == true
    }

    private fun isShare(n: AccessibilityNodeInfo): Boolean {
        val l = label(n)
        return l == "share" || l.startsWith("share ") || l.startsWith("share,") || l.startsWith("share video") ||
            l == "send" || l == "send post" || l.startsWith("share this")
    }

    private fun isCopy(n: AccessibilityNodeInfo): Boolean {
        val l = label(n)
        return l == "copy link" || l.startsWith("copy link") || l == "copy" || l == "link copy"
    }

    /** Taps Share, waits for the share sheet, taps Copy link. [done] gets true when Copy link was tapped. */
    fun grab(done: (Boolean) -> Unit) {
        val root = rootInActiveWindow
        if (root == null || root.packageName == packageName) { done(false); return }
        // the Share button of the video that fills the screen: the lowest one on the right side
        val shares = findAll(root) { isShare(it) }
        val share = shares.maxByOrNull { val r = android.graphics.Rect(); it.getBoundsInScreen(r); r.top }
        if (share == null || !click(share)) { done(false); return }
        var tries = 0
        fun look() {
            val copy = findAll(rootInActiveWindow) { isCopy(it) }.firstOrNull()
            if (copy != null) {
                val ok = click(copy)
                h.postDelayed({ done(ok) }, 450)
            } else if (++tries < 10) {
                h.postDelayed({ look() }, 250)
            } else {
                performGlobalAction(GLOBAL_ACTION_BACK)
                done(false)
            }
        }
        h.postDelayed({ look() }, 450)
    }
}
