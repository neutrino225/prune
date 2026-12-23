# Keyhold & Prune — design

Two small native Mac apps. **Keyhold** locks the keyboard so it can be cleaned.
**Prune** reclaims disk space that developer tooling quietly eats: git
worktrees, Docker, dependency folders, package caches.

Working names; both are easy to change (one string in `project.yml`).

## Shared decisions

| Topic | Decision | Why |
|---|---|---|
| Language / UI | Swift 6, SwiftUI, AppKit only where SwiftUI can't reach (event tap, floating panel) | Native look and behaviour for free |
| Minimum OS | macOS 26 | Machine runs macOS 27; lets us use Liquid Glass and current APIs without fallbacks |
| Project | XcodeGen `project.yml` → `.xcodeproj`, built with `xcodebuild` | Project file stays readable and diffable; `xcodegen` is already installed |
| Sandbox | Off for both | Keyhold needs a global event tap; Prune needs to read and delete across the home folder and run `git` / `docker` |
| Signing | Ad-hoc ("Sign to Run Locally") | Personal use. Consequence: macOS forgets Keyhold's Accessibility grant when the binary changes, so it must be re-granted after each rebuild |
| Dependencies | None | Nothing here needs a third-party package |
| State | `@Observable` models, `@MainActor` UI, work off the main actor in `actor`s / task groups | Swift 6 strict concurrency |
| Layout | `apps/Keyhold`, `apps/Prune`, each self-contained | Two independent builds, two agents, no shared files |

### Design-system rules (both apps)

