import argparse
import base64
import binascii
from contextlib import closing, contextmanager
from datetime import datetime, timedelta, timezone
from hashlib import sha256
from http import HTTPStatus
from io import BytesIO
from ipaddress import ip_address
import json
import os
from pathlib import Path
import re
import secrets
import sqlite3
from threading import Lock
import time
from urllib.parse import urlsplit

from PIL import Image

from page import render


MAX_BODY = 3 * 1024 * 1024
MAX_PHOTO = 650_000
KST = timezone(timedelta(hours=9))
CARD_LIMITS = {
    "first": 30, "second": 30, "when": 16, "venue": 80, "address": 180,
    "greeting": 700, "phone": 17, "account": 160,
}
REQUIRED = {"first", "second", "when", "venue", "address", "greeting"}
ID = r"[0-9a-f]{32}"
TOKEN = r"[A-Za-z0-9_-]{43}"
PAGE = re.compile(rf"/i/({ID})(?:/p/([0-2]))?")
ITEM = re.compile(rf"/api/invitations/({ID})")
HEALTH = b"ok"
BASE_HEADERS = [
    ("Cache-Control", "private, no-store, max-age=0"),
    ("CDN-Cache-Control", "no-store"),
    ("X-Robots-Tag", "noindex, nofollow, noarchive, nosnippet"),
    ("Referrer-Policy", "no-referrer"),
    ("X-Content-Type-Options", "nosniff"),
    ("X-Frame-Options", "DENY"),
    ("Strict-Transport-Security", "max-age=31536000"),
    ("Permissions-Policy", "camera=(), microphone=(), geolocation=()"),
    ("Content-Security-Policy", "default-src 'none'; img-src 'self'; "
     "style-src 'self'; script-src 'self'; base-uri 'none'; "
     "form-action 'none'; frame-ancestors 'none'"),
]


class Problem(Exception):
    def __init__(self, status, code):
        self.status, self.code = status, code


def digest(value):
    return sha256(value.encode("ascii")).digest()


def decode_card(raw, now):
    if not isinstance(raw, dict) or set(raw) != set(CARD_LIMITS) | {"photos", "owner"}:
        raise Problem(400, "invalid_card")
    if not isinstance(raw["owner"], str) or not re.fullmatch(TOKEN, raw["owner"]):
        raise Problem(400, "invalid_card")
    card = {}
    for key, limit in CARD_LIMITS.items():
        value = raw[key]
        if not isinstance(value, str):
            raise Problem(400, "invalid_card")
        value = value.strip()
        if len(value) > limit or (key in REQUIRED and not value):
            raise Problem(400, "invalid_card")
        if any(
            (ord(c) < 32 and not (c == "\n" and key in {"greeting", "account"}))
            or 0xD800 <= ord(c) <= 0xDFFF or c in "\u202a\u202b\u202c\u202d\u202e\u2066\u2067\u2068\u2069"
            for c in value
        ):
            raise Problem(400, "invalid_card")
        card[key] = value
    if not re.fullmatch(r"\d{4}-\d\d-\d\dT\d\d:\d\d", card["when"], flags=re.ASCII):
        raise Problem(400, "invalid_date")
    try:
        when = datetime.fromisoformat(card["when"]).replace(tzinfo=KST).timestamp()
    except ValueError:
        raise Problem(400, "invalid_date") from None
    expiry = when + 30 * 86400
    if when < now - 7 * 86400 or expiry > now + 180 * 86400:
        raise Problem(400, "invalid_date")
    if card["phone"] and not re.fullmatch(r"\+?[0-9]{8,16}", card["phone"]):
        raise Problem(400, "invalid_phone")
    values = raw["photos"]
    if not isinstance(values, list) or len(values) > 3:
        raise Problem(400, "invalid_photo")
    return card, values, int(expiry)


