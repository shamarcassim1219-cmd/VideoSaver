# For the emulated phone: says that version 9.9.9 (99999) is there and gives its small update. Writes down what was asked.
import json, os
from http.server import BaseHTTPRequestHandler, HTTPServer
class H(BaseHTTPRequestHandler):
    def note(self): open('/tmp/phone/upd_asked.txt', 'a').write(self.command + ' ' + self.path + '\n')
    def out(self, b, kind='application/octet-stream'):
        self.send_response(200); self.send_header('content-type', kind); self.send_header('content-length', str(len(b))); self.end_headers(); self.wfile.write(b)
    def do_GET(self):
        self.note(); f = '/tmp/upd/' + os.path.basename(self.path)
        if self.path == '/api': return self.out(json.dumps({'code': 99999, 'name': '9.9.9', 'url': 'http://10.0.2.2:8099/whole.apk'}).encode(), 'application/json')
        if os.path.isfile(f): return self.out(open(f, 'rb').read())
        self.send_error(404)
    def do_POST(self):
        b = self.rfile.read(int(self.headers.get('content-length') or 0))
        if self.path == '/keep': open('/tmp/phone/keep.txt', 'ab').write(b)
        self.out(b'{}')
    def log_message(self, *a): pass
HTTPServer(('0.0.0.0', 8099), H).serve_forever()
