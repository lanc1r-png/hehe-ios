import json
import tempfile
import unittest
import uuid
from pathlib import Path
from yume_connect import handle_owner_command, MAX_BYTES

NOW = 1_800_000_000

def fixture(folder, *, device=None, scope="guest", generated=NOW):
    device = device or uuid.uuid4()
    key = {"site": "manga", "titleID": 3}
    obj = {"version": 1, "deviceID": str(device).upper(), "scope": scope, "generatedAt": generated,
           "favorites": [{"key": key, "title": "Манга", "unread": 2, "status": "active", "total": 12, "checkedAt": generated}],
           "resume": [{"key": key, "title": "Манга", "partID": 10, "partLabel": "Глава 10", "percent": 42, "updatedAt": generated}],
           "libraryTruncated": False}
    path = Path(folder) / f"Yume-Connect-{str(device).upper()}.json"
    path.write_text(json.dumps(obj), encoding="utf-8")
    return path, obj

class Tests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.folder = self.temp.name
    def tearDown(self):
        self.temp.cleanup()
    def ask(self, command, authorized=True):
        return handle_owner_command(command, self.folder, owner_verified=authorized, now=NOW)
    def test_owner_gate_and_commands(self):
        fixture(self.folder)
        self.assertIsNone(self.ask("/yume", False))
        self.assertIsNone(self.ask("/other"))
        self.assertIn("Манга", self.ask("/yume_updates"))
        self.assertIn("42%", self.ask("/yume_continue"))
        self.assertIn("Манга", self.ask("/yume_library active"))
        self.assertNotIn("Манга", self.ask("/yume_library done"))
        self.assertIn("есть обновления", self.ask("/yume_recommend"))
        self.assertIn("без изменений", self.ask("/yume_library delete"))
    def test_stale_and_mixed_scope(self):
        p, _ = fixture(self.folder, generated=NOW-1000)
        self.assertIn("устаревшие", self.ask("/yume"))
        fixture(self.folder, scope="a"*64)
        self.assertIn("Не удалось безопасно", self.ask("/yume"))
        for f in Path(self.folder).iterdir():
            f.unlink()
        fixture(self.folder, generated=NOW-86401)
        self.assertIn("Нет актуальной", self.ask("/yume"))
    def test_tampering_and_bound(self):
        p, body = fixture(self.folder)
        body["favorites"][0]["unread"] = True
        p.write_text(json.dumps(body))
        self.assertIn("Не удалось безопасно", self.ask("/yume"))
        p.write_bytes(b"x" * (MAX_BYTES + 1))
        self.assertIn("Не удалось безопасно", self.ask("/yume"))

if __name__ == "__main__":
    unittest.main()
