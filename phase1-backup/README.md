# Phase 1 robot overhaul backup

This branch preserves the integrated Godot project and the original playtest files. Keep this backup unmerged. The [separate model handoff in PR #259](https://github.com/trector17/robot-extraction/pull/259) contains only the models, textures, their Godot import settings and the ID list.

## Play the Parts Lab

Download the [Windows build](catalog/Scrapline-Windows.zip) or [Linux build](catalog/Scrapline-Linux.zip) using **Download raw file**. Extract the entire ZIP and read `READ ME.txt`. Start `Scrapline.exe` on Windows or `./Scrapline.x86_64` on Linux. Both are x86-64 builds and include Godot. The lab opens on the Brawler and has 28 presets.

The packaged builds preserve the session playtests. Their source snapshots and patches use `96f2ddf` as the base. The integrated project at the root of this branch also includes the subsequent changes from `main` through `e4206f6`, including the mesh baking safeguards in `rig_nodes()`. Use the [build guide](../tools/catalog/README.md) to export that version. Apply each archived patch independently to `96f2ddf` only if you need to recreate its historical version.

## Explore and edit

| Files | Contents |
| --- | --- |
| [3D Workshop](catalog/Scrapline-3D-Workshop.html) · [Before and After](catalog/Scrapline-Before-After.html) · [Parts Atlas](catalog/Scrapline-Parts-Atlas.html) | Download the HTML files and open them locally in a browser. The Workshop requires WebGL. |
| [Blender library](catalog/Scrapline-Parts-Library.blend) | Editable part collections, packed textures, pilot and helper builds, and mechanical actions. |
| [Part index](../art/robots/README.md) | All 240 model IDs with links to GLBs and shared textures. |
| [Starter files](starter/) | LF-07 Blender scene, GLB, turntable, 4K stills, comparison viewer, early playtest builds, source and patch. |
| [First visor study](visor/Scrapline-Graphics.zip) | Concept model, Blender scene, comparison viewer and captures. |
| [Production sources](Production-Sources.zip) | Viewer templates, JavaScript, render inputs, validation and scene assembly scripts. Extract into this directory and read `production/README.md`. |
| [Starter generators](../tools/starter/README.md) · [Catalog generators](../tools/catalog/README.md) · [Playtesting](../docs/PLAYTESTING.md) | Project source, model regeneration instructions and controls. |

Local filesystem paths were removed from the starter and visor Blender files and studio image metadata, including the copy embedded in the visor viewer. The artwork is unchanged. The production source archive uses relative paths and omits desktop capture commands. Temporary files, dependency caches, personal settings and saves are excluded.

## Restore the entire backup

The project and game assets are regular Git files. This directory uses Git LFS for the large downloads, about 1.3 GiB in total. Install Git LFS before cloning. A GitHub source ZIP may contain pointers in place of the large files.

```sh
git lfs install
git clone --single-branch --branch codex/phase1-backup-6b93aa0 https://github.com/trector17/robot-extraction.git scrapline-phase1
cd scrapline-phase1
git lfs pull
cd phase1-backup
sha256sum -c SHA256SUMS.txt
```

The [checksum list](SHA256SUMS.txt) covers all 25 archived files, including the original catalog checksum list. On macOS use `shasum -a 256 -c SHA256SUMS.txt`. The `.gdignore` file keeps the backup downloads outside Godot's asset import process.
