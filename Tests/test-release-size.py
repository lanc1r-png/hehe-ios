"""Small synthetic Mach-O fixtures for the packaging experiment only."""
from pathlib import Path
import runpy
import struct
import unittest

root = Path(__file__).resolve().parents[1]
test = runpy.run_path(str(root / "Tests/test-verify-ipa.py"))
release = runpy.run_path(str(root / "scripts/release-size.py"))


def sample(link=48, uuid=b"1"*16, text=b"fixture"):
    start = 32 + 72*2 + 24 + 24 + len(text)
    header = struct.pack("<8I", 0xfeedfacf, 0x100000c, 0, 2, 4, 192, 0, 0)
    def segment(name, offset, length):
        return struct.pack("<II16sQQQQIIII", 25, 72, name, 0, length, offset, length, 0, 0, 0, 0)
    return (header + segment(b"__TEXT", 0, start) + segment(b"__LINKEDIT", start, link)
            + struct.pack("<II16s", 27, 24, uuid)
            + struct.pack("<6I", 2, 24, start, link//16, start+link, 0)
            + text + bytes(link))


class ReleaseChecks(unittest.TestCase):
    def setUp(self):
        self.before = test["fixture"]()
        self.after = self.before.copy()
        for name in release["binaries"]:
            self.before[name] = sample()
            self.after[name] = sample(16)

    def compare(self):
        with test["archive"](self.before) as a, test["archive"](self.after) as b:
            return release["compare"](a, b)

    def test_reduced_symbols(self):
        self.assertEqual(len(self.compare()), 2)

    def test_reject_binary_changes(self):
        for name in release["binaries"]:
            for bad in [sample(uuid=b"2"*16), sample(text=b"changed"), sample(64), sample()[:-1]]:
                with self.subTest(name=name), self.assertRaises(ValueError):
                    self.after[name] = bad
                    self.compare()
            self.after[name] = sample(16)

    def test_reject_resource_change(self):
        self.after[test["APP"]+"Assets.car"] = b"unexpected"
        with self.assertRaises(ValueError):
            self.compare()


if __name__ == "__main__":
    unittest.main()
