package com.shamar.videosaver;

import com.jcraft.jzlib.Deflater;
import com.jcraft.jzlib.JZlib;
import java.io.BufferedInputStream;
import java.io.BufferedOutputStream;
import java.io.DataInputStream;
import java.io.File;
import java.io.FileInputStream;
import java.io.FileOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.io.RandomAccessFile;
import java.security.MessageDigest;
import java.util.Arrays;
import java.util.zip.Inflater;
import java.util.zip.InflaterInputStream;

/**
 * A small update: the new APK is made from the one that is installed and a file with only what changed (tools/ci/delta/make.py).
 * The result is the released APK, byte for byte (its SHA-256 is in the file), so its signature is the real one.
 * The same code runs on the phone and on the build machine, and the packer (JZlib) gives the same bytes everywhere.
 *
 *   "ZDL1", SHA-256 of the old APK, SHA-256 of the new one, its length, then packed:
 *   1 = take bytes of the old APK as they are | 2 = new bytes | 3 = one packed file inside the APK that changed (bsdiff) | 0 = end
 */
public final class Delta {
    private static final int BIG = 200_000_000;

    private Delta() { }

    /** Packs like the APK's own files are packed (tools/ci/delta/Repack.java). */
    public static byte[] pack(byte[] raw) throws IOException {
        Deflater d = new Deflater(9, 15, 9, JZlib.W_NONE);
        byte[] out = new byte[raw.length + raw.length / 1000 + 1024];
        d.setInput(raw, 0, raw.length, false);
        d.setOutput(out, 0, out.length);
        if (d.deflate(JZlib.Z_FINISH) != JZlib.Z_STREAM_END) throw new IOException("pack");
        int n = (int) d.getTotalOut();
        d.end();
        return Arrays.copyOf(out, n);
    }

    static byte[] unpack(byte[] in, int size) throws IOException {
        Inflater f = new Inflater(true);
        try {
            f.setInput(in);
            byte[] out = new byte[size];
            int n = 0;
            while (n < size) {
                int k = f.inflate(out, n, size - n);
                if (k <= 0) throw new IOException("unpack");
                n += k;
            }
            return out;
        } catch (java.util.zip.DataFormatException e) { throw new IOException("unpack"); } finally { f.end(); }
    }

    public static byte[] sha(File f) throws IOException {
        try (InputStream in = new FileInputStream(f)) {
            MessageDigest m = MessageDigest.getInstance("SHA-256");
            byte[] b = new byte[1 << 16];
            for (int n; (n = in.read(b)) > 0; ) m.update(b, 0, n);
            return m.digest();
        } catch (java.security.NoSuchAlgorithmException e) { throw new IOException(e); }
    }

    public static String hex(byte[] b) {
        StringBuilder s = new StringBuilder();
        for (byte x : b) s.append(String.format("%02x", x));
        return s.toString();
    }

    private static int size(int n) throws IOException { if (n < 0 || n > BIG) throw new IOException("size"); return n; }

    /** Makes [to] from [old] and [delta]. Anything that does not fit exactly = an exception, and no file. */
    public static void apply(File old, File delta, File to) throws IOException {
        File tmp = new File(to.getPath() + ".part");
        boolean ok = false;
        try (InputStream raw = new BufferedInputStream(new FileInputStream(delta)); RandomAccessFile o = new RandomAccessFile(old, "r")) {
            DataInputStream head = new DataInputStream(raw);
            byte[] magic = new byte[4], was = new byte[32], is = new byte[32];
            head.readFully(magic); head.readFully(was); head.readFully(is);
            long length = head.readLong();
            if (!Arrays.equals(magic, new byte[] {'Z', 'D', 'L', '1'}) || length <= 0 || length > BIG) throw new IOException("not a small update");
            if (!Arrays.equals(was, sha(old))) throw new IOException("made for another version");
            DataInputStream in = new DataInputStream(new BufferedInputStream(new InflaterInputStream(raw, new Inflater(true), 1 << 16), 1 << 16));
            long done = 0;
            try (OutputStream out = new BufferedOutputStream(new FileOutputStream(tmp), 1 << 16)) {
                byte[] b = new byte[1 << 16];
                for (int op; (op = in.readUnsignedByte()) != 0; ) {
                    if (op == 1) {
                        o.seek(in.readLong());
                        int n = size(in.readInt());
                        done += n;
                        while (n > 0) { int k = Math.min(n, b.length); o.readFully(b, 0, k); out.write(b, 0, k); n -= k; }
                    } else if (op == 2) {
                        int n = size(in.readInt());
                        done += n;
                        while (n > 0) { int k = Math.min(n, b.length); in.readFully(b, 0, k); out.write(b, 0, k); n -= k; }
                    } else if (op == 3) {
                        byte[] x = file(in, o);
                        out.write(x);
                        done += x.length;
                    } else throw new IOException("op");
                    if (done > length) throw new IOException("too long");
                }
            }
            if (done != length || !Arrays.equals(is, sha(tmp))) throw new IOException("the result is not the released file");
            if (to.exists() && !to.delete() || !tmp.renameTo(to)) throw new IOException("rename");
            ok = true;
        } catch (OutOfMemoryError e) { throw new IOException("memory"); } finally { if (!ok) tmp.delete(); }
    }

    private static byte[] file(DataInputStream in, RandomAccessFile o) throws IOException {
        o.seek(in.readLong());
        byte[] was = new byte[size(in.readInt())];
        o.readFully(was);
        int full = size(in.readInt());
        if (in.readBoolean()) was = unpack(was, full);
        byte[] now = new byte[size(in.readInt())];
        boolean packed = in.readBoolean();
        int n = size(in.readInt()), op = 0, np = 0;
        int[] add = new int[n], put = new int[n], move = new int[n];
        for (int i = 0; i < n; i++) { add[i] = size(in.readInt()); put[i] = size(in.readInt()); move[i] = in.readInt(); }
        // first all the differences, then all the new bytes: alike things together pack better
        for (int i = 0; i < n; i++) {
            if (np + add[i] > now.length || op < 0 || op + add[i] > was.length) throw new IOException("range");
            in.readFully(now, np, add[i]);
            for (int k = 0; k < add[i]; k++) now[np + k] += was[op + k];
            np += add[i] + put[i];
            op += add[i] + move[i];
        }
        np = 0;
        for (int i = 0; i < n; i++) { np += add[i]; if (np + put[i] > now.length) throw new IOException("range"); in.readFully(now, np, put[i]); np += put[i]; }
        if (np != now.length) throw new IOException("length");
        return packed ? pack(now) : now;
    }

    /** Only for the build machine: old, delta, new. */
    public static void main(String[] a) throws IOException { apply(new File(a[0]), new File(a[1]), new File(a[2])); }
}
