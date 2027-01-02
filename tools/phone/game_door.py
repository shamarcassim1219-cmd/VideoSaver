# Only in the test: says where every word of the tools is on the screen, so that the test can really tap it.
p='android/app/src/main/kotlin/com/shamar/videosaver/GameService.kt'; s=open(p).read()
a="    override fun onStartCommand(i: Intent?, f: Int, id: Int): Int {\n"
assert s.count(a)==1
s=s.replace(a,'''    private fun tell(v: View) {
        if (v.visibility != View.VISIBLE) return
        val o = IntArray(2); v.getLocationOnScreen(o); val w = (v as? TextView)?.text?.toString() ?: v.contentDescription?.toString() ?: (v as? GameBall)?.let { "ball:" + it.label } ?: (if (v === cross) "crossmark" else null)
        if (!w.isNullOrBlank()) android.util.Log.i("GAMEPOS", "$w|${o[0] + v.width / 2}|${o[1] + v.height / 2}")
        if (v is android.view.ViewGroup && v !is GameTile) for (n in 0 until v.childCount) tell(v.getChildAt(n))
    }
'''+a+'''        if (i?.action == "tell") { front(false); android.util.Log.i("GAMEPOS", "---"); for (v in places.keys) tell(v); return START_NOT_STICKY }
''')
assert s.count('FLAG_SECURE')==1; s=s.replace('WindowManager.LayoutParams.FLAG_SECURE','0')  # so that the magnifier is on the test's picture
open(p,'w').write(s)

p='android/app/src/main/AndroidManifest.xml'; s=open(p).read(); a='android:name=".GameService"\n            android:exported="false"'; assert s.count(a)==1
open(p,'w').write(s.replace(a,a.replace('false','true')))
