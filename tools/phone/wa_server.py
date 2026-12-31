# The answer of server/bot/wapush.js for the emulated phone: one chat and one group. Writes down what the phone asks.
import json, time
from http.server import BaseHTTPRequestHandler, HTTPServer
class H(BaseHTTPRequestHandler):
    def do_POST(self):
        b = self.rfile.read(int(self.headers.get('content-length') or 0)).decode()
        with open('/tmp/phone/wa_asked.txt', 'a') as f: f.write(self.path + ' ' + b + '\n')
        now = int(time.time() * 1000)
        if self.path.endswith('/face'): return self.send_error(404)
        if json.loads(b).get('n') == '94772222222':   # the second account of the phone: the same chat again, other words
            return self.say({'ok': True, 'items': [{'chat': '94770000001@s.whatsapp.net', 'title': 'Second account', 'group': False, 'n': 1, 'at': now, 'reply': True, 'face': False, 'msgs': [{'id': '9', 'at': now, 'who': '', 'text': 'To the second number'}]}]})
        self.say({'ok': True, 'items': [
            {'chat': '94770000001@s.whatsapp.net', 'title': 'Nimali', 'group': False, 'n': 2, 'at': now, 'reply': True, 'face': True, 'msgs': [{'id': '1', 'at': now - 5000, 'who': '', 'text': 'Hello'}, {'id': '2', 'at': now, 'who': '', 'text': 'Are you there?'}]},
            {'chat': '1203@g.us', 'title': 'Friends', 'group': True, 'n': 1, 'at': now, 'reply': True, 'face': False, 'msgs': [{'id': '3', 'at': now, 'who': 'Kasun', 'text': 'Match at 5'}]},
            {'chat': 'alert:94770000002@s.whatsapp.net', 'jid': '94770000002@s.whatsapp.net', 'title': 'Sahan', 'at': now, 'face': True, 'alert': True, 'msgs': [{'id': 'a', 'at': now, 'who': '', 'text': '🟢 Online now'}]}]})
    def say(self, o):
        out = json.dumps(o).encode()
        self.send_response(200); self.send_header('content-type', 'application/json'); self.send_header('content-length', str(len(out))); self.end_headers(); self.wfile.write(out)
    def log_message(self, *a): pass
HTTPServer(('0.0.0.0', 8099), H).serve_forever()
