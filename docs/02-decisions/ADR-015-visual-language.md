# ADR-015 — Visual language

**Status:** Partly accepted (2026-10-31). **V-3 and V-4 are accepted**, because 03 and `TodayBuilder` rely on them. **V-1 and V-2 are proposed** and open to change while the P1 screens are explored; this line changes when they settle. V-1 and V-2 were revised on 2026-12-04 to fit the brand ([ADR-016](ADR-016-brand-identity.md)).
**Current truth:** [08-design.md](../08-design.md). This ADR records only *why*.

## Context

- The P1 screens (Today, the task editor, History) are next ([05](../05-roadmap.md#p1--solo-mvp-l)). Until now, nothing visual had been decided.
- The main visual problem is FR-05: carried-over items need a warning that grows through three levels ([03 §5.7](../03-domain-model.md#57-warning-level-fr-05)), next to the done, skipped, and snoozed states.
- NFR-07 (Dynamic Type and VoiceOver) and WCAG 1.4.1: no state can depend on colour alone.
- The owner chose a calm personality and plain, kind copy. The references were Ripples (calm, history grids, a satisfying check-in) and Streaks (bold progress).
- The brand ([ADR-016](ADR-016-brand-identity.md), [09](../09-brand.md)) sets the palette: a dusk blue accent, cool neutrals, and an apricot sun.
- The Dev variant already has an orange icon ([06 §1](../06-environments-and-release.md#1-environments)).

## Decisions

| # | Question | Options | Decision |
|---|---|---|---|
| V-1 | Accent and palette | A. Slate-blue accent, warm hues kept for warnings · B. Marigold accent, with warnings in rust and red · C. A colour per task · **D. The brand palette, with red for the severe level only** | **D.** The brand settled the accent and neutrals. A was chosen before the brand existed: its amber → orange → red ramp sits too close to the apricot sun, and puts more colour on Today than a calm brand wants. In D, mild and strong rely on the mark's shape and the tag (V-2), and red stays rare enough to mean something. B puts orange warnings next to an orange-ish accent and the orange Dev icon. C makes warnings compete with every task's colour, and adds a field to Task. |
| V-2 | How warning levels look | **A. A "N days late" tag on every overdue item, plus a mark on the tick circle that grows with the level** · B. A Tody-style fill bar under the title · C. A "Catching up" section at the top of Today | **A**, with colour at the severe level only (V-1). Words carry the meaning, so it meets WCAG 1.4.1 and VoiceOver reads it (NFR-07), and the mark's shape makes the level easy to scan. B adds a row to every overdue item and still needs the words. C breaks Today's grouping by slot ([03 §6](../03-domain-model.md#6-today-as-a-function)). |
| V-3 | What a task's optional `icon` is | **A. An SF Symbol name, from a curated set** · B. An emoji · C. No icon in P1 | **A.** Symbols take the palette's tint, scale with Dynamic Type, and stay calm. Colourful emoji would fight the warning colours. Emoji stay for profile avatars ([03 §2.2](../03-domain-model.md#22-profile-the-identity-it-moves-between-households)). |
| V-4 | Where the order of items within a slot is defined | **A. In the domain: by state, then title (DM-26)** · B. The engine sorts by title and the view reorders by state · C. Title order only | **A.** Order is a fact about Today, so 03 §6 owns it, and the P3/P4 board reuses it. B would split the order across two places. C would bury overdue items among open ones. |

## Consequences

- No other screen may use `warnSevere`'s red, and avatar colours leave it out when their picker is built ([08 §10](../08-design.md#10-later-phases-constraints-only)).
- `TodayBuilder` orders items by state and then title (DM-26), using the engine's `WarningLevel`.
- The task's `icon` holds an SF Symbol name ([03 §2.6](../03-domain-model.md#26-task-the-definition-fields-merge-last-writer-wins-per-adr-007)). A public release on another platform would need a mapping, but other platforms are a non-goal (A4).
