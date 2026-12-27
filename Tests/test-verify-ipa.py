#!/usr/bin/env python3
"""Synthetic archive checks: no iOS SDK, signing, or real user data required."""
import copy
import importlib.util
import io
import plistlib
import unittest
import warnings
import zipfile
from pathlib import Path

spec = importlib.util.spec_from_file_location("verify_ipa", Path(__file__).resolve().parents[1] / "scripts" / "verify-ipa.py")
verify_ipa = importlib.util.module_from_spec(spec)
spec.loader.exec_module(verify_ipa)
APP, EXT, GROUP = verify_ipa.APP, verify_ipa.EXT, verify_ipa.GROUP


def fixture():
    app = {
        "CFBundleIdentifier": "com.example.hehe", "CFBundleExecutable": "Hehe",
        "YumeAppGroup": GROUP, "CFBundleURLTypes": [{"CFBundleURLSchemes": ["yume-widget"]}],
        "UIBackgroundModes": ["audio"], "UIFileSharingEnabled": True,
        "LSSupportsOpeningDocumentsInPlace": True,
        "CFBundleIcons": {"CFBundlePrimaryIcon": {"CFBundleIconName": "AppIcon"}},
    }
    ext = {
        "CFBundleIdentifier": "com.example.hehe.DownloadActivity",
        "CFBundleExecutable": "DownloadActivityExtension", "YumeAppGroup": GROUP,
        "NSExtension": {"NSExtensionPointIdentifier": "com.apple.widgetkit-extension"},
    }
    for info, version in ((app, "16.0"), (ext, "16.2")):
        info.update(CFBundleSupportedPlatforms=["iPhoneOS"], UIDeviceFamily=[1, 2], MinimumOSVersion=version)
    return {
        APP + "Info.plist": plistlib.dumps(app),
        APP + "Hehe": b"app executable", APP + "Assets.car": b"catalogue",
        APP + "AppIcon60x60.png": b"icon", APP + "Reader.bundle/page.png": b"reading resource",
        EXT + "Info.plist": plistlib.dumps(ext),
        EXT + "DownloadActivityExtension": b"widget executable",
    }


def archive(files, duplicate=None):
    memory = io.BytesIO()
    with zipfile.ZipFile(memory, "w") as package:
        for name, value in files.items():
            package.writestr(name, value)
        if duplicate:
            with warnings.catch_warnings():
                warnings.simplefilter("ignore", UserWarning)
                package.writestr(duplicate, files[duplicate])
    memory.seek(0)
    return zipfile.ZipFile(memory)


class IntegrityTests(unittest.TestCase):
    def compare(self, before, after):
        with archive(before) as a, archive(after) as b:
            verify_ipa.verify_compact(a, b)

    def test_iphone_targets(self):
        for prefix in (APP, EXT):
            for key, value in [("CFBundleSupportedPlatforms", ["iPhoneSimulator"]),
                               ("UIDeviceFamily", [2]), ("MinimumOSVersion", "17.0")]:
                with self.subTest(prefix=prefix, key=key):
                    files = fixture()
                    path = prefix + "Info.plist"
                    info = plistlib.loads(files[path])
                    info[key] = value
                    files[path] = plistlib.dumps(info)
                    with archive(files) as package, self.assertRaises(ValueError):
                        verify_ipa.verify(package)

    def test_icon_only_changes_pass(self):
        before = fixture()
        after = copy.copy(before)
        after[APP + "Assets.car"] = b"compact"
        del after[APP + "AppIcon60x60.png"]
        after[APP + "AppIcon20x20.png"] = b"new icon"
        metadata = plistlib.loads(after[APP + "Info.plist"])
        metadata["CFBundleIcons"]["CFBundlePrimaryIcon"]["CFBundleIconName"] = "OtherIcon"
        after[APP + "Info.plist"] = plistlib.dumps(metadata)
        self.compare(before, after)

    def test_changed_removed_or_added_non_icons_fail(self):
        before = fixture()
        for change in ("changed", "removed", "added", "nested_icon"):
            with self.subTest(change=change):
                after = copy.copy(before)
                path = APP + "Reader.bundle/page.png"
                if change == "changed":
                    after[path] = b"broken"
                elif change == "removed":
                    del after[path]
                elif change == "added":
                    after[APP + "new-resource"] = b"unexpected"
                else:
                    after[APP + "AppIcon.bundle/nested.png"] = b"not a root icon"
                with self.assertRaises(ValueError):
                    self.compare(before, after)

    def test_non_icon_plist_changes_fail(self):
        before = fixture()
        after = copy.copy(before)
        metadata = plistlib.loads(after[APP + "Info.plist"])
        metadata["CFBundleVersion"] = "unexpected"
        after[APP + "Info.plist"] = plistlib.dumps(metadata)
        with self.assertRaisesRegex(ValueError, "metadata changed"):
            self.compare(before, after)

    def test_universal_requires_extension_and_rejects_bad_paths(self):
        before = fixture()
        for path in (EXT + "Info.plist", EXT + "DownloadActivityExtension"):
            with self.subTest(path=path):
                bad = copy.copy(before)
                del bad[path]
                with archive(bad) as package, self.assertRaises((ValueError, KeyError)):
                    verify_ipa.verify(package)
        with archive(before, duplicate=APP + "Hehe") as package, self.assertRaisesRegex(ValueError, "Duplicate"):
            verify_ipa.verify(package)
        before[APP + "../unexpected"] = b"unsafe path"
        with archive(before) as package, self.assertRaisesRegex(ValueError, "Unexpected ZIP path"):
            verify_ipa.verify(package)


if __name__ == "__main__":
    unittest.main()
