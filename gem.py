# Sinhala voice from Gemini (the free models first try the newest). The key is the GitHub secret GEMINI_KEY.
import os, json, base64, time, urllib.request, urllib.error, struct
from lines import L
K = os.environ.get('GEMINI_KEY', '').strip(); O = '/tmp/o/'; B = 'https://generativelanguage.googleapis.com/v1beta/'
STYLE = 'Young Sri Lankan man, natural spoken Sinhala, high energy promo voice for a TikTok app video, friendly, fast and clear'
if not K: raise SystemExit('NO KEY YET')
def call(path, body=None):
    r = urllib.request.Request(B + path, json.dumps(body).encode() if body else None, {'x-goog-api-key': K, 'Content-Type': 'application/json'})
    try: return json.load(urllib.request.urlopen(r, timeout=120))
    except urllib.error.HTTPError as e:
        t = e.read().decode()[:300].replace(K, '***'); print(path.split('?')[0], e.code, t); return {'err': e.code}
def big(o):
    best = ''
    if isinstance(o, dict): o = list(o.values())
    if isinstance(o, list):
        for x in o:
            y = x if isinstance(x, str) else big(x)
            if len(y) > len(best): best = y
    return best
def save(name, b64):
    d = base64.b64decode(b64)
    if d[:4] != b'RIFF': d = b'RIFF' + struct.pack('<I', 36 + len(d)) + b'WAVEfmt ' + struct.pack('<IHHIIHH', 16, 1, 1, 24000, 48000, 2, 16) + b'data' + struct.pack('<I', len(d)) + d
    open(O + name, 'wb').write(d); print(name, len(d))
mako = ''
try:
    vs = call('voices?pageSize=1000'); s = json.dumps(vs)
    for v in (vs.get('voices') or []):
        if 'mako' in json.dumps(v).lower(): mako = (v.get('voiceId') or v.get('id') or v.get('name') or '').split('/')[-1]; print('Mako:', json.dumps(v)[:300]); break
except Exception as e: print('voices', e)
def say(model, voice, text):
    if '3.8' in model:
        return call('interactions', {'model': model, 'input': [{'type': 'user_input', 'content': [{'type': 'text', 'text': text, 'annotations': [{'type': 'speech_metadata', 'style': STYLE}]}]}], 'response_format': {'type': 'audio'}, 'generation_config': {'speech_config': [{'voice': voice}]}})
    return call(f'models/{model}:generateContent', {'contents': [{'parts': [{'text': f'Say in this style: {STYLE}.\n\n{text}'}]}], 'generationConfig': {'responseModalities': ['AUDIO'], 'speechConfig': {'voiceConfig': {'prebuiltVoiceConfig': {'voiceName': voice}}}}})
for model in ('gemini-3.8-flash-tts', 'gemini-3.8-flash-lite-tts', 'gemini-3.1-flash-tts-preview', 'gemini-2.5-flash-preview-tts'):
    voice = mako if mako and '3.8' in model else 'Puck'; ok = 0
    for i, t in enumerate(L):
        for k in range(4):
            a = big(say(model, voice, t))
            if len(a) > 5000: save(f'g{i}.wav', a); ok += 1; break
            if i == 0 and k: break
            time.sleep(20)
        if not ok: break
        time.sleep(7)
    print(model, voice, ok)
    if ok == len(L): break
