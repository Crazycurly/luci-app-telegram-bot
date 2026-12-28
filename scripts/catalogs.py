#!/usr/bin/env python3
"""Validate installed translation assets and build LuCI catalogs in the APK."""
import json
import re
import shlex
import shutil
import subprocess
import sys
from pathlib import Path

base = Path(__file__).resolve().parents[1]
locales = base / "locales"


def load(path):
    return json.loads(path.read_text(encoding="utf-8"))


def params(template):
    pattern = r"\{([a-z]+)\}"
    if re.search(r"[{}]", re.sub(pattern, "", template)):
        raise ValueError(f"Malformed placeholder in {template!r}")
    return sorted(re.findall(pattern, template))


def main():
    dest = Path(sys.argv[1]) if len(sys.argv) > 1 else None
    catalog = load(locales / "index.json")
    reference = load(locales / "en.json")
    codes = set()
    if dest:
        target_dir = dest / "usr/share/telegram-bot/locales"
        shutil.copyfile(locales / "index.json", target_dir / "index.json")
    registrations = ["#!/bin/sh", "# Register translations without changing the active language."]
    for lang in catalog:
        code = lang["code"]
        if not re.fullmatch(r"[a-zA-Z0-9-]+", code) or code in codes:
            raise ValueError(f"Invalid or repeated locale: {code}")
        codes.add(code)
        path = locales / (code + ".json")
        data = load(path)
        if dest:
            shutil.copyfile(path, target_dir / path.name)
        if data.keys() != reference.keys():
            raise ValueError(f"Message keys differ in {code}")
        for key, text in data.items():
            if not text.strip() or params(text) != params(reference[key]):
                raise ValueError(f"Invalid template: {code}/{key}")
        if not lang.get("po"):
            continue
        alias = lang["lmo"]
        if not re.fullmatch(r"[a-z0-9-]+", alias):
            raise ValueError("Invalid LuCI alias")
        po = base / "po" / lang["po"] / "telegram-bot.po"
        if not po.exists():
            raise FileNotFoundError(po)
        if dest:
            out = dest / "usr/lib/lua/luci/i18n" / ("telegram-bot." + alias + ".lmo")
            subprocess.run(["po2lmo", po, out], check=True)
            opt = "luci.languages." + alias.replace("-", "_")
            registrations.append(f"uci -q get {opt} >/dev/null || uci set {opt}={shlex.quote(lang['name'])}")
    if "en" not in codes:
        raise ValueError("English fallback missing")
    if dest:
        target = dest / "etc/uci-defaults/90-luci-telegram-i18n"
        target.parent.mkdir(parents=True, exist_ok=True)
        registrations += ["uci commit luci", "exit 0"]
        target.write_text("\n".join(registrations) + "\n")
        target.chmod(0o755)


if __name__ == "__main__":
    main()
