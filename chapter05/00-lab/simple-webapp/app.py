"""simple-webapp: a tiny web page that shows its version and a background colour.

Only the Python standard library. Settings come from environment variables:
  UI_X_COLOR          background colour (any CSS colour); APP_COLOR is read as a fallback
  SUBSCRIPTION_TIER   a business value that is shown on the page
  APP_VERSION         set at build time (docker build --build-arg VERSION=...)
  PORT                listen port, default 8080
"""
import html
import json
import os
import socket
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer


def settings():
    return {
        "version": os.environ.get("APP_VERSION", "dev"),
        "color": os.environ.get("UI_X_COLOR") or os.environ.get("APP_COLOR") or "white",
        "subscription_tier": os.environ.get("SUBSCRIPTION_TIER", "-"),
        "hostname": socket.gethostname(),
    }


PAGE = """<!DOCTYPE html>
<html><head><meta charset="utf-8"><title>simple-webapp {version}</title></head>
<body style="background:{color};font-family:sans-serif;text-align:center;padding-top:4em">
<h1>simple-webapp {version}</h1>
<p>colour: {color} &middot; subscription tier: {subscription_tier}</p>
<p>served by {hostname}</p>
</body></html>
"""


class Handler(BaseHTTPRequestHandler):
    def do_GET(self):
        s = settings()
        if self.path == "/healthz":
            body, ctype = b"ok\n", "text/plain"
        elif self.path == "/api":
            body, ctype = (json.dumps(s) + "\n").encode(), "application/json"
        else:
            body = PAGE.format(**{k: html.escape(v) for k, v in s.items()}).encode()
            ctype = "text/html; charset=utf-8"
        self.send_response(200)
        self.send_header("Content-Type", ctype)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, fmt, *args):  # one short line per request
        print("%s %s" % (self.address_string(), fmt % args), flush=True)


if __name__ == "__main__":
    port = int(os.environ.get("PORT", "8080"))
    print("simple-webapp %s listening on :%d" % (settings()["version"], port), flush=True)
    ThreadingHTTPServer(("", port), Handler).serve_forever()
