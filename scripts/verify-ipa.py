#!/usr/bin/env python3
"""Verify the unsigned Yume IPA and (optionally) its icon-only compact variant."""
import hashlib
import plistlib
import stat
import sys
import zipfile
from pathlib import PurePosixPath

APP = "Payload/Hehe.app/"
EXT = APP + "PlugIns/DownloadActivityExtension.appex/"
GROUP = "group.com.example.hehe.widgets"


def require(condition, message):
    if not condition:
        raise ValueError(message)


def verify(archive):
    entries = archive.infolist()
    names = [entry.filename for entry in entries]
    require(len(names) == len(set(names)), "Duplicate ZIP entries")
    for entry in entries:
        name = entry.filename.rstrip("/")
        parts = name.split("/")
        require(parts[0] == "Payload" and not any(p in ("", ".", "..") for p in parts)
                and "\\" not in name, "Unexpected ZIP path: " + name)
        require(not stat.S_ISLNK(entry.external_attr >> 16), "Unexpected ZIP symlink: " + name)
    require(archive.testzip() is None, "ZIP CRC check failed")
    files = {entry.filename for entry in entries if not entry.is_dir()}
    require(all(name.startswith(APP) for name in files), "Unexpected files outside main app")

    def read_plist(prefix, identity, executable=None):
        info = plistlib.loads(archive.read(prefix + "Info.plist"))
        require(info.get("CFBundleIdentifier") == identity, "Unexpected bundle identifier")
        require(info.get("YumeAppGroup") == GROUP, "Unexpected configured App Group")
        require(info.get("CFBundleSupportedPlatforms") == ["iPhoneOS"], "Expected device build")
        require(1 in info.get("UIDeviceFamily", []), "Missing iPhone device family")
        target = "16.0" if prefix == APP else "16.2"
        require(info.get("MinimumOSVersion") == target, "Unexpected iOS deployment target")
        exe = info.get("CFBundleExecutable")
        require(isinstance(exe, str) and exe and exe == PurePosixPath(exe).name
                and exe not in (".", "..") and "\\" not in exe
                and (executable is None or exe == executable), "Invalid executable name")
        require(prefix + exe in files and archive.getinfo(prefix + exe).file_size > 0,
                "Missing executable: " + prefix + exe)
        return info

    app = read_plist(APP, "com.example.hehe", "Hehe")
    ext = read_plist(EXT, "com.example.hehe.DownloadActivity")
    require(ext.get("NSExtension", {}).get("NSExtensionPointIdentifier")
            == "com.apple.widgetkit-extension", "Missing WidgetKit extension point")
    require(any("yume-widget" in item.get("CFBundleURLSchemes", [])
                for item in app.get("CFBundleURLTypes", [])), "Missing widget URL scheme")
    require("audio" in app.get("UIBackgroundModes", []), "Missing background audio")
    require(app.get("UIFileSharingEnabled") is True
            and app.get("LSSupportsOpeningDocumentsInPlace") is True, "Missing file sharing")
    require(app.get("CFBundleIcons", {}).get("CFBundlePrimaryIcon"), "Missing primary icon")
    require(APP + "Assets.car" in files and archive.getinfo(APP + "Assets.car").file_size > 0,
            "Missing compiled asset catalogue")
    return files, app


def icon_resource(name):
    if name in (APP + "Info.plist", APP + "Assets.car"):
        return True
    filename = name.removeprefix(APP)
    return name.startswith(APP) and "/" not in filename and filename.startswith("AppIcon") and filename.endswith(".png")


def verify_compact(original, compact):
    old_files, old_info = verify(original)
    new_files, new_info = verify(compact)
    old_content = {name for name in old_files if not icon_resource(name)}
    new_content = {name for name in new_files if not icon_resource(name)}
    require(old_content == new_content, "Non-icon file paths changed: " + str(sorted(old_content ^ new_content)))
    for name in sorted(old_content):
        require(hashlib.sha256(original.read(name)).digest() ==
                hashlib.sha256(compact.read(name)).digest(), "Unexpected change to " + name)
        require(((original.getinfo(name).external_attr >> 16) & 0o111) ==
                ((compact.getinfo(name).external_attr >> 16) & 0o111), "Executable bits changed: " + name)

    def non_icon_metadata(info):
        return {key: value for key, value in info.items() if not key.startswith("CFBundleIcon")}

    require(non_icon_metadata(old_info) == non_icon_metadata(new_info), "Non-icon app plist metadata changed")
    print("Non-icon file paths, SHA-256, executable bits and app metadata match.")


def main():
    if len(sys.argv) not in (2, 3):
        raise SystemExit("Usage: verify-ipa.py universal.ipa [compact.ipa]")
    try:
        with zipfile.ZipFile(sys.argv[1]) as original:
            if len(sys.argv) == 3:
                with zipfile.ZipFile(sys.argv[2]) as compact:
                    verify_compact(original, compact)
            else:
                verify(original)
    except (OSError, ValueError, KeyError, TypeError, zipfile.BadZipFile, plistlib.InvalidFileException) as exc:
        raise SystemExit("IPA verification failed: " + str(exc)) from exc
    print("IPA structure and CRC verified. Signing/provisioning and device access are not verified.")


if __name__ == "__main__":
    main()
