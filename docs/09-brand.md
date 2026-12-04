# 09 — Brand

**Status:** Current (2026-12-04). Settled 2026-11-04 and revised 2026-12-04 after an independent review.
**Why:** [ADR-016](02-decisions/ADR-016-brand-identity.md). **Assets:** [docs/brand/](brand/) (open `brand-sheet.html` in a browser). **How the brand is used on screens:** [08-design](08-design.md).

This file owns the logo, the brand colours, and type. Screens, layout, components, and the one state colour (`warnSevere`) are in 08.

---

## 1. Idea and personality

- **The mark is a sundial seen from above.** The ring is the day, a bead on its edge is the sun, and a slice from the centre is its shadow. There are no numbers, just as the app has no clock times.
- **The shadow is fixed.** It points away from the sun and doesn't move with the time of day.
- **Personality:**
  - **Calm:** never nags or rushes, and missed tasks are no drama.
  - **Unhurried:** parts of the day, not clock times.
  - **Quiet:** lots of space and few colours, with one warm note: the sun.
  - **Trustworthy:** clear and grown-up, but kind enough for kids.
- **Tagline:** none yet (§6).

## 2. Colour

The palette is **Dusk Blue**. Contrast is WCAG 2.x: text needs 4.5:1, and UI shapes need 3:1.

**Light**

| Role | Name | Hex | Contrast |
|---|---|---|---|
| Background | Morning mist | `#F2F4F7` | base |
| Surface | Paper | `#FFFFFF` | |
| Text | Navy ink | `#1B2333` | 14.3 on background, 15.7 on surface |
| Secondary text | Steel | `#556070` | 5.8 on background, 6.4 on surface |
| Accent (fills, controls, done, links) | Dusk blue | `#3D5A8C` | 6.3 on background |
| Text on accent | White | `#FFFFFF` | 6.9 on accent |
| Hairline | Cloud | `#DCE1E8` | decorative |
| Sun | Apricot | `#E39B5B` | 2.1 on background: decoration only |

**Dark**

| Role | Name | Hex | Contrast |
|---|---|---|---|
| Background | Night sky | `#0F1420` | base |
| Surface | Deep sky | `#18202F` | |
| Text | Starlight | `#E9EDF4` | 15.7 on background, 13.9 on surface |
| Secondary text | Haze | `#A2ACBD` | 8.0 on background, 7.1 on surface |
| Accent (fills, controls, done, links) | Periwinkle | `#93AEDB` | 8.2 on background, 7.2 on surface |
| Text on accent | Night sky | `#0F1420` | 8.2 on accent |
| Hairline | Midnight | `#27304A` | decorative |
| Sun | Apricot light | `#F0B27A` | 10.0 on background |
| Moon | Haze | `#A2ACBD` | 8.0 on background |

**Rules:**
- Dusk blue (periwinkle in dark mode) is the only accent, and it also marks things as done: a dusk blue fill with a white check, or periwinkle with a Night sky check.
- Apricot is the one warm note: the sun, and small moments of delight that carry no meaning. Never text, never a status, and never streaks.
- Clear sky and Soft apricot (§4) belong to the app icon only, never the app UI.
- `source/palette.json` holds the same values for the brand sheet. Change both together.

## 3. Type

- **Display: Newsreader** (Google Fonts, SIL Open Font License), bundled with its licence.
  - For the wordmark, and for titles at 22 pt and up, at Regular to Medium.
  - Not for body text or labels.
  - It follows Dynamic Type only when the app scales it with `UIFontMetrics`.
  - Use the optical size that matches the point size (6–72).
- **Wordmark:** "Sundial", Regular 400 in both modes, title case, optical size 72, tracking −0.015 em. One master, for brand uses at large sizes.
- **Text: SF Pro** (the system font) for everything else, with Dynamic Type.

## 4. Mark and app icon

**One mark, recoloured.** In the mark and the app icon, the shape never changes. A variant changes only colours, and whether the bead reads as sun or moon depends only on its colour. The one exception is the moon glyph inside the app, whose bead is a crescent (below).

**Geometry:** the SVGs in [brand/icons/](brand/icons/) are the master, so the exact sizes live there. The rules a redraw must keep:
- A ring for the day, a disc at the centre, a bead on the ring at 10:30, and a 30° shadow from the centre toward 4:30. Flat colours, no gradients.
- The ring is cut away around the bead, and the gap is truly empty, never painted.
- The app icon's ground is a full-bleed square. iOS applies the corner mask.

**App icon** (the tile, for the home screen, Settings, and the App Store only):

| Part | Light (day) | Dark (night) | Dev variant |
|---|---|---|---|
| Ground | Clear sky `#5282CC` | Night sky `#0F1420` | Orange, exact value open (§6) |
| Ring and centre | White `#FFFFFF` | Starlight `#E9EDF4` | As light |
| Shadow | Navy ink `#1B2333` | Periwinkle `#93AEDB` | As light |
| Bead | Soft apricot `#FFC48A` (the sun) | Haze `#A2ACBD` (the moon) | As light, or a lighter bead if apricot doesn't stand out on orange |

- **The Dev variant** is the same mark on an orange ground, so "Sundial Dev (orange icon)" in [06 §1](06-environments-and-release.md#1-environments) stays true, and Dev and Prod can't be confused side by side.
- **The mark without a tile** is used inside the app and in brand material, including the lockup with the wordmark. A Night sky tile on the Night sky background would disappear.
  - Light: navy ring and centre `#1B2333`, dusk blue shadow `#3D5A8C`, apricot bead `#E39B5B`.
  - Dark: starlight ring and centre `#E9EDF4`, periwinkle shadow `#93AEDB`, Haze moon `#A2ACBD`.
- **Glyphs:** one-colour (`currentColor`) sun and moon versions of the mark, for small in-app use. The ring stops short of the bead, so they don't merge at small sizes. The crescent is for in-app moon moments only, never the app icon.
- **Ruled out:** see [ADR-016](02-decisions/ADR-016-brand-identity.md).

## 5. Files

Everything is in [docs/brand/](brand/). The SVGs are flat shapes with no ids or gradients.

| File | What |
|---|---|
| `icons/app-icon-light.svg`, `icons/app-icon-dark.svg` | The app icon, 1024 × 1024, full-bleed |
| `icons/mark-light.svg`, `icons/mark-dark.svg` | The mark without a tile |
| `icons/glyphs/sun.svg`, `icons/glyphs/moon.svg` | 64 × 64, one colour |
| `brand-sheet.html` | This file, shown visually. Built; don't edit it by hand. |
| `source/` | The sheet's template, `palette.json`, and `build.py` |

To change the brand sheet, edit `source/brand-sheet.template.html` or `source/palette.json`, or replace an SVG in `icons/`. Then run this from `docs/brand/`:

```bash
python3 source/build.py
```

## 6. Open questions

1. Test the mark in iOS's tinted and clear icon modes, then build the final icon from layers (ground, ring, shadow, bead) in Apple's icon tooling. Pick the Dev variant's orange and bead there.
2. Outline the wordmark to a vector file, with its tracking, so the app doesn't render Newsreader just for the logo.
3. Show the icon to a few people, including a child, and ask what app it is. The review read the mark as a clock or timer.
4. Check "Sundial" in App Store search, and for trademarks where the app will be released.
5. Where kids meet the brand, and whether that needs anything of its own. Deferred to P4.
6. A tagline. It's needed by the first App Store submission at the latest (the subtitle, up to 30 characters). Until then the lockup is the mark and the wordmark, with no placeholder text.
