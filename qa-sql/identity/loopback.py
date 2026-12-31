"""Local portal adapter. Forward live HTTP over Docker stdin, never publish a DB port."""

import contextlib
import http.server
import json
import subprocess
import threading

# Only the two containers in the isolated test network are addressable.
FORWARD = """
import http.client as net, json, sys
route, path, method, headers = json.loads(sys.stdin.buffer.readline())
conn = net.HTTPConnection({'auth':'auth:9999','rest':'api:3000'}[route], timeout=8)
conn.request(method, path, sys.stdin.buffer.read() or None, headers)
response = conn.getresponse()
print(json.dumps([response.status, response.getheader('Content-Type')]), flush=True)
sys.stdout.buffer.write(response.read())
"""


@contextlib.contextmanager
def gateway(container):
    class Handler(http.server.BaseHTTPRequestHandler):
        def log_message(self, *args):
            pass

        def handle_request(self):
            # Only the portal server may call. A browser always identifies itself in these headers.
            if (
                self.headers.get("Origin")
                or self.headers.get("Sec-Fetch-Site")
                or self.headers.get("Host") != "127.0.0.1:58671"
                or not self.path.startswith(("/auth/v1/", "/rest/v1/"))
            ):
                return self.send_error(403)
            length = int(self.headers.get("Content-Length", 0))
            if not 0 <= length <= 16384:
                return self.send_error(413)
            _, route, _, path = self.path.split("/", 3)
            headers = {
                k: v
                for k, v in self.headers.items()
                if k.lower() in ("authorization", "content-type")
            }
            packet = (
                json.dumps([route, "/" + path, self.command, headers]).encode() + b"\n"
            )
            raw = subprocess.run(
                ["docker", "exec", "-i", container, "python", "-IB", "-c", FORWARD],
                input=packet + self.rfile.read(length),
                check=True,
                capture_output=True,
                timeout=12,
            ).stdout
            meta, body = raw.split(b"\n", 1)
            status, content_type = json.loads(meta)
            self.send_response(status)
            self.send_header("Content-Length", str(len(body)))
            if content_type:
                self.send_header("Content-Type", content_type)
            self.end_headers()
            self.wfile.write(body)

        do_GET = do_POST = handle_request

    with http.server.ThreadingHTTPServer(("127.0.0.1", 58671), Handler) as server:
        thread = threading.Thread(target=server.serve_forever, daemon=True)
        thread.start()
        try:
            yield
        finally:
            server.shutdown()
            thread.join(4)
