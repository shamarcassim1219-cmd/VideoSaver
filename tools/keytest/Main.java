package zane.keytest;
import android.app.Activity; import android.content.*; import android.content.pm.*; import android.os.*; import android.util.Log;
import java.security.MessageDigest;
/** The same questions the real app asks (sigHash and verify in UpdateDownloader.kt / MainActivity.kt). */
public class Main extends Activity {
  static String hex(Signature s) throws Exception { StringBuilder b = new StringBuilder(); for (byte x : MessageDigest.getInstance("SHA-256").digest(s.toByteArray())) b.append(String.format("%02x", x)); return b.toString(); }
  static String hash(PackageInfo i) throws Exception {
    if (i == null) return "";
    Signature[] s;
    if (Build.VERSION.SDK_INT >= 28) { SigningInfo g = i.signingInfo; s = g == null ? i.signatures : g.hasMultipleSigners() ? g.getApkContentsSigners() : g.getSigningCertificateHistory(); } else s = i.signatures;
    return s == null || s.length == 0 ? "" : hex(s[0]);
  }
  @Override protected void onCreate(Bundle b) {
    super.onCreate(b);
    try {
      int f = Build.VERSION.SDK_INT >= 28 ? PackageManager.GET_SIGNING_CERTIFICATES | PackageManager.GET_SIGNATURES : PackageManager.GET_SIGNATURES;
      SharedPreferences p = getSharedPreferences("d", 0); int n = p.getInt("n", 0) + 1; p.edit().putInt("n", n).commit();
      PackageInfo me = getPackageManager().getPackageInfo(getPackageName(), f); String mine = hash(me);
      StringBuilder o = new StringBuilder("RUN code=" + me.versionCode + " starts=" + n + " mine=" + mine);
      for (String a : new String[] {"next", "fake", "alone"}) { String h = hash(getPackageManager().getPackageArchiveInfo("/data/local/tmp/" + a + ".apk", f)); o.append(" " + a + "=" + (h.isEmpty() ? "unread" : h.equals(mine))); }
      Log.i("KEYTEST", o.toString());
    } catch (Throwable t) { Log.i("KEYTEST", "RUN error " + t); }
    finish();
  }
}
