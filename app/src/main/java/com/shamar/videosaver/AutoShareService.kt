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
    private var busy = false
    private var lastAuto = 0L

    /** The person tapped "Copy link" in TikTok / Facebook / Instagram...: the link is downloaded in the background. */
    override fun onAccessibilityEvent(e: AccessibilityEvent?) {
        try {
            if (e == null || e.eventType != AccessibilityEvent.TYPE_VIEW_CLICKED || busy) return
            val pkg = e.packageName?.toString() ?: return
            if (pkg == packageName || pkg.startsWith("com.android.systemui") || pkg.contains("inputmethod")) return
            val t = (e.text.joinToString(" ") + " " + (e.contentDescription ?: "") + " " + (e.source?.let { label(it) } ?: "")).lowercase()
            if (!t.contains("copy link") && !t.contains("copy url") && !t.trim().equals("copy")) return
            if (!getSharedPreferences("vidro", MODE_PRIVATE).getBoolean("auto_copy_dl", true)) return
            val now = System.currentTimeMillis()
            if (now - lastAuto < 3000) return
            lastAuto = now
            h.postDelayed({ try { readClip() } catch (x: Throwable) { } }, 250)
            // Close the leftover share sheet so the person lands back on the post. Some apps (TikTok) leave the sheet
            // open, newer versions close it themselves; Back is pressed only when the sheet is STILL there after the
            // closing animation (checked twice), so Back never takes the person out of the post.
            h.postDelayed({ backIfSheetStays(pkg) }, 700)
        } catch (x: Throwable) { }
    }

    /** Presses Back once, only when this app's share sheet (its Copy link button) is still on screen two checks in a row. */
    private fun backIfSheetStays(pkg: String) {
        try {
            if (!sheetOpen(pkg)) return
            h.postDelayed({
                try { if (sheetOpen(pkg)) performGlobalAction(GLOBAL_ACTION_BACK) } catch (x: Throwable) { }
            }, 250)
        } catch (x: Throwable) { }
    }

    /** The share sheet of [pkg] is still on screen. When unsure (an error) the answer is no, so Back is not pressed. */
    private fun sheetOpen(pkg: String): Boolean = try {
        if (foreground() != pkg) false
        else (listOfNotNull(rootInActiveWindow) + windows.mapNotNull { it.root })
            .filter { it.packageName?.toString() == pkg }
            .any { r -> findAll(r) { isCopy(it) }.isNotEmpty() }
    } catch (e: Throwable) { false }

    private fun readClip() {
        BubbleService.inst?.let { it.copiedInOtherApp(); return }
        try { startActivity(android.content.Intent(this, BubbleClipActivity::class.java).putExtra("auto_best", true).putExtra("quiet", true)
            .addFlags(android.content.Intent.FLAG_ACTIVITY_NEW_TASK or android.content.Intent.FLAG_ACTIVITY_NO_ANIMATION)) } catch (x: Throwable) { }
    }
    override fun onInterrupt() {}
    override fun onUnbind(intent: android.content.Intent?): Boolean { inst = null; return super.onUnbind(intent) }

    private fun label(n: AccessibilityNodeInfo) = ((n.contentDescription ?: n.text)?.toString() ?: "").trim().lowercase()

    private fun findAll(root: AccessibilityNodeInfo?, test: (AccessibilityNodeInfo) -> Boolean): List<AccessibilityNodeInfo> {
        val out = ArrayList<AccessibilityNodeInfo>()
        if (root == null) return out
        val q = ArrayDeque<AccessibilityNodeInfo>()
        q.add(root)
        var seen = 0
        while (q.isNotEmpty() && seen < 1200) {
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
        if (l.isEmpty() || l.length > 60) return false
        return l == "share" || l.startsWith("share") || l == "send" || l == "send post" ||
            (l.contains("share") && (l.contains("button") || l.contains("reel") || l.contains("video")))
    }

    private fun isCopy(n: AccessibilityNodeInfo): Boolean {
        val l = label(n)
        return l.contains("copy link") || l == "copy" || l == "link copy" || l.contains("copy url")
    }

    /** The app on screen right now (package name). */
    fun foreground(): String? = try { rootInActiveWindow?.packageName?.toString() } catch (e: Exception) { null }

    private fun usable(n: AccessibilityNodeInfo): Boolean {
        val p = n.packageName?.toString() ?: return false
        return p != packageName && !p.startsWith("com.android.systemui") && !p.contains("inputmethod")
    }

    /** Taps Share, waits for the share sheet, taps Copy link. [done] gets true when Copy link was tapped. */
    fun grab(done0: (Boolean) -> Unit) {
        busy = true
        val done: (Boolean) -> Unit = { ok -> h.postDelayed({ busy = false }, 3500); try { done0(ok) } catch (x: Throwable) { } }
        try {
            val roots = (listOfNotNull(rootInActiveWindow) + windows.mapNotNull { it.root }).filter { usable(it) }
            if (roots.isEmpty()) { done(false); return }
            // the Share button of the video that fills the screen: the lowest one on the right side
            val shares = roots.flatMap { r -> findAll(r) { isShare(it) } }
            val share = shares.maxByOrNull { val r = android.graphics.Rect(); it.getBoundsInScreen(r); r.top }
            if (share == null || !click(share)) { done(false); return }
            var tries = 0
            fun look() {
                try {
                    val copy = (listOfNotNull(rootInActiveWindow) + windows.mapNotNull { it.root }).filter { usable(it) }
                        .flatMap { r -> findAll(r) { isCopy(it) } }.firstOrNull()
                    if (copy != null) {
                        val pkg = copy.packageName?.toString() ?: ""
                        val ok = click(copy)
                        // close the share sheet so the person goes straight back to the video, but only if it stays open
                        if (ok && pkg.isNotEmpty()) h.postDelayed({ backIfSheetStays(pkg) }, 700)
                        h.postDelayed({ done(ok) }, 400)
                    } else if (++tries < 12) {
                        // the share sheet may hold Copy link further along a row: move the rows on
                        if (tries % 3 == 0) findAll(rootInActiveWindow) { it.isScrollable }.forEach {
                            it.performAction(AccessibilityNodeInfo.ACTION_SCROLL_FORWARD)
                        }
                        h.postDelayed({ look() }, 180)
                    } else {
                        // no Copy link found: nothing is pressed, so the person is never thrown out of the app
                        done(false)
                    }
                } catch (x: Throwable) { done(false) }
            }
            h.postDelayed({ look() }, 250)
        } catch (x: Throwable) { done(false) }
    }
}
