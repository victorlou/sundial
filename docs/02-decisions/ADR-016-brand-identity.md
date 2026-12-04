# ADR-016 — Brand identity

**Status:** Accepted (2026-12-04). Settled 2026-11-04 and revised 2026-12-04 after an independent review.
**Current truth:** [09-brand.md](../09-brand.md). This ADR records only *why*.

## Context

- Sundial had no logo, palette, or type, and the app icon was a placeholder.
- The app is calm by design ([ADR-015](ADR-015-visual-language.md), [08 §1](../08-design.md#1-principles)), and has no clock times (01, non-goals). The brand should say the same.
- Adults and kids share the app, so it has to be grown-up but kind.
- The exploration ran in ten rounds. Its working files were kept outside the repository; this ADR records what they decided.
- An independent review after round 7 found that the mark could read as a clock or timer, and found contrast and small-size problems. Rounds 8 to 10 fixed them.

## Decisions

| # | Question | Options | Decision |
|---|---|---|---|
| BR-1 | Direction | A. Sunny Side · **B. Quiet Hours** · C. Day Fan | **B.** A sundial seen from above: a ring for the day, a bead for the sun, a fixed shadow, and no numbers. C was dropped after round 1. B beat A once each was paired with a moon for the dark icon (round 2). |
| BR-2 | Palette | B in six palettes, among them **Dusk Blue** and Sage & Ochre (second) | **Dusk Blue.** A slate blue with an apricot sun on cool mist, and a dark mode that reads as a natural night sky. Five variations on it (round 4) changed nothing. |
| BR-3 | Light icon ground | Eight grounds, among them **Clear sky**, dusk blue, and paper | **Clear sky** (`#5282CC`, set in round 8). Dusk blue works as a shadow, not a ground. Paper is too quiet on a home screen. |
| BR-4 | Dark icon | The same mark with a sun-coloured bead · **a moon bead** · bluer grounds · a blue or grey ring · a warm moon · a wider gap on dark only | **Night sky ground, Starlight ring, Haze moon** (round 10). A sun-coloured bead doesn't belong to a night icon. Bluer grounds looked wrong on dark home screens. A blue or grey ring and a warm moon were weaker. The gap stays 32 on both icons. |
| BR-5 | The mark inside the app | The app icon's tile · **the mark without its tile** | **Without the tile** (round 7). A Night sky tile on the Night sky background disappears. The tile is only the app icon. |
| BR-6 | Reading as a clock | **Keep the shape, with a bigger sun and a wider cut-out gap** · a smaller hub · a detached shadow · a ring in four parts | **Bigger sun (r 70) and gap (32)** (round 8). The other changes made the mark more clock-like, not less. Whether people still read it as a clock is an open test ([09 §6](../09-brand.md#6-open-questions)). |
| BR-7 | Type | SF Pro only · **Newsreader for display, SF Pro for text** | **Newsreader for display.** A serif gives the wordmark and large titles character. SF Pro keeps everything you read at its best with Dynamic Type. Newsreader is kept to 22 pt and up ([09 §3](../09-brand.md#3-type)), and scaled with `UIFontMetrics` so it follows Dynamic Type. Where the app uses it is in [08 §2](../08-design.md#2-colour-and-type). |
| BR-8 | Dev icon | **The mark on an orange ground** · the orange placeholder | **The mark on orange.** Recolouring is the brand's only allowed variant, it keeps 06's "orange icon" true, and Dev still looks like the real app. |

## Consequences

- [ADR-015](ADR-015-visual-language.md)'s V-1 takes its accent and neutrals from this palette. Warnings never use the apricot, which stays the sun's.
- Newsreader is bundled with its licence, and titles scale with `UIFontMetrics`, so NFR-07 still holds.
- The final icon is built from layers in Apple's icon tooling, including the tinted and clear looks, which haven't been tested yet ([09 §6](../09-brand.md#6-open-questions)).
- The brand's assets and sheet live in [docs/brand/](../brand/).
