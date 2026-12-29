"""Generate an edited COPY of the exact supported GAS v0.6.0 source.

Does not deploy, migrate databases, change configuration or copy credentials elsewhere.
Output must not exist. Source must be owner-provided and remain private.
"""
from pathlib import Path
import argparse
import hashlib

# Hash of the verified v0.6.0 saved source; refuses unknown/newer versions.
SOURCE_SHA256 = "f9a778cd61a8447fbdf4c66d0083a0fc336c60c34fd7a172e9a36fee128c9483"
ANCHOR = "    const m = privateMessage_(u);\n    const cloudTest = m && m.text.trim() === '/cloudtest' &&"
INSERT = """    const m = privateMessage_(u);
    if (ycHandle_(s,u,m)) {
      if (s.paused) return;
      forwarded++; continue;
    }
    const cloudTest = m && m.text.trim() === '/cloudtest' &&"""

def patch(source: Path, output: Path):
    original = source.read_bytes()
    if hashlib.sha256(original).hexdigest() != SOURCE_SHA256:
        raise ValueError("Not the verified v0.6.0 source. Do not patch a different live version.")
    text = original.decode("utf-8")
    if text.count(ANCHOR) != 1 or "function ycHandle_(" in text:
        raise ValueError("Unique v0.6.0 insertion point not found")
    module = Path(__file__).with_name("NinoConnectDrive.gs").read_text(encoding="utf-8")
    with output.open("x", encoding="utf-8", newline="") as stream:
        stream.write(text.replace(ANCHOR, INSERT, 1) + "\n\n" + module)

if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    patch(args.source, args.output)
