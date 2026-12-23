import http.server, os, sys
os.chdir(sys.argv[1])
class H(http.server.SimpleHTTPRequestHandler):
    def do_PUT(self):
        n = os.path.basename(self.path); d = self.rfile.read(int(self.headers.get('Content-Length') or 0)) if self.headers.get('Content-Length') else self.chunks()
        open(n, 'wb').write(d); self.send_response(200); self.send_header('Content-Length', '0'); self.end_headers()
    def chunks(self):
        o = b''
        while True:
            n = int(self.rfile.readline().strip() or b'0', 16)
            if n == 0: self.rfile.readline(); return o
            o += self.rfile.read(n); self.rfile.readline()
    def log_message(self, *a): pass
http.server.ThreadingHTTPServer(('0.0.0.0', 8000), H).serve_forever()
