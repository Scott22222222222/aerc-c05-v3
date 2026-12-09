"""Serve only the simulation preview over the local loopback interface."""
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

HERE = Path(__file__).resolve().parent
PAGES = {
    "/": ("replay.html", "text/html; charset=utf-8"),
    "/replay.html": ("replay.html", "text/html; charset=utf-8"),
    "/preview.gif": ("preview.gif", "image/gif"),
}


class Preview(BaseHTTPRequestHandler):
    def do_GET(self):
        if self.path not in PAGES:
            self.send_error(404)
            return
        name, media_type = PAGES[self.path]
        content = (HERE / name).read_bytes()
        self.send_response(200)
        self.send_header("Content-Type", media_type)
        self.send_header("Content-Length", str(len(content)))
        self.end_headers()
        self.wfile.write(content)


if __name__ == "__main__":
    with ThreadingHTTPServer(("127.0.0.1", 8796), Preview) as server:
        server.serve_forever()
