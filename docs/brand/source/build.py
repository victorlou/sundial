#!/usr/bin/env python3
"""Build ../brand-sheet.html from the template, the settled icons and the palette.

Run: python3 source/build.py   (from docs/brand/)
- <!--ICONS--> becomes <template id="icon-NAME"> for icons/*.svg and <template id="glyph-NAME"> for icons/glyphs/*.svg.
- <!--DATA--> becomes `const DATA = <palette.json>`.
"""
import pathlib

src = pathlib.Path(__file__).parent
root = src.parent


def templates(folder, prefix):
    return [f'<template id="{prefix}-{p.stem}">{p.read_text().strip()}</template>' for p in sorted(folder.glob("*.svg"))]


blocks = templates(root / "icons", "icon") + templates(root / "icons" / "glyphs", "glyph")
page = (src / "brand-sheet.template.html").read_text()
page = page.replace("<!--ICONS-->", "\n".join(blocks))
page = page.replace("<!--DATA-->", f"<script>const DATA = {(src / 'palette.json').read_text()};</script>")
(root / "brand-sheet.html").write_text(page)
print(f"wrote brand-sheet.html with {len(blocks)} SVGs")
