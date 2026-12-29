"""Read-only local adapter for an already authenticated Nino Telegram handler.

No Telegram API, HTTP server, tokens, sending, or write access to Yume.
Call handle_owner_command only after the existing bridge verifies its owner.
"""
import argparse
import json
import os
import re
import stat
import time
import unicodedata
import uuid
from pathlib import Path

MAX_BYTES = 192 * 1024
LIVE = 15 * 60
DISPLAY = 24 * 60 * 60
SITES = {"anime": "Аниме", "manga": "Манга", "ranobe": "Ранобэ"}
STATUSES = {"active": "В процессе", "planned": "В планах", "done": "Завершено", "dropped": "Брошено"}
PREFIX = "Yume-Connect-"
COMMANDS = {"/yume", "/yume_continue", "/yume_updates", "/yume_library", "/yume_recommend"}

class ConnectError(ValueError):
    pass

def require(condition):
    if not condition:
        raise ConnectError("Некорректная или недоступная сводка Yume Connect.")

def unique_pairs(items):
    result = {}
    for key, value in items:
        require(key not in result)
        result[key] = value
    return result

def integer(value, low, high):
    return type(value) is int and low <= value <= high

def label(value):
    return (isinstance(value, str) and bool(value.strip()) and len(value.encode("utf-8")) <= 384
            and not any(unicodedata.category(c) in {"Cc", "Cf"} for c in value))

def key(row):
    require(isinstance(row, dict) and isinstance(row.get("key"), dict))
    k = row["key"]
    require(isinstance(k.get("site"), str) and k["site"] in SITES and integer(k.get("titleID"), 1, 499_999_999))
    return k["site"], k["titleID"]

def validate(data, expected_device, now):
    require(isinstance(data, dict) and type(data.get("version")) is int and data["version"] == 1)
    require(isinstance(data.get("deviceID"), str) and uuid.UUID(data["deviceID"]) == expected_device)
    scope = data.get("scope")
    require(isinstance(scope, str) and (scope == "guest" or re.fullmatch(r"[a-f0-9]{64}", scope) is not None))
    generated = data.get("generatedAt")
    require(integer(generated, 0, now + 300) and type(data.get("libraryTruncated")) is bool)
    for name, limit in (("favorites", 120), ("resume", 12)):
        rows = data.get(name)
        require(isinstance(rows, list) and len(rows) <= limit)
        seen = set()
        for row in rows:
            identity = key(row)
            require(identity not in seen and label(row.get("title")))
            seen.add(identity)
            if name == "favorites":
                status = row.get("status")
                require(status is None or (isinstance(status, str) and status in STATUSES))
                require(integer(row.get("unread"), 0, 1_000_000))
                require(row.get("total") is None or integer(row["total"], 0, 1_000_000))
                require(row.get("checkedAt") is None or integer(row["checkedAt"], 0, generated + 300))
            else:
                require(integer(row.get("partID"), 1, 2_147_483_647) and label(row.get("partLabel")))
                require(row.get("percent") is None or integer(row["percent"], 0, 100))
                require(integer(row.get("updatedAt"), 0, generated + 300))
    return data

def read_one(path, device, now):
    flags = os.O_RDONLY | getattr(os, "O_NOFOLLOW", 0) | getattr(os, "O_NONBLOCK", 0)
    require(not path.is_symlink())
    fd = os.open(path, flags)
    try:
        info = os.fstat(fd)
        require(stat.S_ISREG(info.st_mode) and info.st_size <= MAX_BYTES)
        with os.fdopen(fd, "rb") as stream:
            fd = -1
            content = stream.read(MAX_BYTES + 1)
        require(len(content) <= MAX_BYTES)
        return validate(json.loads(content, object_pairs_hook=unique_pairs), device, now)
    finally:
        if fd >= 0:
            os.close(fd)

