// Files that users upload go to ffmpeg, and ffmpeg also understands playlists and lists of other files.
// So only real picture / video / sound files are let through, told by their first bytes, never by the name or type sent along.
export function isMedia(buf) {
  if (!Buffer.isBuffer(buf) || buf.length < 24) return false
  const a = buf.toString('latin1', 0, 12), hex = buf.toString('hex', 0, 4)
  return hex.startsWith('ffd8ff') || hex === '89504e47' || a.startsWith('GIF8') || a.startsWith('BM') ||           // jpg, png, gif, bmp
    (a.startsWith('RIFF') && ['WEBP', 'WAVE', 'AVI '].includes(a.slice(8))) ||
    a.slice(4, 8) === 'ftyp' || hex === '1a45dfa3' ||                                                               // mp4 / mov / m4a / heic, webm / mkv
    a.startsWith('OggS') || a.startsWith('ID3') || a.startsWith('fLaC') || a.startsWith('#!AMR') || a.startsWith('caff') ||
    (buf[0] === 0xff && (buf[1] & 0xe0) === 0xe0)                                                                  // mp3 / aac without a tag
}
/** For the upload routes: true when every given base64 field is empty or a real media file. */
export const mediaOk = (...fields) => fields.every((f) => !f || (typeof f === 'string' && isMedia(Buffer.from(f.slice(0, 64), 'base64'))))
/** (P6: the plain picture the hidden-text tool makes itself.) A playlist or a list of other files that calls itself a photo: ffmpeg would open what is written in it. Real files are never plain text at the start. */
export const isText = (buf) => Buffer.isBuffer(buf) && buf.length > 0 && !(buf[0] === 0x50 && buf[1] === 0x36) && buf.subarray(0, 48).every((c) => c === 9 || c === 10 || c === 13 || (c >= 32 && c < 127))
