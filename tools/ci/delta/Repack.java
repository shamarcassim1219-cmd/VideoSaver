import com.shamar.videosaver.Delta;
import java.io.ByteArrayOutputStream;
import java.nio.ByteBuffer;
import java.nio.ByteOrder;
import java.nio.file.Files;
import java.nio.file.Paths;
import java.util.Arrays;
import java.util.regex.Pattern;
import java.util.zip.Inflater;

/** Repack IN.apk OUT.apk: the files that change with every version are packed with the packer the phone has too (Delta.pack), so
 *  that a small update can make them again. All others stay as they are. Together with BIG in make.py. */
public class Repack {
    static final Pattern BIG = Pattern.compile("lib/[^/]+/libapp\\.so|classes\\d*\\.dex|AndroidManifest\\.xml|assets/flutter_assets/fonts/.*\\.otf");

    public static void main(String[] a) throws Exception {
        byte[] b = Files.readAllBytes(Paths.get(a[0]));
        ByteBuffer z = ByteBuffer.wrap(b).order(ByteOrder.LITTLE_ENDIAN);
        int end = b.length - 22;
        while (z.getInt(end) != 0x06054b50) end--;
        int n = z.getShort(end + 10) & 0xffff, at = z.getInt(end + 16);
        ByteArrayOutputStream out = new ByteArrayOutputStream(b.length), dir = new ByteArrayOutputStream();
        for (int i = 0; i < n; i++) {
            int how = z.getShort(at + 10), c = z.getInt(at + 20), u = z.getInt(at + 24), nl = z.getShort(at + 28), xl = z.getShort(at + 30), cl = z.getShort(at + 32), lo = z.getInt(at + 42);
            byte[] name = Arrays.copyOfRange(b, at + 46, at + 46 + nl);
            int from = lo + 30 + z.getShort(lo + 26) + z.getShort(lo + 28);
            byte[] data = Arrays.copyOfRange(b, from, from + c);
            if (how == 8 && BIG.matcher(new String(name, "UTF-8")).matches()) {
                byte[] raw = new byte[u];
                Inflater f = new Inflater(true);
                f.setInput(data);
                int k = 0;
                while (k < u) { int x = f.inflate(raw, k, u - k); if (x <= 0) throw new Exception("unpack"); k += x; }
                f.end();
                data = Delta.pack(raw);
            }
            ByteBuffer h = ByteBuffer.allocate(30 + nl).order(ByteOrder.LITTLE_ENDIAN);
            h.putInt(0x04034b50).putShort((short) 20).putShort((short) (z.getShort(at + 8) & ~8)).put(b, at + 10, 10).putInt(data.length).putInt(u).putShort((short) nl).putShort((short) 0).put(name);
            byte[] d = Arrays.copyOfRange(b, at, at + 46 + nl);
            ByteBuffer.wrap(d).order(ByteOrder.LITTLE_ENDIAN).putShort(8, (short) (z.getShort(at + 8) & ~8)).putInt(20, data.length).putShort(30, (short) 0).putShort(32, (short) 0).putInt(42, out.size());
            out.write(h.array()); out.write(data); dir.write(d);
            at += 46 + nl + xl + cl;
        }
        ByteBuffer e = ByteBuffer.allocate(22).order(ByteOrder.LITTLE_ENDIAN);
        e.putInt(0x06054b50).putInt(0).putShort((short) n).putShort((short) n).putInt(dir.size()).putInt(out.size()).putShort((short) 0);
        out.write(dir.toByteArray()); out.write(e.array());
        Files.write(Paths.get(a[1]), out.toByteArray());
    }
}