- System components first: `NavigationSplitView`, `Table`, `Form`, `MenuBarExtra`, `Settings`, `.confirmationDialog`, `.inspector`. No custom chrome, no custom title bars.
- Liquid Glass comes from the system on toolbars, sidebars and sheets. Use `.glassEffect()` only for the one floating surface we draw ourselves (Keyhold's lock HUD). Never glass on content rows.
- SF Symbols only, with hierarchical rendering. Semantic colours (`.primary`, `.secondary`, `Color.accentColor`, `.red` for destructive). No hard-coded hex.
- Text styles (`.largeTitle`, `.headline`, `.body`, `.callout`, `.caption`) rather than point sizes; sizes use `.monospacedDigit()` so columns don't jitter.
- Colour never carries meaning alone: every status has a symbol and a word.
- Light and dark, Increase Contrast, Reduce Motion and Reduce Transparency all respected. Every control has an accessibility label; tables are VoiceOver-navigable.
- Standard menus and shortcuts; every toolbar action also lives in the menu bar.
- Destructive actions: red role, confirmation that states count and size, never the default button.
- Sentence-style capitalisation in body text, title-style for menu items and buttons (Apple HIG).

---

## 1. Keyhold — keyboard lock

### What it does

Hold **both ⌘ keys** and the keyboard stops responding. Clean it. Hold both ⌘
again and it's back. The mouse and trackpad keep working the whole time, which
is also the escape hatch.

### Goals / non-goals

- Goal: locking is instant, obvious, and impossible to get stuck in.
- Goal: invisible when not in use — a menu bar item, no Dock icon, no window.
- Non-goal: locking the trackpad or screen. (Possible later; it removes the escape hatch, so it needs its own design.)
- Anti-goal: any situation where the user has to force-restart to get their keyboard back.

### Behaviour

- Menu bar app (`LSUIElement`). Icon `keyboard`; while locked it becomes `lock.fill` tinted with the accent colour.
- **Trigger:** left ⌘ and right ⌘ both down, nothing else pressed, held for 0.4 s. The hold stops accidental triggers and is short enough to feel immediate. Same gesture unlocks.
- **While locked:** every key down / key up / modifier change / media key is swallowed. A HUD appears in the centre of the active screen.
- **Unlock paths:** both ⌘ again · click "Unlock" on the HUD · menu bar item · optional auto-unlock timer · the app quitting or crashing (the tap dies with the process, so the keyboard returns).
- **Auto-unlock:** Off / 30 s / 1 min / 2 min / 5 min. Default 2 min. A countdown shows on the HUD when set.
- **Feedback:** soft system sound on lock and unlock (toggle), and the HUD counts blocked keystrokes so you can see it working as you wipe.

### Lock HUD

A non-activating floating `NSPanel` hosting SwiftUI, on all Spaces, above
full-screen apps, never taking focus.

```
        ╭───────────────────────────────╮
        │             􀎡                 │
        │       Keyboard Locked         │
        │  Hold both ⌘ keys to unlock   │
        │                               │
        │   128 keystrokes blocked      │
        │   Unlocks in 1:42             │
        │                               │
        │          [ Unlock ]           │
        ╰───────────────────────────────╯
```

- ~320 pt wide, Liquid Glass (`.glassEffect(.regular, in: .rect(cornerRadius: 28))`), spring in / fade out; cross-fade only under Reduce Motion.
- The lock symbol bounces (`.symbolEffect(.bounce)`) on each blocked key — subtle, and it confirms keys are being caught.
- While the user holds both ⌘ to unlock, a thin progress ring fills around the symbol.

### Menu

```
Lock Keyboard                 ⌘ + ⌘
────────────────
Auto-Unlock                    ▸  Off / 30 Seconds / 1 Minute / 2 Minutes ✓ / 5 Minutes
Play Sounds                    ✓
Launch at Login
────────────────
Accessibility Access…          (only shown when not granted)
About Keyhold
Quit Keyhold                      ⌘Q
```

### First run

One small window: what the app does, why it needs Accessibility access
("to see the ⌘ + ⌘ shortcut and to block keys while locked — nothing is
recorded or sent anywhere"), a button that opens the right System Settings
pane, and a live status that flips to a green check the moment access is
granted. Closes itself after that.

### How it works

- `CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap)` for `keyDown`, `keyUp`, `flagsChanged`, and system-defined (type 14, media keys). Callback returns `nil` to swallow while locked, the event otherwise.
- Left vs right ⌘ from `flagsChanged` key codes 55 / 54 (and device-specific flag bits `0x08` / `0x10` as a cross-check).
- `tapDisabledByTimeout` / `tapDisabledByUserInput` → re-enable immediately.
- The tap callback does no allocation or UI work: it updates a small lock-protected state struct and hops to the main actor for UI.
- Permission via `AXIsProcessTrustedWithOptions`; poll once a second while the onboarding window is open.
- Launch at login via `SMAppService.mainApp`.
- Known limits, stated in About: Touch ID / power button, and keys typed into macOS secure password fields, can't be intercepted by any app.

### Structure

```
apps/Keyhold/
  project.yml
  Keyhold/
    KeyholdApp.swift            App entry, MenuBarExtra
    KeyboardLock.swift       @Observable state machine: idle → arming → locked → disarming
    EventTap.swift           CGEventTap wrapper, no UI knowledge
    ChordDetector.swift      Pure logic: both-⌘ hold detection (unit tested)
    LockHUDPanel.swift       NSPanel + positioning
    LockHUDView.swift        SwiftUI HUD
    OnboardingView.swift     Accessibility permission flow
    Permissions.swift        AX trust check, open Settings
    Settings.swift           @AppStorage-backed preferences, login item
    Assets.xcassets          App icon, accent colour
  KeyholdTests/
    ChordDetectorTests.swift
    KeyboardLockTests.swift
```

`ChordDetector` and `KeyboardLock` take a clock and plain values, so the hold
timing, auto-unlock and "another key cancels the chord" rules are tested
without a real event tap.

---

## 2. Prune — developer disk cleaner

### What it does

Scans the places developer tools leave large, forgotten data, shows what each
thing is, how big it is and whether it's safe to remove, and removes what you
tick. Built around what is actually on this machine: nine repos with
worktrees plus Cursor / Codex / Claude worktree folders, a 16 GB Docker disk
image, and ~30 GB across npm, pnpm, bun, cargo, `~/.cache`, `~/Library/Caches`.

### Goals / non-goals

- Goal: one scan answers "where did my disk go" for developer data.
- Goal: nothing with work in it is ever removed by default. Safe things are pre-ticked; anything holding uncommitted or unpushed work is not, and says why.
- Goal: use each tool's own cleanup command where one exists, so its bookkeeping stays correct.
- Non-goals: malware scanning, app uninstaller, memory "optimisation", duplicate finder, menu bar monitor, anything needing root.
- Anti-goal: deleting something that can't be regenerated without the user having seen its name and a warning.

### Window

`NavigationSplitView`, sidebar + detail, with an optional inspector.

```
┌────────────────┬──────────────────────────────────────────────────────────────┐
│ Prune          │  ⟳ Scan                       Clean 14.2 GB…   🔍  ⓘ        │
│                ├──────────────────────────────────────────────────────────────┤
│ 􀎞 Overview     │  Git Worktrees                         31 found · 11.8 GB    │
│                │                                                              │
│ DEVELOPER      │  ☑  Name               Repo        Status         Age   Size │
│ 􀙠 Worktrees 11.8│  ☑  fix-auth-flow      api         ✓ Merged       41d  1.9 GB│
│ 􀤆 Docker    6.1│  ☑  spike-pricing      web-app     ✓ Clean        63d  1.1 GB│
│ 􀐚 Dependencies │  ☐  feat-export        notes       ⚠ 3 uncommitted 2d  880 MB│
│ 􀈕 Caches   14.9│  ☐  wip-onboarding     dashboard   ⚠ Not pushed    9d  640 MB│
│ 􀤋 Xcode     0.2│  ☑  (missing folder)   site        ✓ Prunable      —     0 KB│
│                │                                                              │
│ SYSTEM         │                                                              │
│ 􀈑 App Caches   │                                                              │
│ 􀈕 Large Folders│                                                              │
│                ├──────────────────────────────────────────────────────────────┤
│ 102 GB free    │  6 selected · 4.3 GB                                         │
└────────────────┴──────────────────────────────────────────────────────────────┘
```

- **Sidebar:** categories with reclaimable size as trailing detail text; disk-free summary pinned at the bottom.
- **Toolbar:** Scan (⌘R), Clean (⌘⌫, shows selected size, the window's one prominent button), search, inspector toggle (⌥⌘I).
- **Detail:** a sortable `Table` per category. Checkbox, name, context, status, age, size. Right-click: Reveal in Finder, Copy Path, Open in Terminal.
- **Inspector:** full path, what this is, what removing it costs ("re-downloaded next `pnpm install`"), the exact command that will run.
- **Status vocabulary** — always symbol + word:
  - `checkmark.circle` **Safe** — regenerable or provably merged. Pre-ticked.
  - `exclamationmark.triangle` **Review** — probably fine but has a cost (re-download, rebuild) or is recent. Not pre-ticked.
  - `hand.raised` **Has work** — uncommitted changes, unpushed commits, or data volumes. Not pre-ticked; ticking it asks again at clean time.

### Overview

Large title with total reclaimable, a single stacked capacity bar (used /
reclaimable / free, like Storage in System Settings), then one row per category
with size and a "Review" link. Before the first scan: `ContentUnavailableView`
with a Scan button.

### Categories

**Worktrees.** Find repos under the scan roots (default: auto-detected
`~/projects`, `~/personal_projects`, editable in Settings), run
`git worktree list --porcelain` in each, and also surface worktree folders
owned by tools (`~/.cursor/worktrees`, `~/.codex/worktrees`,
`<repo>/.claude/worktrees`, `<repo>/.worktrees`). Per worktree: branch, size,
last-modified, and status from `git status --porcelain`, `git rev-list @{u}..`
and `git branch --merged <default>`.
- Safe = clean and (merged into the default branch, or folder already missing).
- Review = clean, not merged, untouched > 30 days.
- Has work = dirty, or commits not on any remote.
- Removal: `git worktree remove <path>` (never `--force` unless the user confirmed a Has-work item), then `git worktree prune`. The main checkout is never listed.

**Docker.** Talks to the `docker` CLI (`docker system df -v --format json`).
Rows: dangling images, unused images, stopped containers, build cache, unused
volumes. Volumes are always **Has work**. Removal uses `docker image rm`,
`docker container rm`, `docker builder prune -f`, `docker volume rm`. Header
shows the size of Docker's disk image file and notes it shrinks lazily. If the
daemon isn't running: an empty state with "Open Docker".

**Dependencies & build output.** Inside the scan roots: `node_modules`,
`.next`, `.turbo`, `dist`, `build`, `target` (only beside `Cargo.toml`),
`.venv`, `Pods`, `DerivedData`. Grouped by project. Safe when the project
hasn't been touched in 30+ days, otherwise Review. `dist` / `build` only
count when git-ignored.

**Package caches.** npm, pnpm store, bun, yarn, Homebrew, cargo registry,
pip, uv, Gradle, CocoaPods, Playwright browsers, `~/.cache/*`. One row each
with the tool's icon-less name and size. Uses `pnpm store prune`,
`brew cleanup -s --prune=all`, `npm cache clean --force`, etc. where they
exist; otherwise removes the directory's contents. All Safe.

**Xcode.** DerivedData, Archives (Review), iOS DeviceSupport, simulator
caches, unavailable simulators (`xcrun simctl delete unavailable`).

**App caches.** `~/Library/Caches/*` and `~/Library/Logs/*` per app, largest
first. Review by default; nothing pre-ticked.

**Large folders.** Read-only. The biggest folders in the home directory that
no category owns (`~/.claude`, `~/.cursor`, …) with Reveal in Finder. Prune
doesn't know what's safe inside them, so it doesn't offer to delete.

### Cleaning

1. Clean opens a sheet: count, total size, a per-category breakdown, and a
   separate red-flagged list of any Has-work items with their reason.
2. Regenerable items are deleted outright (moving 10 GB of `node_modules` to
   the Trash frees nothing). A Settings toggle switches plain-folder deletes to
   Move to Trash. Worktrees and Docker always go through their own tool.
3. Progress view per item; failures are collected and shown at the end with
   the tool's actual error text, not swallowed.
4. Summary: "Freed 14.2 GB", then an automatic rescan of affected categories.

### Safety rails (enforced in code, unit tested)

- A path can only be deleted if a scanner produced it in this session; the
  cleaner takes item IDs, not arbitrary paths.
- Hard deny-list regardless: `/`, the home folder itself, `~/Documents`,
  `~/Desktop`, `~/Library` itself, any path outside the home folder, any path
  that is a symlink at delete time, any repo's main working tree.
- Commands run with argument arrays through `Process`, never a shell string.
- Nothing runs as root.

### How it works

```
Scanner (protocol)  ── scan() async throws → [Item]
  WorktreeScanner, DockerScanner, DependencyScanner,
  PackageCacheScanner, XcodeScanner, AppCacheScanner, LargeFolderScanner

Item      id, category, title, subtitle, path?, size, modified, risk, reason, action
Action    .deleteContents(URL) | .delete(URL) | .command(tool, [args]) | .worktreeRemove(repo, path, force)
Cleaner   actor; validates against SafetyPolicy, executes, reports per-item result
DiskSizer allocated-size walk using URLResourceValues, concurrent, cancellable
Shell     async Process wrapper: args array, timeout, captured stdout/stderr
AppModel  @Observable @MainActor: scan state per category, selection, totals
```

Scanners run concurrently in a task group and stream results, so the sidebar
fills in as each finishes. Scans are cancellable.

### Structure

```
apps/Prune/
  project.yml
  Prune/
    PruneApp.swift
    Model/      Item.swift, Category.swift, Risk.swift, AppModel.swift
    Scanning/   Scanner.swift + one file per scanner, DiskSizer.swift, Shell.swift
    Cleaning/   Cleaner.swift, SafetyPolicy.swift
    Views/      RootView, SidebarView, OverviewView, CategoryTableView,
                ItemInspector, CleanSheet, CleanProgressView, SettingsView
    Assets.xcassets
  PruneTests/
    SafetyPolicyTests, WorktreeParserTests, DockerParserTests,
    DependencyScannerTests (temp-dir fixtures), DiskSizerTests
```

### Settings

Scan roots (add / remove folders) · "untouched" threshold (14 / 30 / 60 / 90
days) · Move to Trash instead of deleting · which categories to scan.

---

## Reference-driven refinements (Mobbin)

Mobbin covers iOS and web only, so these are borrowed for structure, not
platform styling. Where this section differs from the text above, this wins.

**Prune — Overview**
- One segmented capacity bar with a legend list directly under it: coloured dot, category name, size right-aligned (stoic local storage, Google One storage).
- Category rows carry a share: name · thin proportional bar · "% of reclaimable" · size (Rocket Money spending table, Copilot Money categories).
- A "Recommended" group of up to three cards, each one concrete safe win with the saving in the copy and a single button: "Remove 6 merged worktrees — frees 3.0 GB  [Review]" (stoic "Remove downloaded media — save up to 13.2 MB").

**Prune — Clean confirmation**
- Title is the question with the count: "Delete 14 Items?" (Shopify, Dropbox).
- Body says the consequence in plain words, one or two sentences: what is gone for good, what will be re-downloaded (Dropbox, Confluence).
- "These items will be deleted" list inside the sheet (AirOps), Has-work items in their own group with the reason.
- The destructive button names the action and count — "Delete 14 Items" — never a bare "OK" / "Clean" (Krea, AirOps). Cancel is the default button.
- No type-to-confirm; the second confirmation is reserved for Has-work items only.

**Prune — Selection**
- Persistent selection summary "6 of 31 selected · 4.3 GB" at the bottom of the table (Plane, Confluence bulk bars).

**Keyhold — Accessibility onboarding**
- A single permission row: icon, "Accessibility", one-line reason, trailing button "Open Settings" that becomes a green check + "Granted" (Craft permission card, Truecaller checklist).
- Under it two short reassurance lines with symbols: "Why it's needed" and "You're in control — remove access any time in System Settings" (Spotify permission primer).
- One primary button only.

## Look and voice (supersedes earlier palette and copy)

The first pass read as generic. The direction now is **minimal and friendly**:
quiet system surfaces, one soft accent, rounded headings, and copy that sounds
like a helpful person rather than a system dialog.

**Colour**
- One accent, iris: `#5856D6` light, `#9DA0FF` dark, set as the asset-catalog AccentColor. Everything tinted uses `Color.accentColor`.
- A "wash" — the accent at 12% — sits behind symbols and inside cards. No other fills, no gradients in the UI, no borders except at Increase Contrast.
- Green, orange and red appear only as status, always with a symbol and a word.

**Type**
- Headings in SF Rounded, semibold (`.system(.title, design: .rounded, weight: .semibold)`). Body, tables and controls stay in standard SF.
- Numbers use monospaced digits.

**Shape and space**
- Cards are 18 pt continuous rounded rectangles filled with the wash. Symbols sit in a soft circular badge. Generous padding; one idea per card.
- One primary button per screen, full width inside its card.

**Voice**
- Say what happens in plain words, second person, present tense: "Lock your keyboard, give it a proper clean, and pick up right where you left off."
- Warm but never cute: no exclamation marks, no jokes, no jargon ("pause your keys", not "intercept key events").
- Headlines in sentence case ("Keyboard locked", "You're all set"). Menu items and buttons keep Apple's title case ("Open Settings", "Lock Keyboard").
- Reassure where a person might hesitate: "Keyhold never records or sends what you type."
- For Prune: lead with the benefit and the number ("Free up 14.2 GB"), explain cost honestly ("You'll need to reinstall packages next time you open this project"), and never alarm.

**Motifs**
- Keyhold: the ⌘ keycap — two of them in onboarding, one on the app icon with a sparkle.
- Prune: the same tile, wash and rounded headings; its icon uses the same iris tile with a sparkle so the two read as a pair.

## Build order

1. Keyhold — small, one agent.
2. Prune — one agent for model + scanners + cleaner with tests, then views.
3. I build both with `xcodebuild`, run the tests, launch each app, and review
   the UI against this document before handing over.

## Verification

- Keyhold: unit tests green; manual: lock, type, unlock by chord, by button, by timer; kill the process while locked and confirm the keyboard returns.
- Prune: unit tests green; scan this machine and sanity-check sizes against `du`; clean one safe cache and one merged worktree end to end. Nothing else is deleted during testing.
