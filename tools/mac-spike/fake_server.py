#!/usr/bin/env python3
"""Test double for an OpenAI-style chat server: rebuilds ChatML from the messages and runs a stub llama script on it,
so the adapter's split/rebuild round trip is exercised. Usage: fake_server.py PORT STUBSCRIPT"""
import json, subprocess, sys, tempfile
from http.server import BaseHTTPRequestHandler, HTTPServer
PORT, STUB = int(sys.argv[1]), sys.argv[2]
class H(BaseHTTPRequestHandler):
    def log_message(self, *a): pass
    def do_POST(self):
        b = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
        p = "".join("<|im_start|>%s\n%s<|im_end|>\n" % (m["role"], m["content"]) for m in b["messages"]) + "<|im_start|>assistant\n"
        open("/tmp/fake-last-body.json", "w").write(json.dumps(b))
        with tempfile.NamedTemporaryFile("w", suffix=".txt", delete=False) as t: t.write(p)
        extra = ["-n", "1"] if b.get("max_tokens") == 1 else []
        o = subprocess.run([STUB, "-f", t.name] + extra, capture_output=True, text=True).stdout
        r = json.dumps({"choices": [{"message": {"role": "assistant", "content": o}}]}).encode()
        self.send_response(200); self.send_header("Content-Type", "application/json"); self.send_header("Content-Length", str(len(r))); self.end_headers(); self.wfile.write(r)
HTTPServer(("127.0.0.1", PORT), H).serve_forever()