def latest(folder, now):
    candidates = []
    devices = set()
    for path in Path(folder).iterdir():
        name = path.name
        if not (name.startswith(PREFIX) and name.endswith(".json")):
            continue
        try:
            device = uuid.UUID(name[len(PREFIX):-5])
        except ValueError:
            continue
        require(device not in devices and len(devices) < 12)
        devices.add(device)
        candidates.append(read_one(path, device, now))
    require(len({x["scope"] for x in candidates}) <= 1)
    valid = [x for x in candidates if now - x["generatedAt"] <= DISPLAY]
    return min(valid, key=lambda x: (-x["generatedAt"], x["deviceID"].upper())) if valid else None

def updates(data):
    return sorted((x for x in data["favorites"] if x["unread"] > 0 and x.get("status") != "dropped"),
                  key=lambda x: (-x["unread"], *key(x)))

def favorite_line(row):
    site, _ = key(row)
    status = STATUSES.get(row.get("status"), "Без статуса")
    return f'• {row["title"]} · {SITES[site]} · {status}' + (f' · +{row["unread"]}' if row["unread"] else "")

def format_response(command, data, now):
    if data is None:
        return "Нет актуальной сводки. Открой Yume и обнови Connect."
    age = max(0, (now - data["generatedAt"]) // 60)
    header = f"Yume Connect · {age} мин назад"
    if now - data["generatedAt"] > LIVE:
        header += " (устаревшие сведения)"
    name, *arguments = command.split()
    if name == "/yume":
        lines = [f"Избранное в сводке: {len(data['favorites'])}", f"С обновлениями: {len(updates(data))}",
                 f"Недавние позиции: {len(data['resume'])}", "/yume_continue /yume_updates /yume_library /yume_recommend"]
    elif name == "/yume_continue":
        lines = [f'• {r["title"]} · {SITES[key(r)[0]]} · {r["partLabel"]}' +
                 (f' · {r["percent"]}%' if r.get("percent") is not None else "") for r in data["resume"][:5]]
    elif name == "/yume_updates":
        lines = [favorite_line(r) for r in updates(data)[:8]]
    elif name == "/yume_library":
        selected = data["favorites"]
        if arguments:
            selected = [r for r in selected if r.get("status") == arguments[0]]
        lines = [favorite_line(r) for r in selected[:8]]
        if len(selected) > 8:
            lines.append(f"Показано 8 из {len(selected)} в сводке.")
    else:
        picks = [r for r in updates(data) if r.get("status") != "done"] + [r for r in data["favorites"] if r.get("status") == "planned"]
        seen = set()
        lines = []
        for r in picks:
            if key(r) in seen:
                continue
            seen.add(key(r))
            lines.append(favorite_line(r) + (" — есть обновления" if r["unread"] else " — в планах"))
            if len(lines) == 5:
                break
    if data["libraryTruncated"]:
        lines.append("Сводка ограничена 120 избранными тайтлами.")
    # Plain text, with no markup or provider link. Stay comfortably under Telegram's limit.
    text = header + "\n" + ("\n".join(lines) if lines else "Пока ничего нет.")
    return text if len(text.encode("utf-16-le")) // 2 <= 3500 else text[:1600] + "\n…"

def handle_owner_command(text, folder, *, owner_verified=False, now=None):
    """Return reply text or None. Caller owns authentication and delivery."""
    if owner_verified is not True or not isinstance(text, str) or len(text) > 100:
        return None
    parts = text.strip().split()
    if not parts or parts[0] not in COMMANDS:
        return None
    if len(parts) != 1 and not (parts[0] == "/yume_library" and len(parts) == 2 and parts[1] in STATUSES):
        return "Команда не поддерживается. Доступны только запросы сводки (без изменений библиотеки)."
    now = int(time.time()) if now is None else now
    try:
        return format_response(" ".join(parts), latest(folder, now), now)
    except (OSError, ValueError, UnicodeError, TypeError, RecursionError):
        return "Не удалось безопасно прочитать сводку. Проверь личную папку Yume Connect."

def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("folder", type=Path)
    parser.add_argument("command", nargs="+")
    args = parser.parse_args()
    # Local CLI requires OS access to the private folder. No messaging credentials.
    result = handle_owner_command(" ".join(args.command), args.folder, owner_verified=True)
    if result is None:
        parser.error("Use /yume, /yume_continue, /yume_updates, /yume_library [status], or /yume_recommend")
    print(result)

if __name__ == "__main__":
    main()
