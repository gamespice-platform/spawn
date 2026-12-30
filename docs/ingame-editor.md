<p align="right"><a href="../README.md">← Back to README</a></p>

# In-game map editor

Admins and solo players edit a running map from inside the game: aim, press the toggle, place and shape spawn points, and later weapon spawns, zones and timers. This page is the design; `map-data-tools.md` is the older plan for the admin commands it builds on.

## What exists

| Piece | Where | State |
| --- | --- | --- |
| Authored spawn data: `spawn` profile per map, `points` id to entry, applied by `GSSpawnOverrides`, consumed by `GSSpawnDirector.load_overrides` | gs-spawn | done, saved in the server tier of the profile set |
| Click-to-place spawn editor with gizmos (add, select, move, turn, team, weight, enable, delete, flag stands) | gs-workbench `GSWorkbenchSpawnEditor` | done, writes through `GSWorkbenchApi` (permission and save included) |
| Admin commands `spawn_*`, `mapdata_*`, overlay and form | gs-game `GSGameMapEdit*` | done, console and panel driven |
| Prop build mode document, permissions, budgets | gs-editor | props only, no spawn tool |
| Toggle key and permission for the profile panel | gs-game `GSGameWorkbench` (`;`, `permit_fn`, remote admin) | done |
| Undo and redo for spawn edits | nowhere | slice 1 |
| A key that turns the spawn editor on in a game, with crosshair placement | nowhere (only the playlot tool) | slice 1 |

## Design

The addons own everything; a game only hands over a camera, a physics ray and its admin permit.

1. **Store.** The `spawn` profile of the map id (`GSSpawnOverrides`). An edit is one entry write, so persistence, the server-tier save, replication and the map pack export already work. No second file format.
2. **Session.** `GSWorkbenchSpawnEditor` is the controller: `click`, `pick`, `add_point`, `move_point`, `edit`, `delete_point`, and from slice 1 `undo` and `redo` over a history of entry snapshots (an edit stores the entry before and after, an absent entry is `null`). A history step is written back through the same api call, so a refused write (permission, readonly profile) does not move the history.
3. **Host.** `GSGameWorkbench` owns the toggle and the permission today. The spawn editor is a mode of it: `GSGameWorkbench.map_edit_toggle` (InputMap action `gs_map_edit_toggle`, default F9) adds the editor under the world, frees the mouse, sets `camera` and `ray_fn`; pressing again removes it. The actor is the workbench's, so solo and listen hosts (`local_allowed`) and flagged remote admins (`sv_workbench_remote`) are the only ones who can write.
4. **Consumer.** After a write the game calls `GSSpawnDirector.load_overrides` again (the editor emits `changed`), so a respawn uses the new point at once.
5. **2D.** The store and history are dimension free (`pos` is an array of 2 or 3). A 2D view gets its own gizmo layer and a `ray_fn` that returns the cursor's world point; the controller does not change.
6. **Other things to place** (weapon spawns, zones, the Airdrift dot timer) are further profile kinds with the same entry shape, listed in the editor as a tool; each needs its consumer to read its profile first.

## Slices

| Slice | Content |
| --- | --- |
| 0 | Spawn selection audit and fix (FFA and GunGame scatter) |
| 1 | Undo and redo in the spawn editor, the toggle in the host, Fatal Contact wiring, headless tests, real-match proof |
| 2 | Weapon spawns as a `weapon_spawn` profile and editor tool |
| 3 | Map zones |
| 4 | Airdrift dot timer settings |
| 5 | 2D view and ray |
