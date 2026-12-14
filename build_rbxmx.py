#!/usr/bin/env python3
"""Packages ScraftPlugin.plugin.luau into a Roblox Studio .rbxmx plugin file."""

from __future__ import annotations

import os
import shutil
from pathlib import Path
from xml.sax.saxutils import escape

BASE = Path(__file__).resolve().parent
SRC = BASE / "ScraftPlugin.plugin.luau"
OUT = BASE / "ScraftPlugin.rbxmx"


def main() -> None:
    luau = SRC.read_text(encoding="utf-8")
    rbxmx = (
        "<?xml version='1.0' encoding='utf-8'?>\n"
        '<roblox xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance" '
        'xsi:noNamespaceSchemaLocation="http://www.roblox.com/roblox.xsd" version="4">\n'
        "\t<External>null</External>\n"
        "\t<External>nil</External>\n"
        '\t<Item class="Folder" referent="RBXSCRAFTFOLDER01">\n'
        "\t\t<Properties>\n"
        '\t\t\t<string name="Name">ScraftPlugin</string>\n'
        "\t\t</Properties>\n"
        '\t\t<Item class="Script" referent="RBXSCRAFTMAIN01">\n'
        "\t\t\t<Properties>\n"
        '\t\t\t\t<string name="Name">Main</string>\n'
        '\t\t\t\t<ProtectedString name="Source">'
        + escape(luau)
        + "</ProtectedString>\n"
        '\t\t\t\t<bool name="Disabled">false</bool>\n'
        '\t\t\t\t<token name="RunContext">0</token>\n'
        "\t\t\t</Properties>\n"
        "\t\t</Item>\n"
        "\t</Item>\n"
        "</roblox>\n"
    )
    OUT.write_text(rbxmx, encoding="utf-8")
    print(f"Built {OUT} ({OUT.stat().st_size} bytes)")

    plugins_dir = Path(os.environ["LOCALAPPDATA"]) / "Roblox" / "Plugins"
    if plugins_dir.exists():
        old_luau = plugins_dir / "ScraftPlugin.plugin.luau"
        if old_luau.exists():
            old_luau.unlink()
        dest = plugins_dir / "ScraftPlugin.rbxmx"
        shutil.copy2(OUT, dest)
        print(f"Installed to {dest}")


if __name__ == "__main__":
    main()
