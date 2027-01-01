package test.fakegame;
import android.app.Activity; import android.graphics.*; import android.os.Bundle; import android.util.Log; import android.view.*; import android.media.*;
/** Only for the test on an emulator: a picture that moves all the time, a tone, and every touch in the log. */
public class A extends Activity implements SurfaceHolder.Callback, Runnable {
  volatile boolean on; SurfaceHolder h; int n;
  protected void onCreate(Bundle b) { super.onCreate(b); SurfaceView v = new SurfaceView(this); v.getHolder().addCallback(this); setContentView(v);
    new Thread(() -> { int r = 44100; AudioTrack t = new AudioTrack.Builder().setAudioAttributes(new AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_GAME).build()).setAudioFormat(new AudioFormat.Builder().setSampleRate(r).setEncoding(AudioFormat.ENCODING_PCM_16BIT).setChannelMask(AudioFormat.CHANNEL_OUT_MONO).build()).build(); t.play(); short[] s = new short[4410]; long k = 0; while (true) { for (int i = 0; i < s.length; i++, k++) s[i] = (short) (9000 * Math.sin(k * 2 * Math.PI * 440 / r)); t.write(s, 0, s.length); } }).start(); }
  public boolean dispatchTouchEvent(MotionEvent e) { Log.i("FAKEGAME", "TOUCH " + e.getActionMasked() + " of " + e.getPointerCount() + " at " + Math.round(e.getX()) + " " + Math.round(e.getY())); return true; }
  public void surfaceCreated(SurfaceHolder x) { h = x; on = true; new Thread(this).start(); }
  public void surfaceChanged(SurfaceHolder x, int f, int w, int y) { Log.i("FAKEGAME", "SIZE " + w + " " + y); }
  public void surfaceDestroyed(SurfaceHolder x) { on = false; }
  public void run() { Paint p = new Paint(Paint.ANTI_ALIAS_FLAG); p.setTextSize(60); while (on) { Canvas c = h.lockCanvas(); if (c == null) continue; n++; c.drawColor(0xFF6B7B66); p.setColor(0xFF44503F); c.drawRect(0, c.getHeight() * .6f, c.getWidth(), c.getHeight(), p); p.setColor(0xFF223344); c.drawCircle((n * 9) % c.getWidth(), c.getHeight() * .5f, 50, p); p.setColor(Color.WHITE); c.drawText("" + n, c.getWidth() / 2f - 60, c.getHeight() / 2f + 20, p); h.unlockCanvasAndPost(c); try { Thread.sleep(4); } catch (Exception e) {} } }
}
