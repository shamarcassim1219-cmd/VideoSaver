package com.shamar.videosaver

import android.app.Activity
import android.widget.Toast

/** Music is switched off for now. Set OFF = false to turn the Music screens and player back on. */
object MusicGate {
    const val OFF = true

    /** Call at the top of a Music screen's onCreate: closes the screen and returns true while Music is off. */
    fun block(a: Activity): Boolean {
        if (!OFF) return false
        Toast.makeText(a, "Music is coming soon", Toast.LENGTH_SHORT).show()
        a.finish()
        return true
    }
}
