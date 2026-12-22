#!/usr/bin/env python3
"""Verify committed native icon package and iOS 16–18 fallback inputs."""
import hashlib
import json
import struct
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
ASSET = ROOT / "Hehe/Assets.xcassets/AppIcon.appiconset"
COMPOSER = ROOT / "Hehe/AppIcon.icon"

def png_type(path):
    with path.open("rb") as stream:
        assert stream.read(8) == b"\x89PNG\r\n\x1a\n", path
        assert stream.read(8) == b"\x00\x00\x00\x0dIHDR", path
        width, height, depth, kind, _, _, _ = struct.unpack(">IIBBBBB", stream.read(13))
        assert (width, height) == (1024, 1024), path
        assert depth == 8, path
        return kind

def digest(path):
    return hashlib.sha256(path.read_bytes()).digest()

def main():
    catalog = json.loads((ASSET / "Contents.json").read_text())
    appearances = {}
    for image in catalog["images"]:
        assert image["size"] == "1024x1024"
        assert image["idiom"] == "universal" and image["platform"] == "ios"
        name = image.get("appearances", [{"value": "default"}])[0]["value"]
        assert name not in appearances
        appearances[name] = ASSET / image["filename"]
    assert set(appearances) == {"default", "dark", "tinted"}
    assert png_type(appearances["default"]) == 2, "default must be opaque RGB"
    assert png_type(appearances["dark"]) == 6, "dark must retain alpha"
    assert png_type(appearances["tinted"]) == 0, "tinted must be grayscale"
    assert digest(ROOT/"icon-1024.png") == digest(appearances["default"]), "legacy local script icon out of sync"

    icon = json.loads((COMPOSER / "icon.json").read_text())
    assert len(icon["groups"]) > 0
    assert {v.get("appearance", "default") for v in icon["fill-specializations"]} == {"default", "dark"}
    assert icon["supported-platforms"]["squares"] == "shared"
    for group in icon["groups"]:
        for layer in group["layers"]:
            assert layer["glass"] is True
            variants = {v.get("appearance", "default"): COMPOSER / "Assets" / v["value"]
                        for v in layer["image-name-specializations"]}
            assert set(variants) == {"default", "dark", "tinted"}
            for file in variants.values():
                assert png_type(file) == 6
            assert digest(variants["dark"]) == digest(appearances["dark"])
    print("Yume native icon package and fallback assets verified")

if __name__ == "__main__":
    main()
