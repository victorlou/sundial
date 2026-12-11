# 08 — Design

**Status:** Draft (2026-12-04). Today and the task editor are built (2026-12-06), and Tasks (history) and Settings too (2026-12-11). The choices that had real alternatives are in [ADR-015](02-decisions/ADR-015-visual-language.md). The palette (V-1) and the warning look (V-2) are still proposed and open to change. The logo, the brand palette, and type are in [09-brand](09-brand.md).
**Scope:** the P1 screens ([05](05-roadmap.md#p1--solo-mvp-l)): Today, the task editor, Tasks (history), and Settings. Later phases get constraints only ([§10](#10-later-phases-constraints-only)).

Behaviour (what's due, warning levels, order, streaks) is defined in [03-domain-model](03-domain-model.md). This file sets the rules and the state language every screen follows. Layout, sizes, spacing, timings, and exact SF Symbols are decided while building, and the code is their one place.

---

## 1. Principles

- **A calm dial.** Quiet cool neutrals, one accent, and type does the work. Plain SwiftUI and system components. The sun appears in the Today header (where it becomes a moon in dark mode, §4) and in the brand mark ([09 §4](09-brand.md#4-mark-and-app-icon)).
- **Colour is rare.** One accent, one warm note (the apricot sun, which is decoration only), and one warning colour, `warnSevere`, for the severe level only. Milder levels use shape and words, not colour (§3). The only other colour is the system's red for destructive buttons.
- **Never colour alone** (WCAG 1.4.1). Every state also has a word or a shape, and VoiceOver reads the same words (NFR-07).
- **Plain and kind copy.** State the facts, with no guilt: "2 days late", "Skipped", "Back Sat", "Nothing due today." No exclamation marks, and no jokes in warnings.
- **Dynamic Type everywhere.** No fixed row heights. At accessibility sizes, trailing tags wrap under the title.
- Follows the system light/dark setting by default. Settings can pick Light or Dark instead, for that device only (FR-63, §7).

## 2. Colour and type

Each token has a light and a dark value, defined in code (`Palette` in the Features package). Text needs 4.5:1, and marks and control outlines need 3:1, against the surface they sit on. Brand colours and their contrast are in [09 §2](09-brand.md#2-colour); this table maps them to roles and adds the one state colour that isn't part of the brand.

| Token | Used for | Value |
|---|---|---|
| `background`, `surface` | Screens; cards and rows | 09's Background and Surface |
| `label`, `secondaryLabel` | Text; secondary text, dimmed rows, the mild and strong marks and tags | 09's Text and Secondary text |
| `separator` | Hairlines | 09's Hairline |
| `ring` | The empty tick circle (at least 3:1) | Same as `secondaryLabel` |
| `accent` | Ticks, buttons, the travelled part of the sun's path, done cells in the history grid | 09's Accent |
| `onAccent` | The check on a done item, and text on accent fills | 09's Text on accent |
| `sun` | The header sun, and the moon in dark mode. **Decorative**: the text next to it carries the meaning. | 09's Sun (light), Moon (dark) |
| `warnSevere` | The severe mark and tag text, and nothing else | `#B42318` light, `#FF6B61` dark: 6.0 on background and 6.6 on surface (light), 6.6 and 5.9 (dark) |
| `missed` | The missed mark in the history grid | Same as `secondaryLabel` |

Custom neutrals lose what the system adapts for free, so the ones that carry meaning also get an Increase Contrast variant. The others already pass with room to spare.

| Token | Increase Contrast, light | Increase Contrast, dark |
|---|---|---|
| `secondaryLabel` (and `ring`, `missed`) | `#3D4654`: 8.7 on background, 9.5 on surface | `#C4CCD9`: 11.4 on background, 10.1 on surface |
| `separator` | `#B8C0CC`: 1.7 on background, 1.8 on surface (decorative) | `#3A4566`: 1.9 on background, 1.7 on surface (decorative) |
| `accent` | `#2E4670`: 8.6 on background, 9.4 on surface; `onAccent` is 9.4 on it | `#B4C8EA`: 10.9 on background, 9.6 on surface; `onAccent` is 10.9 on it |

**Type:** Newsreader ([09 §3](09-brand.md#3-type)) for large titles only, such as Today's weekday, the Tasks title, and a task's name on its detail screen. It's scaled with `UIFontMetrics`, so it follows Dynamic Type. Everything else is SF Pro through system text styles.

## 3. Item states

The tick circle at the start of the row carries the state, and a trailing tag says it in words.

| State | Circle | Tag | VoiceOver |
|---|---|---|---|
| Open | Empty, in `ring` | none | "Floss, not done" |
| Overdue, **mild** | A small dot | "1 day late", secondary | "Descale kettle, 1 day late, mild" |
| Overdue, **strong** | A half ring | "2 days late", secondary | "…, 2 days late, strong" |
| Overdue, **severe** | A full ring and a `!`, in `warnSevere` | "9 days late", in `warnSevere`, semibold | "…, 9 days late, severe" |
| Done today | Filled `accent` with a check in `onAccent`; the row dims | none | "Make coffee, done" |
| Skipped today | A skip mark, secondary; the row dims | "Skipped" | "Stretch, skipped" |
| Snoozed | Hidden from its slot (FR-06), listed in the snoozed footer (§4) | "Back Sat" | "Change sheets, snoozed, back Saturday" |

- The level comes from the engine (`WarningLevel`, [03 §5.7](03-domain-model.md#57-warning-level-fr-05)). The tag counts `daysOverdue`.
- Only severe has a colour. Mild and strong differ by the mark's shape and the number of days.
- **Order within a slot** is set by [03 §6](03-domain-model.md#6-today-as-a-function) (DM-26). A ticked or skipped item stays put briefly, so the tick is seen and can be undone, then dims and moves down among the resolved items.

## 4. Today

The app has three tabs: **Today**, **Tasks**, and **Settings**. **+** on Today and Tasks opens the editor (§5).

- **Header:** the weekday as the large title, the date, and the sun's path under them.
- **The sun's path:**
  - It moves left to right as the items Today shows ([03 §6](03-domain-model.md#6-today-as-a-function)) are done or skipped. It shows progress, **not the clock** (the non-goals rule out clock times).
  - No count is shown. Tapping the path shows it briefly after the date (" · 4 of 9"), and VoiceOver always reads "4 of 9 done".
  - The travelled part is in `accent`, which carries the meaning. The sun only marks the position.
  - When everything is resolved, the sun reaches the end (sunset) and the path is solid.
  - The sun is apricot. In dark mode it becomes a full moon in Haze: the same round bead, with only the colour changed, as in the mark and the dark app icon ([09 §2](09-brand.md#2-colour), [§4](09-brand.md#4-mark-and-app-icon)).
  - It stays shallow, so it doesn't push the first slot far down.
- **Slots** are list sections in slot order, Anytime last ([03 §6](03-domain-model.md#6-today-as-a-function)). Each header shows how many are left, or "Done". A slot with nothing today is hidden. Tapping a header collapses the slot until the next day.
- **Rows:** the circle, the optional icon (§5), the title, and the tag. Tapping a row opens the task's detail (§6).
- **Actions** (each one is also a VoiceOver custom action):

| Gesture | Does |
|---|---|
| Tap the circle | Done. Tap again to undo (FR-03). On a skipped item, it undoes the skip. |
| Swipe | **Skip**, and **Snooze** where [03 §5.8](03-domain-model.md#58-snooze-r5) allows it |
| Long-press | Menu: Done, Skip, Snooze, Edit, History |

- **Snooze** offers Tomorrow, 3 days, 1 week, or a custom number of days (FR-06).
- **Snoozed footer:** one quiet line after the last slot, with a `zzz` symbol and the count. It expands to list each item with when it's back and *Unsnooze*. It's hidden when nothing is snoozed.
- **Empty states** say plainly what's true: "Nothing here yet." with an **Add a task** button, "Nothing due today.", and "All done for today." with the sun at the end of its path.
- If the optional streak-repair card from [03 E5](03-domain-model.md#e5--travel-and-the-day-boundary) is built, it's a single dismissible row above the first slot.

## 5. Task editor

- **A sheet with one form**, opened by **+** or by *Edit*. The **Kind** comes first ([03 §5.6](03-domain-model.md#56-presets-ui-names-only-the-user-can-adjust-any-preset)): each option has a one-line explanation and prefills the rest, so a preset is only a starting point. Kinds are UI names only, so when editing, the form shows the kind that matches the task, or *Custom* if none does.
- **Repeat** adapts to the pattern ([03 §5.1](03-domain-model.md#51-patterns)). Weeks run Sunday to Saturday (DM-23). *Starts* shows only for every 2 or more, where it sets which days the task lands on. Floating kinds ask "When did you last do it?", which sets the seed ([03 §2.7](03-domain-model.md#27-ruleversion-what-makes-occurrences-exist)); it defaults so the task is due today, and it's asked only until the task has a completion or skip, since the engine counts from those after that.
- **Slots:** pick several, or one where DM-04 allows only one, with a line saying why.
- **If missed** uses plain names: *Let it go* (vanish), *Count as missed* (markMissed), *Carry over*. Where DM-04 fixes it, it's shown locked.
- **Icon:** optional, from a curated set of SF Symbols ([03 §2.6](03-domain-model.md#26-task-the-definition-fields-merge-last-writer-wins-per-adr-007)).
- Validation errors appear inline under their field, in secondary text, not in warning colours.
- When editing, the form says that changes apply from today and past days stay as they were (FR-18). *Archive* isn't destructive, because history is kept; it asks once, saying so. Moving a task to another slot keeps its streak and history (DM-28).

## 6. Tasks (history)

The Tasks tab is both the task list and History (FR-20, FR-21).

- **List:** each task shows its schedule and its stat, if [03 §5.9](03-domain-model.md#59-streaks-and-averages-fr-21) gives it one (a streak or an average interval). Archived tasks are in a collapsed section at the end.
- **Detail:** the title, the schedule, the stat, then a grid of the last 16 weeks with one column per week and Sun–Sat rows (DM-23). Done is `accent`, "some slots" is half-filled (DM-13), skipped is an outline, and missed is a slash in `missed`. What each day reads as is in [03 §5.11](03-domain-model.md#511-history-and-backfill-fr-20-fr-21); every other day is a plain cell. Below it, **Recent** lists the latest actions, newest first, including snoozes and undone ones (FR-20).
- **Backfill:** a cell that can be backfilled ([03 §5.11](03-domain-model.md#511-history-and-backfill-fr-20-fr-21)) opens a menu with Done and Skip, or Undo. With several slots, the menu has a section per slot.
- **VoiceOver:** each day in the backfill window is its own element ("Tue Oct 27, done"). Older weeks read as one summary each ("Week of Oct 4, 6 of 7 done").

## 7. Settings

A standard grouped list: slots (FR-02), the appearance (FR-63), the day boundary (FR-19, explained in one line), and the version and build for TestFlight reports.

- **Slots:** tap a slot to rename it. Drag to reorder, or use Edit. Removing one asks first, then archives it: its tasks show under Anytime with their history ([03 §5.2](03-domain-model.md#52-which-lanes-exist-on-date-d), DM-19). Anytime can be renamed, but it stays last and can't be removed ([03 §2.5](03-domain-model.md#25-slot)). New slots go after the others, before Anytime.
- **Appearance:** System, Light, or Dark, with System the default (FR-63). It's kept on the device, not on the profile, so each device can differ and it never syncs.
- **Day start:** a picker of whole hours. A day start set some other way, not on the hour, is kept and shown as its own choice.

## 8. Motion and haptics

- Light and quick. A success haptic on tick, a soft one on skip and snooze, and one stronger success when the last item of the day is resolved.
- The sun eases along its path, and the path turns solid when everything is resolved.
- Every animation has a Reduce Motion version: a crossfade or an instant change.
- No sounds and no confetti. Celebrations are FR-52, P4.

## 9. App icon

The app icon is the brand mark, with a Dev variant on orange: see [09 §4](09-brand.md#4-mark-and-app-icon).

## 10. Later phases: constraints only

P1 choices mustn't block these. They aren't designed here.

- **Board and kid mode (FR-47, FR-50, NFR-07 large targets):** rows size from Dynamic Type metrics, with no fixed heights, so a board can scale them up. Board columns reuse the same slot sections ([03 §2.5](03-domain-model.md#25-slot)).
- **Merged Today and shared tasks (FR-46, domain model C2):** the row keeps room for a second line, such as "done by Alice" or assignee avatars, next to the tag.
- **Avatar colours (03 §2.2):** when the picker is built, its colours leave out reds near `warnSevere` and the apricot kept for the sun.
- **Celebrations (FR-52):** the sun reaching the end of its path at "all done" is the hook. P1 has only the haptic.
