"""Measure Apple's strip on copies of the validated, unsigned Release pair."""
import hashlib
import os
import json
from pathlib import Path
import runpy
import struct
import subprocess
import tempfile
import zipfile

metrics = runpy.run_path(str(Path(__file__).with_name("measure-ipa.py")))
verify = metrics["verifier"]
require = verify["require"]
binaries = (verify["APP"] + "Hehe", verify["EXT"] + "DownloadActivityExtension")


def inspect(data):
    # This experiment targets the existing thin arm64 device build only.
    require(data[:8] == bytes.fromhex("cffaedfe0c000001"), "Expected arm64 Mach-O")
    count, size = struct.unpack_from("<II", data, 16)
    pos = 32
    end = pos + size
    require(end <= len(data), "Truncated commands")
    result = {}
    for _ in range(count):
        command, length = struct.unpack_from("<II", data, pos)
        require(length >= 8 and pos + length <= end, "Invalid command length")
        if command == 0x1B:
            require(length == 24 and "uuid" not in result, "Invalid UUID")
            result["uuid"] = data[pos+8:pos+24].hex()
        if command == 0x19:
            name = data[pos+8:pos+24].rstrip(b"\0")
            offset, length_on_disk = struct.unpack_from("<QQ", data, pos+40)
            require(offset + length_on_disk <= len(data), "Truncated segment")
            if name == b"__LINKEDIT":
                result["linkedit_bytes"] = length_on_disk
            if name == b"__TEXT":
                # Load commands change when stripping. Compare code and constants past them.
                require(offset == 0 and length_on_disk > end, "Invalid text segment")
                result["text_sha256"] = hashlib.sha256(data[end:length_on_disk]).hexdigest()
        if command == 2:
            result["symbols"] = struct.unpack_from("<I", data, pos+12)[0]
        pos += length
    require(pos == end and len(result) == 4, "Missing Mach-O metadata")
    return result


def compare(original, candidate):
    old, _ = verify["verify"](original)
    new, _ = verify["verify"](candidate)
    require(old == new, "File set changed")
    changes = {}
    for name in sorted(old):
        a, b = original.read(name), candidate.read(name)
        require((original.getinfo(name).external_attr >> 16) & 0o111 ==
                (candidate.getinfo(name).external_attr >> 16) & 0o111, "Permissions changed")
        if name not in binaries:
            require(a == b, "Resource changed: " + name)
            continue
        before, after = inspect(a), inspect(b)
        for key in ("uuid", "text_sha256"):
            require(before[key] == after[key], name + " changed " + key)
        require(after["symbols"] <= before["symbols"] and len(b) <= len(a), "Binary grew")
        changes[name] = {"before": before, "after": after}
    return changes


def strip_copy(name, work, symbols):
    binary = work / name
    suffix = ".app" if name == binaries[0] else ".appex"
    bundle = binary.name + suffix + ".dSYM"
    dsym = Path("build/Build/Products/Release-iphoneos") / bundle
    require((dsym / "Contents/Resources/DWARF" / binary.name).stat().st_size > 0, "Empty dSYM")
    expected = inspect(binary.read_bytes())["uuid"]
    def check_uuid(path):
        rows = subprocess.check_output(["xcrun", "dwarfdump", "--uuid", str(path)], text=True)
        ids = [row.split()[1].lower().replace("-", "") for row in rows.splitlines() if row.startswith("UUID:")]
        require(ids == [expected], "UUID mismatch for " + str(path))
    check_uuid(dsym)
    check_uuid(binary)
    subprocess.run(["ditto", str(dsym), str(symbols / bundle)], check=True)
    check_uuid(symbols / bundle)
    subprocess.run(["xcrun", "strip", "-S", "-x", str(binary)], check=True)
    check_uuid(binary)


def baseline_delta(reference, candidate):
    return {key: candidate[key] - reference[key] for key in
            ("ipa_bytes", "unpacked_app_bytes", "executable_bytes", "assets_bytes", "widget_bytes")}


def main():
    out = Path("release-experiment").resolve()
    symbols = out / "symbols"
    symbols.mkdir(parents=True, exist_ok=False)
    report = {"commit": subprocess.check_output(["git", "rev-parse", "HEAD"], text=True).strip()}
    inputs = ["Hehe.ipa", "Hehe-iPhone17.ipa"]
    with zipfile.ZipFile(inputs[0]) as first, zipfile.ZipFile(inputs[1]) as second:
        verify["verify_compact"](first, second)
        require(not any("_CodeSignature/" in f or f.endswith("embedded.mobileprovision")
                        for f in first.namelist() + second.namelist()), "Unsigned inputs only")
    targets = []
    with tempfile.TemporaryDirectory() as temp:
        work = Path(temp)
        for index, source in enumerate(inputs):
            folder = work / str(index)
            folder.mkdir()
            subprocess.run(["unzip", "-q", source, "-d", str(folder)], check=True)
            for name in binaries:
                if index == 0:
                    strip_copy(name, folder, symbols)
                else:
                    (folder / name).write_bytes((work / "0" / name).read_bytes())
            target = out / (Path(source).stem + "-stripped.ipa")
            targets.append(target)
            subprocess.run(["zip", "-qr", str(target), "Payload"], cwd=folder, check=True)
            with zipfile.ZipFile(source) as a, zipfile.ZipFile(target) as b:
                changes = compare(a, b)
                before, after = metrics["measure"](a), metrics["measure"](b)
                for key in ("ipa_bytes", "unpacked_app_bytes"):
                    require(after[key] < before[key], "No size benefit: " + key)
                report[source] = {"before": before, "after": after, "mach_o": changes}
            Path(str(target) + ".sha256").write_text(after["sha256"] + "  " + target.name + "\n")
    with zipfile.ZipFile(targets[0]) as first, zipfile.ZipFile(targets[1]) as second:
        verify["verify_compact"](first, second)
    baseline = json.loads((Path(__file__).resolve().parents[1] / "Tests/Baselines/5f2c167.json").read_text())
    report["baseline_commit"] = "5f2c1674716fd35449397d537c146c8e03690079"
    summary = ["## Unsigned Release vs 5f2c167 (bytes)", "",
               "| Variant | IPA | Δ IPA | Unpacked .app | Δ .app |",
               "|---|---:|---:|---:|---:|"]
    for source, variant in zip(inputs, ("universal", "compact")):
        for phase, label in (("before", "regular"), ("after", "stripped experiment")):
            current = report[source][phase]
            delta = baseline_delta(baseline[variant], current)
            report[source][phase + "_delta_vs_baseline"] = delta
            summary.append(f"| {variant} {label} | {current['ipa_bytes']} | {delta['ipa_bytes']:+d} | "
                           f"{current['unpacked_app_bytes']} | {delta['unpacked_app_bytes']:+d} |")
    summary += ["", "Both rows use the corresponding regular baseline. Installed size requires a signed device test.", ""]
    if os.environ.get("GITHUB_STEP_SUMMARY"):
        with open(os.environ["GITHUB_STEP_SUMMARY"], "a") as log:
            log.write("\n".join(summary))
    output = json.dumps(report, indent=2)
    (out / "comparison.json").write_text(output + "\n")
    print(output)


if __name__ == "__main__":
    main()
