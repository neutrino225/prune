# What Prune removes, and how

"Delete" means permanent removal, or Move to Trash if that Settings switch is on. Tool commands always
remove for good.

## Git Worktrees
Linked worktrees of repos in the scan folders, plus those under `~/.cursor/worktrees`,
`~/.codex/worktrees`, `<repo>/.claude/worktrees` and `<repo>/.worktrees`. Main checkouts are never listed.

| Item | Command |
|---|---|
| Worktree | `git -C <repo> worktree remove -- <path>` |
| Confirmed Has-work worktree | the same with `--force` |
| Folder Git no longer tracks (Has work) | delete the folder |

Branches stay. Ignored files (`node_modules`, build output, `.env`) go with the folder. Worktrees whose
`.env*` files differ from the main checkout are marked Review. Locked worktrees are view only.

## Docker
| Item | Command |
|---|---|
| Stopped container | `docker container rm <id>` |
| Dangling or unused image | `docker image rm <tag or id>` |
| Unused volume (Has work) | `docker volume rm <name>` |
| Build cache | `docker builder prune -f` |

## Dependencies
`node_modules`, `.next`, `.turbo`, `dist`, `build`, `target` (beside `Cargo.toml`), `.venv`, `Pods`,
`DerivedData` inside the scan folders. The folder is deleted. Folders containing git-tracked files are
skipped; `dist` and `build` must also be git-ignored. Safe after 30 days (configurable) without a file change.

## Package Caches (all Safe)
| Item | Removal |
|---|---|
| npm (`~/.npm/_cacache`) | `npm cache clean --force`, else delete contents |
| npx (`~/.npm/_npx`) | delete contents |
| pnpm store (`~/Library/pnpm/store`) | `pnpm store prune` (view only without pnpm) |
| Bun (`~/.bun/install/cache`) | delete contents |
| Yarn (`~/Library/Caches/Yarn`) | `yarn cache clean`, else delete contents |
| Homebrew (`~/Library/Caches/Homebrew`) | `brew cleanup -s --prune=all` (also old formula versions), else delete contents |
| Cargo registry (`~/.cargo/registry`) | delete contents |
| pip (`~/Library/Caches/pip`) | delete contents |
| uv (`~/.cache/uv`) | `uv cache clean`, else delete contents |
| Gradle, CocoaPods, Playwright | delete contents |
| Every other folder in `~/.cache` | delete contents |

## Xcode
| Item | Removal |
|---|---|
| DerivedData, iOS DeviceSupport, CoreSimulator caches | delete contents |
| Archives (Review) | always moved to the Trash |
| Unavailable simulators | `xcrun simctl delete unavailable` |

## App Caches (Review, nothing selected for you)
Delete the contents of a folder in `~/Library/Caches` or `~/Library/Logs` (over 1 MB; `com.apple.*` excluded).

## Large Folders
Read-only. Removes nothing. `~/Library`, Documents, Desktop, Downloads and media folders are not read.

## Safety rails
The cleaner accepts only IDs registered by the latest scan, and re-checks each path at delete time: never
`/`, the home folder, Documents, Desktop, `~/Library`, anything outside the home folder, a symlink, a scan
folder or a repository's main working tree. Commands run through `Process` with argument arrays. No `sudo`.
