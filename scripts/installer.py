#!/usr/bin/env python3
"""Render the bootstrap installer and the identical on-router updater."""
from pathlib import Path
import sys

base = Path(__file__).resolve().parent.parent
pem = (base / "root/usr/share/telegram-bot/keys/telegram-bot.pem").read_text("ascii").strip()
if not (pem.startswith("-----BEGIN PUBLIC KEY-----\n") and pem.endswith("\n-----END PUBLIC KEY-----")):
    raise ValueError("Invalid public key")
source = (base / "scripts/installer.sh.in").read_text("ascii")
if source.count("@PUBLIC_KEY@") != 1:
    raise ValueError("Missing key marker")
out = Path(sys.argv[1])
out.write_text(source.replace("@PUBLIC_KEY@", pem), encoding="ascii")
out.chmod(0o755)
