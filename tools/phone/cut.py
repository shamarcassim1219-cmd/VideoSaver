# Only for the test: every song's file is refused (403) after its first piece, as YouTube does with many VPNs.
f = 'android/app/src/main/kotlin/com/shamar/videosaver/MusicPieces.kt'
s = open(f).read()
a = '        val f = found!!\n'
assert s.count(a) == 1
s = s.replace(a, a + '        if (at >= 384L shl 10) throw HttpDataSource.InvalidResponseCodeException(403, "test", null, emptyMap(), spec!!, ByteArray(0))\n')
open(f, 'w').write(s)
