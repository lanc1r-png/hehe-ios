"""Measure the verified unsigned pair. No device or signing metrics are inferred."""
import hashlib
import json
from pathlib import Path
import runpy
import sys
import zipfile

verifier = runpy.run_path(str(Path(__file__).with_name("verify-ipa.py")))


def measure(archive):
    path = Path(archive.filename)
    app, extension = verifier["APP"], verifier["EXT"]
    return {
        "sha256": hashlib.sha256(path.read_bytes()).hexdigest(),
        "ipa_bytes": path.stat().st_size,
        "unpacked_app_bytes": sum(item.file_size for item in archive.infolist()),
        "executable_bytes": archive.getinfo(app + "Hehe").file_size,
        "assets_bytes": archive.getinfo(app + "Assets.car").file_size,
        "widget_bytes": archive.getinfo(extension + "DownloadActivityExtension").file_size,
    }


if __name__ == "__main__":
    if len(sys.argv) != 3:
        raise SystemExit("Usage: measure-ipa.py universal.ipa compact.ipa")
    from contextlib import redirect_stdout
    with zipfile.ZipFile(sys.argv[1]) as universal, zipfile.ZipFile(sys.argv[2]) as compact:
        with redirect_stdout(sys.stderr):
            verifier["verify_compact"](universal, compact)
        print(json.dumps({"universal": measure(universal), "compact": measure(compact)}, indent=2))
