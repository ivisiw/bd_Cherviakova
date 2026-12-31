import argparse
import getpass
import hashlib
import hmac
import json
import os
import secrets
import time
from http.cookies import CookieError, SimpleCookie
from http.server import BaseHTTPRequestHandler, HTTPServer


COOKIE_NAME = "theater_cashier"
SESSION_SECONDS = 4 * 60 * 60
sessions = {}


def password_digest(password, salt):
    return hashlib.scrypt(
        password.encode("utf-8"), salt=salt, n=32768, r=8, p=3, maxmem=64 * 1024 * 1024,
    )


class CashierHandler(BaseHTTPRequestHandler):
    def reply(self, status, cookie=None):
        self.send_response(status)
        self.send_header("Cache-Control", "no-store")
        if cookie is not None:
            self.send_header("Set-Cookie", cookie)
        self.end_headers()

    def session_id(self):
        try:
            cookies = SimpleCookie(self.headers.get("Cookie", ""))
        except CookieError:
            return ""
        cookie = cookies.get(COOKIE_NAME)
        return cookie.value if cookie else ""

    def do_GET(self):
        if self.path != "/session":
            self.reply(404)
            return
        expires_at = sessions.get(self.session_id(), 0)
        self.reply(204 if expires_at > time.monotonic() else 401)

    def do_POST(self):
        if self.path == "/logout":
            sessions.pop(self.session_id(), None)
            self.reply(204, self.cookie("", 0))
        elif self.path == "/login":
            self.login()
        else:
            self.reply(404)

    def login(self):
        if not self.server.password_hash:
            self.reply(503)
            return

        try:
            size = int(self.headers.get("Content-Length", "0"))
            if not 0 < size <= 1024:
                raise ValueError("Invalid request size")
            body = json.loads(self.rfile.read(size))
            password = body.get("password") if isinstance(body, dict) else None
            if not isinstance(password, str):
                raise ValueError("Password must be text")
            salt, expected = self.server.password_hash
            matches = hmac.compare_digest(password_digest(password, salt), expected)
        except (ValueError, UnicodeError):
            self.reply(400)
            return

        if not matches:
            self.reply(401)
            return

        sessions.pop(self.session_id(), None)
        now = time.monotonic()
        for key in list(sessions):
            if sessions[key] <= now:
                del sessions[key]

        session_id = secrets.token_urlsafe(32)
        sessions[session_id] = now + SESSION_SECONDS
        self.reply(204, self.cookie(session_id, SESSION_SECONDS))

    @staticmethod
    def cookie(value, max_age):
        return f"{COOKIE_NAME}={value}; Path=/api/; Max-Age={max_age}; HttpOnly; SameSite=Strict"


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--make-password-hash", action="store_true")
    args = parser.parse_args()
    if args.make_password_hash:
        password = getpass.getpass("Cashier password: ")
        if not password:
            parser.error("Password must not be empty")
        salt = secrets.token_bytes(16)
        print(f"{salt.hex()}:{password_digest(password, salt).hex()}")
        return

    value = os.environ.get("CASHIER_PASSWORD_HASH", "")
    with HTTPServer(("0.0.0.0", 8000), CashierHandler) as server:
        server.password_hash = tuple(bytes.fromhex(part) for part in value.split(":")) if value else ()
        if value and tuple(map(len, server.password_hash)) != (16, 64):
            parser.error("Invalid cashier password hash")
        server.serve_forever()


if __name__ == "__main__":
    main()
