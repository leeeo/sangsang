import base64
from datetime import datetime, timedelta
from io import BytesIO
import json
from pathlib import Path
import re
from tempfile import TemporaryDirectory
import unittest
from wsgiref.util import setup_testing_defaults

from PIL import Image

from app import InvitationApp, KST, MAX_BODY, MAX_PHOTO


class InvitationTest(unittest.TestCase):
    def setUp(self):
        self.temp = TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.now = int(datetime(2026, 11, 30, 12, tzinfo=KST).timestamp())
        self.editor = "https://app.example.test"
        self.app = InvitationApp(
            Path(self.temp.name) / "store.sqlite", "https://invite.example.test",
            self.editor, publish=True, clock=lambda: self.now,
        )
        self.code = self.app.issue()
        self.owner = "o" * 43
        self.data = {
            "first": '합성 <테스트>', "second": '예시 "하나"', "venue": "가상 예식장",
            "when": "2026-12-19T13:30", "address": "서울 가상로 7",
            "greeting": "함께해 주세요.\n감사합니다.", "phone": "01000000000",
            "account": '가상은행 000-000 / 합성', "photos": [], "owner": self.owner,
        }

    def request(self, method, path, data=None, token=None, origin=None, length=None, **extra):
        raw = b"" if data is None else json.dumps(data).encode()
        environ = {}
        setup_testing_defaults(environ)
        environ.update(
            REQUEST_METHOD=method, PATH_INFO=path, CONTENT_TYPE="application/json",
            CONTENT_LENGTH=str(length if length is not None else len(raw)),
            HTTP_ORIGIN=origin if origin is not None else self.editor,
            HTTP_AUTHORIZATION=f"Bearer {token}" if token else "",
            REMOTE_ADDR="127.0.0.1",
            **{"wsgi.input": BytesIO(raw)},
        )
        environ.update(extra)
        response = {}

        def start(status, headers):
            response["status"] = int(status.split()[0])
            response["headers"] = dict(headers)

        response["body"] = b"".join(self.app(environ, start))
        return response["status"], response["headers"], response["body"]

    def publish(self, **kwargs):
        status, headers, raw = self.request(
            "POST", "/api/invitations", kwargs.pop("data", self.data),
            token=kwargs.pop("token", self.code), **kwargs,
        )
        self.assertEqual(status, 200, raw)
        self.assertEqual(headers["Access-Control-Allow-Origin"], self.editor)
        return json.loads(raw)

    @staticmethod
    def photo(width=100, height=80, format="JPEG"):
        image = Image.new("RGB", (width, height), "#deadba")
        exif = Image.Exif()
        exif[0x010e] = "Synthetic Metadata"
        buffer = BytesIO()
        image.save(buffer, format=format, exif=exif)
        return base64.b64encode(buffer.getvalue()).decode()

    def test_static_delivery_headers_escaping_maps_and_reply(self):
        item = self.publish()
        self.assertTrue(re.fullmatch("[0-9a-f]{32}", item["id"]))
        self.assertEqual(item["expires"], int(
            (datetime(2026, 12, 19, 13, 30, tzinfo=KST) + timedelta(days=30)).timestamp()
        ))
        path = f"/i/{item['id']}"
        status, headers, raw = self.request("GET", path)
        body = raw.decode()
        self.assertEqual(status, 200)
        self.assertIn("noindex", headers["X-Robots-Tag"])
        self.assertIn("no-store", headers["Cache-Control"])
        self.assertEqual(headers["Referrer-Policy"], "no-referrer")
        self.assertIn("default-src 'none'", headers["Content-Security-Policy"])
        self.assertNotIn("Set-Cookie", headers)
        self.assertNotIn("Access-Control-Allow-Origin", headers)
        self.assertNotIn("<테스트>", body)
        self.assertIn("&lt;테스트&gt;", body)
        self.assertIn("map.kakao.com/link/search/", body)
        self.assertIn("map.naver.com/p/search/", body)
        self.assertIn("sms:01000000000", body)
        self.assertIn("<details>", body)
        self.assertIn("data-copy=", body)
        self.assertNotIn(self.owner, body)
        self.assertNotIn(self.code, body)
        self.assertEqual(self.request("HEAD", path)[2], b"")

    def test_one_time_code_idempotency_and_permissions(self):
        self.assertEqual(self.request("POST", "/api/invitations", self.data)[0], 403)
        status, headers, _ = self.request(
            "POST", "/api/invitations", self.data, token=self.code,
            origin="https://unrelated.example.test",
        )
        self.assertEqual(status, 403)
        self.assertNotIn("Access-Control-Allow-Origin", headers)
        self.assertEqual(self.request("OPTIONS", "/api/invitations",
            HTTP_ACCESS_CONTROL_REQUEST_METHOD="POST")[0], 204)
        item = self.publish()
        self.assertEqual(self.publish(), item)
        self.assertEqual(self.request("POST", "/api/invitations",
            {**self.data, "owner": "x" * 43}, token=self.code)[0], 403)
        path = "/api/invitations/" + item["id"]
        self.assertEqual(self.request("DELETE", path, token=self.code)[0], 404)
        self.assertEqual(self.request("DELETE", path, token=self.owner)[0], 204)
        self.assertEqual(self.request("DELETE", path, token=self.owner)[0], 204)
        self.assertEqual(self.request("GET", "/i/" + item["id"])[0], 404)

    def test_expiry_prune_and_reencoding_apply_to_every_photo(self):
        item = self.publish(data={**self.data, "photos": [self.photo()] * 3})
        path = f"/i/{item['id']}"
        for index in range(3):
            status, headers, raw = self.request("GET", f"{path}/p/{index}")
            self.assertEqual((status, headers["Content-Type"]), (200, "image/jpeg"))
            self.assertIn("noindex", headers["X-Robots-Tag"])
            with Image.open(BytesIO(raw)) as img:
                self.assertEqual(img.size, (100, 80))
                self.assertFalse(img.getexif())
        self.now = item["expires"]
        self.assertEqual(self.request("GET", path)[0], 404)
        self.assertEqual(self.request("GET", f"{path}/p/0")[0], 404)
        self.app.prune()
        with self.app.connect() as con:
            self.assertEqual(con.execute("SELECT count(*) FROM photos").fetchone()[0], 0)

    def test_scope_body_date_and_file_limits_without_consuming_code(self):
        cases = [
            ({**self.data, "guests": []}, 400),
            ({**self.data, "when": "2027-11-30T12:00"}, 400),
            ({**self.data, "when": "2026-11-31T12:00"}, 400),
            ({**self.data, "phone": "not a phone"}, 400),
            ({**self.data, "photos": [self.photo(format="PNG")]}, 400),
            ({**self.data, "photos": [self.photo(width=1281)]}, 413),
            ({**self.data, "photos": ["A" * (MAX_PHOTO * 2)]}, 413),
            ({**self.data, "photos": [""] * 4}, 400),
        ]
        for data, expected in cases:
            with self.subTest(expected=expected, keys=data.keys()):
                self.assertEqual(self.request("POST", "/api/invitations", data, token=self.code)[0],
                                 expected)
        self.assertEqual(self.request("POST", "/api/invitations", self.data, token=self.code,
                                      length=MAX_BODY + 1)[0], 413)
        self.publish()

    def test_no_filesystem_serving_and_write_rate_limit(self):
        for path in ("/", "/assets/unknown", "/i/not-an-id", "/assets/../test_app.py",
                     "/invitations.sqlite3", "/.git/HEAD"):
            self.assertEqual(self.request("GET", path)[0], 404)
        for _ in range(12):
            self.assertEqual(self.request("POST", "/api/invitations")[0], 403)
        self.assertEqual(self.request("POST", "/api/invitations")[0], 429)

    def test_stop_publishing_keeps_existing_page_and_delete(self):
        item = self.publish()
        self.app.publish = False
        self.assertEqual(self.request("GET", f"/i/{item['id']}")[0], 200)
        self.assertEqual(self.request("POST", "/api/invitations", self.data, token=self.code)[0], 503)
        self.assertEqual(self.request("DELETE", f"/api/invitations/{item['id']}", token=self.owner)[0], 204)

    def test_operator_revoke_removes_page_and_all_photos(self):
        item = self.publish(data={**self.data, "photos": [self.photo()]})
        self.assertEqual(self.app.revoke(item["id"]), 1)
        self.assertEqual(self.request("GET", f"/i/{item['id']}/p/0")[0], 404)
        with self.app.connect() as con:
            self.assertEqual(con.execute("SELECT count(*) FROM cards").fetchone()[0], 0)
            self.assertEqual(con.execute("SELECT count(*) FROM photos").fetchone()[0], 0)


if __name__ == "__main__":
    unittest.main()
