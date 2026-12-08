#!/usr/bin/env python3
"""GitHub FINTO, solo per provare l'aggiornamento con un clic senza toccare GitHub (vedi src/SFNetUpdate.h).

Imita le due chiamate che fanno le app:
  GET /repos/<utente>/<repo>/releases/latest          -> {"tag_name", "assets": [{"name", "url", "browser_download_url", "size"}]}
  GET /repos/<utente>/<repo>/releases/assets/<n>      -> 302 verso /scarica/<utente>/<repo>/<file> (come GitHub verso i suoi server)
I file di ogni "Release" stanno in <cartella>/<utente>/<repo>/ (i .deb e latest.json, per esempio scritti da scrivi-manifest.py).
Repository con "privat" nel nome: senza "Authorization: token <chiave>" giusto risponde 404, come GitHub.

Uso: tests/finto-github.py <cartella> [--porta 8765] [--chiave CHIAVE]
L'app deve essere compilata con SF_UPDATE_TEST_URL=http://<ip del Mac>:<porta> (build di prova, mai distribuita).
"""
import argparse, json, os, sys
from http.server import ThreadingHTTPServer, BaseHTTPRequestHandler

a = argparse.ArgumentParser()
a.add_argument("cartella")
a.add_argument("--porta", type=int, default=8765)
a.add_argument("--chiave", default="")
args = a.parse_args()
ROOT = os.path.abspath(args.cartella)


class H(BaseHTTPRequestHandler):
    def log_message(self, fmt, *a):
        auth = self.headers.get("Authorization")
        sys.stderr.write("%s %s%s\n" % (self.address_string(), fmt % a, "  [con chiave]" if auth else ""))

    def send(self, code, body=b"", ctype="application/json", extra=None):
        self.send_response(code)
        self.send_header("Content-Type", ctype)
        self.send_header("Content-Length", str(len(body)))
        for k, v in (extra or {}).items():
            self.send_header(k, v)
        self.end_headers()
        self.wfile.write(body)

    def files(self, owner, repo):
        d = os.path.join(ROOT, owner, repo)
        if not os.path.isdir(d) or os.path.realpath(d) != d:
            return None
        return sorted(f for f in os.listdir(d) if f.endswith((".deb", ".json")))

    def authorized(self, repo):
        if "privat" not in repo:
            return True
        return bool(args.chiave) and self.headers.get("Authorization") == "token " + args.chiave

    def do_GET(self):
        p = self.path.split("?")[0].strip("/").split("/")
        base = "http://" + self.headers.get("Host", "127.0.0.1")
        if len(p) == 5 and p[0] == "repos" and p[3:] == ["releases", "latest"]:
            owner, repo = p[1], p[2]
            fs = self.files(owner, repo)
            if fs is None or not self.authorized(repo):
                return self.send(404, b'{"message":"Not Found"}')
            tag = "v0"
            try:
                tag = "v" + json.load(open(os.path.join(ROOT, owner, repo, "latest.json")))["release"]
            except Exception:
                pass
            assets = [{"name": f, "size": os.path.getsize(os.path.join(ROOT, owner, repo, f)),
                       "url": f"{base}/repos/{owner}/{repo}/releases/assets/{i}",
                       "browser_download_url": f"{base}/scarica/{owner}/{repo}/{f}"} for i, f in enumerate(fs)]
            return self.send(200, json.dumps({"tag_name": tag, "assets": assets}).encode())
        if len(p) == 6 and p[0] == "repos" and p[3:5] == ["releases", "assets"]:
            owner, repo = p[1], p[2]
            fs = self.files(owner, repo)
            if fs is None or not self.authorized(repo) or not p[5].isdigit() or int(p[5]) >= len(fs):
                return self.send(404, b'{"message":"Not Found"}')
            if self.headers.get("Accept") != "application/octet-stream":
                return self.send(200, json.dumps({"name": fs[int(p[5])]}).encode())
            return self.send(302, b"", extra={"Location": f"{base}/scarica/{owner}/{repo}/{fs[int(p[5])]}"})
        if len(p) == 4 and p[0] == "scarica":
            fs = self.files(p[1], p[2])
            if fs is None or p[3] not in fs:
                return self.send(404, b"")
            return self.send(200, open(os.path.join(ROOT, p[1], p[2], p[3]), "rb").read(), "application/octet-stream")
        self.send(404, b'{"message":"Not Found"}')


print(f"GitHub finto su :{args.porta}, Release in {ROOT}", file=sys.stderr)
ThreadingHTTPServer(("0.0.0.0", args.porta), H).serve_forever()