def clean_photo(value):
    if not isinstance(value, str) or len(value) > (MAX_PHOTO + 2) // 3 * 4:
        raise Problem(413, "invalid_photo")
    try:
        data = base64.b64decode(value, validate=True)
        if len(data) > MAX_PHOTO:
            raise Problem(413, "invalid_photo")
        with Image.open(BytesIO(data), formats=("JPEG",)) as photo:
            w, h = photo.size
            if not (1 <= w <= 1280 and 1 <= h <= 1280):
                raise Problem(413, "invalid_photo")
            # Copy pixels to a fresh image: do not propagate input metadata.
            clean = Image.new("RGB", (w, h))
            clean.paste(photo.convert("RGB"))
            output = BytesIO()
            clean.save(output, format="JPEG", quality=83)
            if output.tell() > MAX_PHOTO:
                raise Problem(413, "invalid_photo")
            return output.getvalue(), w, h
    except (binascii.Error, ValueError, OSError, Image.DecompressionBombError):
        raise Problem(400, "invalid_photo") from None


class Limits:
    """Fixed one-minute counters, bounded even with rotating source IPs."""
    def __init__(self):
        self.lock = Lock()
        self.minute = None
        self.counts = {}

    def check(self, group, source):
        per_ip, total = (12, 80) if group == "write" else (240, 2400)
        with self.lock:
            minute = int(time.monotonic() // 60)
            if self.minute != minute:
                self.minute = minute
                self.counts.clear()
            keys = ((group, None), (group, source))
            if any(self.counts.get(k, 0) >= n for k, n in zip(keys, (total, per_ip))):
                raise Problem(429, "try_later")
            for key in keys:
                self.counts[key] = 1 + self.counts.get(key, 0)


class InvitationApp:
    def __init__(self, db, origin, editor, publish=False, clock=time.time):
        for value in (origin, editor):
            parsed = urlsplit(value)
            loopback = parsed.hostname == "127.0.0.1"
            if (not parsed.hostname or value != f"{parsed.scheme}://{parsed.netloc}"
                    or parsed.username or parsed.password
                    or (parsed.scheme != "https" and not (loopback and parsed.scheme == "http"))):
                raise ValueError("Configure exact HTTPS origins (HTTP only on loopback).")
        self.db, self.origin, self.editor = db, origin, editor
        self.publish = publish
        self.clock, self.limits = clock, Limits()
        self.assets = {
            "/assets/" + file: (kind, Path(__file__).with_name(file).read_bytes())
            for file, kind in (("guest.css", "text/css"), ("guest.js", "text/javascript"),
                               ("cover.svg", "image/svg+xml"))
        }
        with self.connect() as con:
            con.executescript("""
                CREATE TABLE IF NOT EXISTS codes (
                    hash BLOB PRIMARY KEY, expires INTEGER NOT NULL,
                    used INTEGER NOT NULL DEFAULT 0
                );
                CREATE TABLE IF NOT EXISTS cards (
                    id TEXT PRIMARY KEY, owner BLOB UNIQUE NOT NULL,
                    code BLOB NOT NULL, expires INTEGER NOT NULL, page BLOB NOT NULL
                );
                CREATE TABLE IF NOT EXISTS photos (
                    card TEXT NOT NULL REFERENCES cards(id) ON DELETE CASCADE,
                    idx INTEGER NOT NULL, picture BLOB NOT NULL, PRIMARY KEY(card, idx)
                );
                CREATE INDEX IF NOT EXISTS cards_expiry ON cards(expires);
            """)

    @contextmanager
    def connect(self, write=False):
        with closing(sqlite3.connect(self.db, timeout=3, isolation_level=None)) as con:
            con.execute("PRAGMA foreign_keys=ON")
            con.execute("PRAGMA secure_delete=ON")
            con.execute("PRAGMA temp_store=MEMORY")
            # Rollback journal, not a long-lived WAL containing deleted content.
            if write:
                con.execute("BEGIN IMMEDIATE")
            with con:
                yield con

    def issue(self):
        with self.connect(write=True) as con:
            now = int(self.clock())
            con.execute("DELETE FROM codes WHERE expires <= ?", (now,))
            if con.execute("SELECT count(*) FROM codes").fetchone()[0] >= 50:
                raise SystemExit("Unexpired pilot code cap reached.")
            code = secrets.token_urlsafe(32)
            con.execute("INSERT INTO codes(hash, expires) VALUES (?, ?)",
                        (digest(code), now + 14 * 86400))
        return code

    def prune(self):
        with self.connect(write=True) as con:
            now = int(self.clock())
            con.execute("DELETE FROM cards WHERE expires <= ?", (now,))
            con.execute("DELETE FROM codes WHERE expires <= ?", (now,))

    def revoke(self, card_id):
        if not re.fullmatch(ID, card_id):
            raise SystemExit("Invalid invitation ID.")
        with self.connect(write=True) as con:
            return con.execute("DELETE FROM cards WHERE id = ?", (card_id,)).rowcount

    @staticmethod
    def authorization(environ):
        value = environ.get("HTTP_AUTHORIZATION", "")
        if not value.startswith("Bearer ") or not re.fullmatch(TOKEN, value[7:]):
            raise Problem(403, "not_authorized")
        return digest(value[7:])

    @staticmethod
    def source(environ):
        value = environ.get("REMOTE_ADDR", "")
        try:
            return str(ip_address(value))
        except ValueError:
            return "unknown"

    def create(self, environ):
        if not self.publish:
            raise Problem(503, "publishing_closed")
        code = self.authorization(environ)
        now = int(self.clock())
        with self.connect() as con:
            valid = con.execute("SELECT used FROM codes WHERE hash=? AND expires>?",
                                (code, now)).fetchone()
        if valid is None:
            raise Problem(403, "not_authorized")
        if environ.get("CONTENT_TYPE", "").split(";")[0] != "application/json":
            raise Problem(415, "invalid_type")
        length = environ.get("CONTENT_LENGTH", "")
        if not length or not length.isascii() or not length.isdecimal() or len(length) > 9:
            raise Problem(411, "invalid_length")
        if int(length) > MAX_BODY:
            raise Problem(413, "too_large")
        try:
            raw = json.loads(environ["wsgi.input"].read(int(length)).decode("utf-8"))
        except (UnicodeError, ValueError, RecursionError):
            raise Problem(400, "invalid_json") from None
        card, encoded, expiry = decode_card(raw, now)
        owner = digest(raw["owner"])
        if valid[0]:
            with self.connect() as con:
                same = con.execute(
                    "SELECT id, expires FROM cards WHERE owner=? AND code=? AND expires>?",
                    (owner, code, now),
                ).fetchone()
            if same:
                return self.publish_result(*same)
            raise Problem(403, "not_authorized")
        photos = [clean_photo(s) for s in encoded]
        card_id = secrets.token_hex(16)
        page = render(card, card_id, [(w, h) for _, w, h in photos], self.origin)
        with self.connect(write=True) as con:
            used = con.execute(
                "UPDATE codes SET used=1 WHERE hash=? AND used=0 AND expires>?", (code, now),
            ).rowcount
            if not used:
                same = con.execute(
                    "SELECT id, expires FROM cards WHERE owner=? AND code=? AND expires>?",
                    (owner, code, now),
                ).fetchone()
                if same:
                    return self.publish_result(*same)
                raise Problem(403, "not_authorized")
            con.execute("DELETE FROM cards WHERE expires<=?", (now,))
            if con.execute("SELECT count(*) FROM cards").fetchone()[0] >= 50:
                raise Problem(503, "publishing_closed")
            try:
                con.execute("INSERT INTO cards VALUES (?, ?, ?, ?, ?)",
                            (card_id, owner, code, expiry, page))
            except sqlite3.IntegrityError:
                raise Problem(409, "already_published") from None
            con.executemany("INSERT INTO photos VALUES (?, ?, ?)",
                            ((card_id, i, p) for i, (p, _, _) in enumerate(photos)))
        return self.publish_result(card_id, expiry)

    def publish_result(self, card_id, expiry):
        return 200, "application/json", json.dumps({
            "id": card_id, "url": f"{self.origin}/i/{card_id}", "expires": expiry,
        }).encode()

    def route(self, environ, method, path, cors):
        if path == "/health" and method in ("GET", "HEAD"):
            return 200, "text/plain", HEALTH
        api_item = ITEM.fullmatch(path)
        if path == "/api/invitations" or api_item:
            if not cors:
                raise Problem(403, "not_authorized")
            action = "DELETE" if api_item else "POST"
            if method == "OPTIONS" and environ.get("HTTP_ACCESS_CONTROL_REQUEST_METHOD") == action:
                return 204, "text/plain", b""
            self.limits.check("write", self.source(environ))
            if method != action:
                raise Problem(405, "invalid_method")
            if action == "POST":
                return self.create(environ)
            owner = self.authorization(environ)
            with self.connect(write=True) as con:
                if not con.execute("DELETE FROM cards WHERE id=? AND owner=?",
                                   (api_item[1], owner)).rowcount:
                    # A previous deletion or expiry is a successful terminal state.
                    if con.execute("SELECT 1 FROM cards WHERE id=? AND expires>?",
                                   (api_item[1], int(self.clock()))).fetchone():
                        raise Problem(404, "not_found")
            return 204, "text/plain", b""
        self.limits.check("read", self.source(environ))
        if method not in ("GET", "HEAD"):
            raise Problem(405, "invalid_method")
        if path in self.assets:
            return (200, *self.assets[path])
        match = PAGE.fullmatch(path)
        if not match:
            raise Problem(404, "not_found")
        with self.connect() as con:
            if match[2] is None:
                row = con.execute("SELECT page FROM cards WHERE id=? AND expires>?",
                                  (match[1], int(self.clock()))).fetchone()
                kind = "text/html; charset=utf-8"
            else:
                row = con.execute(
                    "SELECT picture FROM photos JOIN cards ON cards.id=photos.card "
                    "WHERE cards.id=? AND photos.idx=? AND cards.expires>?",
                    (match[1], int(match[2]), int(self.clock())),
                ).fetchone()
                kind = "image/jpeg"
        if row is None:
            raise Problem(404, "not_found")
        return 200, kind, row[0]

    def __call__(self, environ, start_response):
        method, path = environ["REQUEST_METHOD"], environ["PATH_INFO"]
        api = path.startswith("/api/")
        cors = api and environ.get("HTTP_ORIGIN") == self.editor
        headers = list(BASE_HEADERS)
        if api:
            headers.append(("Vary", "Origin"))
        if cors:
            headers += [
                ("Access-Control-Allow-Origin", self.editor),
                ("Access-Control-Allow-Methods", "POST, DELETE"),
                ("Access-Control-Allow-Headers", "Authorization, Content-Type"),
            ]
        try:
            status, kind, body = self.route(environ, method, path, cors)
        except Problem as error:
            status = error.status
            kind = "application/json" if api else "text/plain; charset=utf-8"
            body = (json.dumps({"error": error.code}).encode() if api else
                    "열 수 없는 청첩장이에요. 보낸 사람에게 링크를 확인해 주세요.".encode())
        except sqlite3.Error:
            # Do not emit exception messages, request paths, or bodies to logs.
            status, kind, body = 503, "text/plain", b"Unavailable"
        headers += [("Content-Type", kind), ("Content-Length", str(len(body)))]
        start_response(f"{status} {HTTPStatus(status).phrase}", headers)
        return [b"" if method == "HEAD" else body]


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("action", nargs="?", choices=("serve", "issue", "prune", "revoke"),
                        default="serve")
    parser.add_argument("card_id", nargs="?")
    args = parser.parse_args()
    os.umask(0o077)
    app = InvitationApp(
        os.environ.get("INVITATION_DB", "invitations.sqlite3"),
        os.environ.get("INVITATION_ORIGIN", "http://127.0.0.1:8796"),
        os.environ.get("EDITOR_ORIGIN", "http://127.0.0.1:18936"),
        os.environ.get("ALLOW_PUBLISH") == "1",
    )
    if args.action == "issue":
        # Only an operator in a private terminal runs this command.
        print(app.issue())
    elif args.action == "prune":
        app.prune()
    elif args.action == "revoke":
        if not args.card_id:
            parser.error("revoke requires a card ID")
        print(f"Removed {app.revoke(args.card_id)} invitation.")
    else:
        from waitress import serve
        app.prune()
        serve(app, host="0.0.0.0" if os.environ.get("INVITATION_DB") == "/data/invitations.sqlite3"
              else "127.0.0.1", port=int(os.environ.get("PORT", "8080")), threads=4,
              connection_limit=48, channel_timeout=15, max_request_header_size=8192,
              max_request_body_size=MAX_BODY, inbuf_overflow=MAX_BODY + 8192,
              expose_tracebacks=False, ident="invitation")


if __name__ == "__main__":
    main()
