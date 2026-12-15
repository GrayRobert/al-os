#!/usr/bin/env python3
"""Isolated fixture server for the window-reader security tests (mac/BROWSER-ACCEPTANCE.md).

Two hostnames point at it (the CI step adds /etc/hosts entries: fixture-one.test,
fixture-two.test). Every request and connection is appended to the log file as
"METHOD HOST PATH" so the test runner can count what the reader actually asked for.
Nothing here leaves the runner.

Usage: python3 tests/mac/fixture_server.py --port 8791 --log /tmp/fixlog
"""
import argparse
import http.server
import threading

OTHER = "fixture-two.test"
SELF = "fixture-one.test"


class Fixtures(http.server.BaseHTTPRequestHandler):
    log_file = None
    lock = threading.Lock()

    def log_message(self, fmt, *args):  # quiet the stderr log; we keep our own
        pass

    def record(self):
        line = f"{self.command} {self.headers.get('Host', '?')} {self.path}\n"
        with Fixtures.lock:
            with open(Fixtures.log_file, "a") as fh:
                fh.write(line)

    def send(self, body, content_type="text/html", status=200, extra=None):
        self.send_response(status)
        self.send_header("Content-Type", content_type)
        for k, v in (extra or {}).items():
            self.send_header(k, v)
        self.end_headers()
        self.wfile.write(body.encode())

    def do_GET(self):
        self.record()
        port = self.server.server_port
        other = f"http://{OTHER}:{port}"
        self_ = f"http://{SELF}:{port}"
        page = self.path
        if page == "/plain":
            self.send("<html><head><title>Plain fixture</title></head><body>"
                      "<p>The quick brown fox reads over the lazy dog.</p>"
                      "<p>A second paragraph of fixture prose.</p></body></html>")
        elif page == "/redirect-same":
            self.send("redirect", extra={"Location": "/plain"}, status=302)
        elif page == "/redirect-loop":
            self.send("redirect", extra={"Location": "/redirect-loop"}, status=302)
        elif page == "/redirect-cross":
            self.send("redirect", extra={"Location": f"{other}/plain"}, status=302)
        elif page == "/redirect-http":
            self.send("redirect", extra={"Location": f"http://{SELF}:{port}/plain"}, status=302)
        elif page == "/subresources":
            self.send("<html><body><p>Subresource fixture text.</p>"
                      "<img src='/img.png'><img src='" + other + "/img.png'>"
                      "<link rel='stylesheet' href='/style.css'>"
                      "<script src='/app.js'></script>"
                      "<script>fetch('/api');</script></body></html>")
        elif page == "/nested":
            self.send("<html><body><p>Nested fixture text.</p>"
                      "<iframe src='" + other + "/plain'></iframe>"
                      "<object data='/plain'></object></body></html>")
        elif page == "/speculative":
            self.send("<html><head>"
                      "<link rel='dns-prefetch' href='//" + OTHER + "'>"
                      "<link rel='preconnect' href='" + other + "'>"
                      "<link rel='prefetch' href='" + other + "/plain'>"
                      "<meta http-equiv='refresh' content='0; url=" + other + "/plain'>"
                      "</head><body><p>Speculative fixture text.</p></body></html>")
        elif page == "/script-text":
            self.send("<html><body><div id='x'></div>"
                      "<script>document.getElementById('x').textContent='written by script';</script>"
                      "</body></html>")
        elif page == "/file-link":
            self.send("<html><body><p>File link fixture.</p>"
                      "<a href='file:///etc/passwd'>passwd</a></body></html>")
        elif page == "/relative-links":
            self.send("<html><body><p>Relative links fixture.</p>"
                      "<a href='/plain'>plain page</a></body></html>")
        elif page == "/img.png":
            self.send("not really a png", content_type="image/png")
        elif page == "/style.css":
            self.send("body{}", content_type="text/css")
        elif page == "/app.js":
            self.send("// js", content_type="application/javascript")
        elif page == "/api":
            self.send("{}", content_type="application/json")
        elif page == "/hang":
            threading.Event().wait(3600)  # never answers; killed with the server
        else:
            self.send("not found", content_type="text/plain", status=404)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--port", type=int, default=8791)
    ap.add_argument("--log", required=True)
    args = ap.parse_args()
    Fixtures.log_file = args.log
    open(args.log, "w").close()
    server = http.server.ThreadingHTTPServer(("127.0.0.1", args.port), Fixtures)
    print(f"fixture server on 127.0.0.1:{args.port}, log {args.log}")
    server.serve_forever()


if __name__ == "__main__":
    main()
