# Decisions — index

**Status:** ADR-001 to 016 accepted: 001 to 010 on 2026-09-25, 011 on 2026-09-29, 012 on 2026-09-30, 013 on 2026-10-07, 014 on 2026-10-19, 015's V-3 and V-4 on 2026-10-31 (its V-1 and V-2 are still proposed), and 016 on 2026-12-04. To change a decision, write a new ADR that supersedes it. Accepted ADRs only get editorial fixes.

| ADR | Decision | Options | Accepted | Hinges on |
|---|---|---|---|---|
| [001](ADR-001-persistence-and-sync.md) | Persistence and sync | A. SQLiteData + CloudKit<br>**B. PowerSync + Supabase**<br>C. Firestore | **B**, and 1b = (i): PowerSync in local-only mode from P1 | R3 + R4: an existing sync tool *and* server-enforced permissions |
| [002](ADR-002-hosting-and-cost.md) | Hosting and cost | **A. Free tiers**<br>B. Supabase Pro<br>C. VPS | **A now, B later**, plus a nightly `pg_dump` to S3 | R2: $10 now, easy to pause |
| [003](ADR-003-identity-model.md) | Identity | **A. Member-centric**<br>B. Account-centric<br>C. Device-centric | **A** | B3, and Sign in with Apple being unavailable under 13 |
| [004](ADR-004-sharing-and-permissions.md) | Sharing and permissions | **A. Personal + household scopes**<br>B. Per-list sharing<br>C. Household only | **A**, with capabilities instead of roles | C1, C2 |
| [005](ADR-005-recurrence-engine.md) | Recurrence engine | A. Materialize<br>**B. Compute on read**<br>C. Hybrid | **B** | Floating schedules, editing history safely |
| [006](ADR-006-day-boundary-and-time-zones.md) | Day boundary and time zones | **A. Logical day stored on each event**<br>B. Home time zone<br>C. Instants only | **A** | D5: the simplest option that keeps history stable |
| [007](ADR-007-events-and-conflicts.md) | Completions and conflicts | A. Mutable, last writer wins<br>**B. Append-only events**<br>C. Event sourcing | **B** | Offline ticks, undo, stats, and the ledger |
| [008](ADR-008-app-structure.md) | App structure | A. Single target<br>**B. SPM packages + `@Observable`**<br>C. B + TCA | **B** | A1: learnable, with enforced boundaries |
| [009](ADR-009-gamification-scope.md) | Gamification | A. Celebrations<br>**B. + points ledger and rewards**<br>C. + game layer | **A in P4, B in P5, C not planned** | F1 |
| [010](ADR-010-household-membership-lifecycle.md) | Household membership lifecycle | A. Owner role + `createdBy`<br>**B. Profile + Membership + capabilities**<br>C. Optional household | **B**, plus HH-01 to HH-07 | Joining and leaving must keep history and personal data intact |
| [011](ADR-011-data-deletion-and-retention.md) | Data deletion and retention | A. Hard-delete now<br>**B. Soft-delete + purge**<br>C. Soft-delete forever | **B**, 30 days for account deletion, 180 days otherwise | Recover from mistakes without breaking privacy law |
| [012](ADR-012-environments-and-release.md) | Environments and release | A. Local + Prod<br>**B. Local + Dev + Prod**<br>C. + staging | **B**, separate app variants, Xcode Cloud from P2, TestFlight for the family | Real devices for testing, without risking family data |
| [013](ADR-013-board-review-amendments.md) | Board review amendments | **A. One ADR for all amendments**<br>B. One ADR per amended ADR<br>C. Edit the accepted ADRs | **A**: amends 001, 002, 003, 004, 007, 008, 010, 011, and 012, one row per change (AM-01 onward) | Accepted ADRs are never rewritten |
| [014](ADR-014-p0-spike-outcomes.md) | P0 spike outcomes | S1 open check: **X. The connector skips queued household and membership entries**<br>Y. Local-only tables until sign-in.<br>S2 open check: **A. The streams look up the chain**<br>B. Profile and household as JWT claims | **S1 and S2 passed, so 001 and 1b (i) stand**, with **X** and **A**, and three S2 fixes: other members' profiles in their own client table, a 0-row `PATCH` rejected, and scope copied from the task by the server | Writes made before sign-in upload at the first `connect()`. The streams follow membership changes within a second, with no custom claims. |
| [015](ADR-015-visual-language.md) | Visual language | V-1 palette: A. Slate-blue accent, warm hues for warnings<br>B. Marigold accent<br>C. Per-task colours<br>**D. Brand palette, red for severe only**<br>V-2 warnings: **A. Late tag + growing mark**<br>B. Fill bar<br>C. Catch-up section | **D** for V-1 and **A** for V-2 to V-4 (V-1 and V-2 proposed, V-3 and V-4 accepted): the brand's palette with colour only at severe (V-1), with task icons as SF Symbol names (V-3) and Today's order within a slot in the domain (V-4, DM-26) | FR-05's three levels must read at a glance and without colour (WCAG 1.4.1, NFR-07) |
| [016](ADR-016-brand-identity.md) | Brand identity | Direction: A. Sunny Side<br>**B. Quiet Hours**<br>C. Day Fan<br>Palette: **Dusk Blue**<br>Sage & Ochre, and others | **B in Dusk Blue**: a sundial mark seen from above, a Clear sky icon by day and a Night sky icon with a moon by night, Newsreader for display and SF Pro for text, and Dev as the mark on orange (BR-1 to BR-8) | Calm and unhurried, with no clock times, and grown-up but kind for a shared household |

## How they fit together

```mermaid
flowchart LR
  subgraph Device["iPhone / iPad"]
    UI["Features<br/>(SwiftUI + @Observable)"] --> Dom["Domain<br/>(pure models + recurrence engine)"]
    Data["Data<br/>(repositories)"] --> Dom
    Data --> PS[("PowerSync SQLite<br/>+ upload queue")]
  end
  PS <-- "sync streams<br/>(download)" --> PSS["PowerSync Service"]
  PS -- "upload handler<br/>(REST/RPC)" --> SB[("Supabase Postgres<br/>RLS + functions")]
  SB -- "logical replication" --> PSS
  SB -. "nightly pg_dump" .-> S3[("S3 backup")]
```

The full architecture is in [04-architecture.md](../04-architecture.md).
