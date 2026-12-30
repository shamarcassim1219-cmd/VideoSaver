"""make.py OLD.apk NEW.apk OUT: the small update from OLD to NEW (read by Delta.java). Needs: pip install bsdiff4."""
import hashlib, re, struct, sys, zlib
import bsdiff4.core as bs

# only what Repack.java packed: the phone can pack that again to the same bytes
BIG = re.compile(rb'lib/[^/]+/libapp\.so|classes\d*\.dex|AndroidManifest\.xml|assets/flutter_assets/fonts/.*\.otf')

def entries(b):
    end = b.rindex(b'PK\5\6'); n, _, at = struct.unpack('<HII', b[end + 10:end + 20]); out = {}
    for _ in range(n):
        how, = struct.unpack('<H', b[at + 10:at + 12]); c, u, nl, xl, cl = struct.unpack('<IIHHH', b[at + 20:at + 34]); lo, = struct.unpack('<I', b[at + 42:at + 46])
        name = b[at + 46:at + 46 + nl]; ln, lx = struct.unpack('<HH', b[lo + 26:lo + 30])
        out[name] = (lo + 30 + ln + lx, c, u, how); at += 46 + nl + xl + cl
    return out

def steps(b):   # bsdiff's own way to write numbers: 8 bytes, the last bit is the sign
    n = [(-(x & ~(1 << 63)) if x >> 63 else x) for x, in struct.iter_unpack('<Q', b)]
    return [n[i:i + 3] for i in range(0, len(n), 3)]

def make(old, new):
    a, b = entries(old), entries(new); out = []; pos = 0
    def data(x):
        if x: out.append(b'\2' + struct.pack('>i', len(x)) + x)
    for name, (at, c, u, how) in sorted(b.items(), key=lambda x: x[1][0]):
        if c == 0: continue
        if name in a:
            oa, oc, ou, oh = a[name]
            if new[at:at + c] == old[oa:oa + oc]:
                data(new[pos:at]); out.append(b'\1' + struct.pack('>qi', oa, c)); pos = at + c
            elif u > 2000 and (how == 0 or BIG.fullmatch(name)):
                raw = lambda s, p, n, h: zlib.decompress(s[p:p + n], -15) if h == 8 else s[p:p + n]
                was, now = raw(old, oa, oc, oh), raw(new, at, c, how)
                ctrl, diff, extra = bs.diff(was, now); ctrl = steps(ctrl)
                data(new[pos:at])
                out.append(b'\3' + struct.pack('>qii?i?i', oa, oc, ou, oh == 8, u, how == 8, len(ctrl)) + b''.join(struct.pack('>iii', *t) for t in ctrl) + diff + extra); pos = at + c
    data(new[pos:]); out.append(b'\0')
    z = zlib.compressobj(9, zlib.DEFLATED, -15, 9)
    return b'ZDL1' + hashlib.sha256(old).digest() + hashlib.sha256(new).digest() + struct.pack('>q', len(new)) + z.compress(b''.join(out)) + z.flush()

if __name__ == '__main__':
    open(sys.argv[3], 'wb').write(make(open(sys.argv[1], 'rb').read(), open(sys.argv[2], 'rb').read()))
