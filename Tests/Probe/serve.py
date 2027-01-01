import http.server, plistlib, sys, uuid
def profile(name, payload):
    return plistlib.dumps({"PayloadType": "Configuration", "PayloadVersion": 1, "PayloadIdentifier": "com.example." + name, "PayloadUUID": str(uuid.uuid4()).upper(),
                           "PayloadDisplayName": "Probe " + name, "PayloadContent": [dict(payload, PayloadVersion=1, PayloadIdentifier="com.example." + name + ".x", PayloadUUID=str(uuid.uuid4()).upper())]})
FILES = {
    "/webclip.mobileconfig": profile("webclip", {"PayloadType": "com.apple.webClip.managed", "URL": "https://example.com", "Label": "Example", "IsRemovable": True}),
    "/dns.mobileconfig": profile("dns", {"PayloadType": "com.apple.dnsSettings.managed", "PayloadDisplayName": "AdGuard DNS", "DNSSettings": {"DNSProtocol": "HTTPS", "ServerURL": "https://dns.adguard-dns.com/dns-query", "ServerAddresses": ["94.140.14.14", "94.140.15.15"]}}),
}
class Handler(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        body = FILES.get(self.path)
        print("SERVED", self.path, self.headers.get("User-Agent"), flush=True)
        self.send_response(200 if body else 404)
        self.send_header("Content-Type", "application/x-apple-aspen-config" if body else "text/plain")
        self.send_header("Content-Length", str(len(body or b"")))
        self.end_headers()
        self.wfile.write(body or b"")
    def log_message(self, *args): pass
http.server.ThreadingHTTPServer(("127.0.0.1", 8765), Handler).serve_forever()
