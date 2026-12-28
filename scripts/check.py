#!/usr/bin/env python3
"""Check source strings, registered translations, ACLs and local documentation links."""
import hashlib
import json
import re
import subprocess
import sys
import tempfile
from pathlib import Path
from urllib.parse import unquote

import catalogs

base = catalogs.base


def check(condition, message):
    if not condition:
        raise ValueError(message)


def main():
    catalogs.main()
    pem = base / "root/usr/share/telegram-bot/keys/telegram-bot.pem"
    subprocess.run(["openssl", "pkey", "-pubin", "-noout", "-in", pem], check=True)
    with tempfile.TemporaryDirectory() as scratch:
        installer = Path(scratch) / "install.sh"
        subprocess.run([sys.executable, base / "scripts/installer.py", installer], check=True)
        subprocess.run(["sh", "-n", installer], check=True)
        installer_hash = hashlib.sha256(installer.read_bytes()).hexdigest()
    key_hash = hashlib.sha256(pem.read_bytes()).hexdigest()
    js = base / "htdocs/luci-static/resources/view/telegram-bot/dashboard.js"
    subprocess.run(["node", "--check", js], check=True)
    strings = set(re.findall(r"tr\('([^']+)'\)", js.read_text(encoding="utf-8")))
    check("_('" not in js.read_text(), "Do not use global LuCI translations in the dashboard")
    for file in (base / "root").rglob("*.json"):
        for item in catalogs.load(file).values():
            strings.update(item[k] for k in ["title", "description"] if k in item)
    template = catalogs.po_pairs(base / "po/templates/telegram-bot.pot")
    check(strings == set(template), f"Update template: {strings ^ set(template)}")
    registry = catalogs.load(base / "locales/index.json")
    docs = {lang["readme"] for lang in registry if lang.get("readme")}
    package = dict(re.findall(r"^PKG_(VERSION|RELEASE):=(\S+)$", (base / "Makefile").read_text(), re.M))
    tag = f"v{package['VERSION']}-r{package['RELEASE']}"
    screenshot_widths = set()
    for lang in registry:
        if lang.get("po"):
            po = base / "po" / lang["po"] / "telegram-bot.po"
            subprocess.run(["msgfmt", "--check", "-o", "/dev/null", po], check=True)
            pairs = catalogs.po_pairs(po)
            check(set(pairs) == strings and all(pairs.values()), f"Incomplete translation: {po}")
    for name in docs:
        body = (base / name).read_text(encoding="utf-8")
        check(f"/releases/download/{tag}/install.sh" in body, f"Update installer URL in {name} to {tag}")
        check(installer_hash in body and key_hash in body, f"Stale installation checksums in {name}")
        links = set(re.findall(r"\]\(([^)]+)\)", body))
        check(docs - {name} <= links, f"Missing language link in {name}")
        for url in links:
            if not url.startswith(("https://", "#")):
                path = (base / unquote(url.split("#")[0])).resolve()
                check(base in path.parents and path.exists(), f"Invalid link in {name}: {url}")
                if path.suffix == ".png" and path.parent == base / "docs/images":
                    with path.open("rb") as image:
                        header = image.read(24)
                    check(header.startswith(b"\x89PNG\r\n\x1a\n\x00\x00\x00\rIHDR"), f"Invalid screenshot: {url}")
                    screenshot_widths.add(int.from_bytes(header[16:20], "big"))
    check(len(screenshot_widths) == 1, f"Use the same screenshot width across READMEs: {screenshot_widths}")
    acl = catalogs.load(base / "root/usr/share/rpcd/acl.d/luci-app-telegram-bot.json")
    group = acl["luci-app-telegram-bot"]
    for scope, methods in [("read", ["settings", "status", "devices", "logs"]),
                           ("write", ["save", "test", "send_report", "set_tracking", "check_update", "install_update"])]:
        check(group[scope] == {"ubus": {"luci.telegram_bot": methods}}, f"Review {scope} ACL")
    print(f"PASS {len(strings)} LuCI strings, {len(registry)} locales, documentation links and RPC access")


if __name__ == "__main__":
    main()
