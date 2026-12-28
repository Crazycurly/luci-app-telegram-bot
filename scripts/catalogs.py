#!/usr/bin/env python3
"""Validate installed translation assets and embed private UI dictionaries in the dashboard."""
import json
import re
import shutil
import sys
from pathlib import Path

base = Path(__file__).resolve().parents[1]
locales = base / "locales"


def load(path):
    return json.loads(path.read_text(encoding="utf-8"))


def po_pairs(path):
    # All source strings in this project are single-line PO entries.
    raw = path.read_text(encoding="utf-8")
    rows = re.findall(r'^msgid (".+")\nmsgstr (".*")$', raw, re.M)
    pairs = {json.loads(k): json.loads(v) for k, v in rows}
    if len(rows) != len(pairs):
        raise ValueError(f"Duplicate strings in {path}")
    return pairs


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
    dictionaries = {}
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
        if code == "en" or lang.get("po"):
            messages = po_pairs(base / "po" / lang["po"] / "telegram-bot.po") if lang.get("po") else {}
            dictionaries[code] = {"name": lang["name"], "messages": messages}
    if "en" not in codes:
        raise ValueError("English fallback missing")
    if dest:
        js = dest.parent / "htdocs/luci-static/resources/view/telegram-bot/dashboard.js"
        marker = "/* @telegram-ui */ {}"
        source = js.read_text(encoding="utf-8")
        if source.count(marker) != 1:
            raise ValueError("Missing dashboard dictionary marker")
        payload = json.dumps(dictionaries, ensure_ascii=False, separators=(",", ":"))
        js.write_text(source.replace(marker, payload), encoding="utf-8")


if __name__ == "__main__":
    main()
