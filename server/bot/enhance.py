#!/usr/bin/env python3
# Makes a small or blurred photo clear (Real-ESRGAN) and finds the subject of a photo (U-2-Net), on the processor. Started by enhance.js, one photo at a time.
#   enhance.py setup DIR             gets DIR/cutout.onnx (5 MB) and makes DIR/x4plus.onnx from the authors' own file (67 MB) - once, by media.sh
#   enhance.py MODEL.onnx W H THREADS  raw RGB in on stdin, raw RGB four times as big out on stdout
#   enhance.py cut MODEL.onnx THREADS  raw RGB 320 x 320 in, 320 x 320 bytes out: how much each point belongs to the subject
import sys, os, json, hashlib

CUT = ('https://github.com/danielgatis/rembg/releases/download/v0.0.0/u2netp.onnx', '309c8469258dda742793dce0ebea8e6dd393174f89934733ecc8b14c76f4ddd8')
def setup_cut(d):
    import urllib.request
    out = os.path.join(d, 'cutout.onnx')
    if os.path.exists(out) and hashlib.sha256(open(out, 'rb').read()).hexdigest() == CUT[1]: return print('cut-out model: ready')
    raw = urllib.request.urlopen(CUT[0], timeout=60).read()
    if hashlib.sha256(raw).hexdigest() != CUT[1]: sys.exit('cut-out model: the downloaded file is not the right one')
    os.makedirs(d, exist_ok=True)
    with open(out + '.new', 'wb') as f: f.write(raw)
    os.replace(out + '.new', out); print('cut-out model: ready')

def cut(model, threads):
    import numpy as np, onnxruntime as ort
    o = ort.SessionOptions(); o.intra_op_num_threads = threads; o.inter_op_num_threads = 1; o.log_severity_level = 3
    s = ort.InferenceSession(model, o, providers=['CPUExecutionProvider'])
    im = np.frombuffer(sys.stdin.buffer.read(), np.uint8)
    if im.size != 320 * 320 * 3: sys.exit('wrong size')
    x = im.reshape(320, 320, 3).astype(np.float32); x /= max(float(x.max()), 1.0)
    x = ((x - [0.485, 0.456, 0.406]) / [0.229, 0.224, 0.225]).astype(np.float32).transpose(2, 0, 1)[None]
    y = s.run(None, {s.get_inputs()[0].name: x})[0][0, 0]
    y = (y - y.min()) / (y.max() - y.min() + 1e-6)
    sys.stdout.buffer.write((((y - 0.12) / 0.76).clip(0, 1) * 255 + 0.5).astype(np.uint8).tobytes())   # no thin veil of the background

def setup(d):
    import base64, gzip, io, urllib.request, zipfile
    here = os.path.join(os.path.dirname(os.path.abspath(__file__)), 'models', 'x4plus.json')
    m = json.load(open(here))
    out = os.path.join(d, 'x4plus.onnx')
    if os.path.exists(out) and hashlib.sha256(open(out, 'rb').read()).hexdigest() == m['sha256']: return print('photo model: ready')
    src = m['from'] if len(sys.argv) < 4 else 'file://' + sys.argv[3]
    raw = urllib.request.urlopen(src, timeout=60).read()
    if hashlib.sha256(raw).hexdigest() != m['fromSha256']: sys.exit('photo model: the downloaded file is not the right one')
    z = zipfile.ZipFile(io.BytesIO(raw)); rest = gzip.decompress(base64.b64decode(m['rest'])); o = bytearray(m['size']); p = r = 0
    for name, at, size in m['weights']:
        o[p:at] = rest[r:r + at - p]; r += at - p
        o[at:at + size] = z.read('archive/data/' + name)[:size]; p = at + size
    o[p:] = rest[r:]
    if hashlib.sha256(o).hexdigest() != m['sha256']: sys.exit('photo model: could not be made')
    os.makedirs(d, exist_ok=True)
    with open(out + '.new', 'wb') as f: f.write(o)
    os.replace(out + '.new', out); print('photo model: ready')

def run(model, w, h, threads):
    import numpy as np, onnxruntime as ort
    o = ort.SessionOptions(); o.intra_op_num_threads = threads; o.inter_op_num_threads = 1; o.log_severity_level = 3
    s = ort.InferenceSession(model, o, providers=['CPUExecutionProvider'])
    im = np.frombuffer(sys.stdin.buffer.read(), np.uint8)
    if im.size != w * h * 3: sys.exit('wrong size')
    x = np.pad(im.reshape(h, w, 3), ((16, 16), (16, 16), (0, 0)), 'reflect' if min(w, h) > 16 else 'edge').astype(np.float32).transpose(2, 0, 1) / 255
    out = np.empty((h * 4, w * 4, 3), np.uint8); T = 224   # in pieces with 16 pixels around: little memory, no seams
    for t in range(0, h, T):
        for l in range(0, w, T):
            b, r = min(t + T, h), min(l + T, w)
            y = s.run(None, {'x': x[None, :, t:b + 32, l:r + 32].copy()})[0][0]
            out[t * 4:b * 4, l * 4:r * 4] = (y[:, 64:64 + (b - t) * 4, 64:64 + (r - l) * 4].clip(0, 1) * 255 + 0.5).astype(np.uint8).transpose(1, 2, 0)
    sys.stdout.buffer.write(out.tobytes())

if sys.argv[1] == 'setup':
    try: setup_cut(sys.argv[2])
    except (Exception, SystemExit) as e: print('!! cut-out model:', e)
    setup(sys.argv[2])
elif sys.argv[1] == 'cut': cut(sys.argv[2], int(sys.argv[3]))
elif sys.argv[1] == 'check':
    import numpy, onnxruntime
    print('ok')
else: run(sys.argv[1], int(sys.argv[2]), int(sys.argv[3]), int(sys.argv[4]))
