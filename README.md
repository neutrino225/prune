<p align="center">
  <img src="docs/brand/icon.png" width="128" height="128" alt="Prune icon">
</p>

<h1 align="center">Prune</h1>

<p align="center"><strong>Get back the disk space your developer tools left behind.</strong></p>

<p align="center">
  <a href="https://github.com/neutrino225/prune/releases/latest"><strong>Download for Mac</strong></a>
  &nbsp;·&nbsp; <a href="https://pruneapp.vercel.app/">Website</a>
  &nbsp;·&nbsp; macOS 26 or later &nbsp;·&nbsp; Apple silicon and Intel
</p>

<p align="center">
  <a href="https://github.com/neutrino225/prune/actions/workflows/ci.yml"><img src="https://github.com/neutrino225/prune/actions/workflows/ci.yml/badge.svg" alt="CI status"></a>
</p>

Old git worktrees, forgotten `node_modules`, Rust `target` folders, Docker leftovers, package caches.
They pile up quietly until your Mac is full. Prune finds them, tells you which are safe to remove, and
clears them in one go.

<p align="center">
  <img src="docs/screenshots/overview.png" width="880" alt="Prune's Overview: 61.3 GB safe to remove, space used by coding agents, and the biggest projects">
</p>

## What it finds

| | |
|---|---|
| **Git worktrees** | Linked worktrees you've finished with, including the ones coding agents create. Your branches and commits always stay. |
| **Dependencies** | `node_modules`, `.next`, `target`, `.venv`, `Pods` and build output in projects you haven't touched lately. |
| **Docker** | Stopped containers, unused images and build cache. |
| **Package caches** | npm, pnpm, Bun, Yarn, Homebrew, Cargo, pip, uv, Gradle, CocoaPods and Playwright. |
| **Xcode** | DerivedData, old device support files, simulator caches and archives. |
| **App caches** | Caches and logs other apps have left in your Library. |
| **Large folders** | A read-only view of what else is taking space. |

## Built to be trusted with your work

<p align="center">
  <img src="docs/screenshots/worktrees.png" width="720" alt="A list of git worktrees, each marked Safe, Review or Has work, with the safe ones ticked">
</p>

- **Scanning only reads.** Nothing is removed until you choose items and confirm.
- **Every item says how safe it is.** *Safe* items are pre-selected. *Review* items are not. Anything
  that *Has work* in it, such as uncommitted changes or unpushed commits, is kept unless you ask for it by name.
- **It knows git.** A worktree is only called safe when its branch is merged or pushed and nothing is uncommitted.
- **It uses each tool's own clean-up command** where one exists, such as `git worktree remove` and `docker image rm`.
- **Hard limits.** Prune never touches anything outside your home folder, your Documents or Desktop, a
  repository's main checkout, or a symlink. No `sudo`, ever.

The exact command behind every kind of item is listed in [What Prune removes, and how](docs/WHAT-PRUNE-REMOVES.md).

## Fast

A full scan of a busy developer Mac, around 150 GB of worktrees and dependencies, takes about 20 seconds.

## Install

1. Download `Prune.zip` from the [latest release](../../releases/latest) and unzip it.
2. Drag **Prune** into your Applications folder and open it.
3. The first time, macOS will say it can't check the app, because Prune isn't notarised by Apple yet.
   Open **System Settings → Privacy & Security**, scroll down, and click **Open Anyway**.
4. Click **Scan My Mac**. By default Prune looks in `~/projects` and `~/personal_projects`; add your own
   folders in Settings.

Prune has no account, no analytics and makes no network connections.

## For developers

The website at [pruneapp.vercel.app](https://pruneapp.vercel.app/) is the static page in [`site/`](site), deployed to Vercel with `vercel deploy --prod` from that folder.

Prune is a native SwiftUI app with no dependencies. Build steps and tests are in
[docs/DEVELOPMENT.md](docs/DEVELOPMENT.md); the brand guide is in [docs/BRAND.md](docs/BRAND.md).
