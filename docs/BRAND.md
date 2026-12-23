# Prune brand

Prune finds the disk space your developer tools left behind: old git worktrees, Docker leftovers, dependency folders and caches.

## Logo

![Prune icon](brand/icon.png)

A git branch with one limb cut away. The trunk and its two commits stay solid; the cut branch fades to grey. It is what the app does: remove what you no longer need and leave your work alone.

- Source: [`docs/brand/icon.svg`](brand/icon.svg). Every app icon size and `docs/brand/icon.png` are generated from it with `sh Tools/make_icons.sh`; never edit the PNGs by hand.
- The tile is the standard macOS shape: an 824 px rounded square on a 1024 px canvas, corner radius 186.
- Keep the mark white on the dark tile. Don't recolour it, add effects, or place it on a light tile.
- Leave clear space of at least a quarter of the icon's width around it.

## Colour

Monochrome, in the app and everywhere else. State is shown by shape and fill, never by hue.

| Name | Light | Dark | Used for |
|---|---|---|---|
| Ink | `#1A1A1A` | `#F2F2F2` | Text, primary buttons, the mark |
| Paper | `#FFFFFF` | `#1E1E1E` | Window background, text on ink |
| Wash | Ink at 6% | Ink at 7% | Cards, tracks, quiet fills |
| Graphite | `#767676` | `#8E8E8E` | The faded part of the mark, the system accent in dark mode |
| Tile | `#2E2E2E` to `#101010`, top to bottom | same | Icon background only |

## Type

The system font (SF Pro) throughout. Titles are bold, body text is regular, numbers use
monospaced digits. No custom typefaces and no rounded variant.

## Name

Always “Prune”, capitalised, one word. The bundle id and repository use lowercase `prune`.

## Voice

Plain, calm and specific. Sentence case. Say what will happen, in the words a person would use.

- Do: “Your branches and commits stay in the repository. The folder goes.”
- Don't: “Reclaim storage by purging stale artefacts.”
