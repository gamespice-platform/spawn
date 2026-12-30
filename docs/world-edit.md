<p align="right"><a href="../README.md">← Back to README</a></p>

The data side of the in-game map editor: open a converted map's world, change its spawns, control points, lockers and entities, check the result, and export the change as a patch a maps repo commits. The overlay, commands and capture live in GameSpice Game (`GSGameMapEditMode`); this addon holds only values, so every rule runs in a headless suite.

## What is edited

| File | Who writes it | Editor |
| --- | --- | --- |
| `worlds/<id>/<id>.doc.json` | `bsp.py regen` (format `gs-bsp-source`) | read only; a stale `dot-bsp-source` key is reported by `GSSpawnWorldDoc.source_doc_error` and rewritten by `normalise_source_doc` |
| `worlds/<id>/<id>.json` | regen plus keep/sync/bake steps (format `gs-bsp-mesh`) | `GSSpawnWorldDoc` opens it; lists `spawns`, `control_points`, `volumes`, `entities`, `props` |
| `worlds/<id>/<id>.edits.json` | the editor (`GSSpawnWorldPatch.save_file`) | the committed change |

The editor never rewrites the world json by hand. Regen rebuilds it from the BSP and would drop the edits, and GDScript and Python format floats differently. The patch is applied on top instead, on every regen.

## Edits and undo

Items are keyed `list#index` at load and `list+n` when added. `edit(list, key, fields)` sets fields; a null value erases one. `add`, `remove` and `put` are the only other changes, and each is one undo step. Undoing a removal puts the item back at its index. `history.limit` keeps the newest steps; 0 keeps all.

Spawns may carry `modes` (`["ffa", "cp"]`). Empty means every mode. Game loaders must honour it before the tag changes play.

## The patch

```
{"format": "gs-world-edits", "version": 1, "map": "<id>", "ops": [
  {"op": "set", "list": "spawns", "index": 3, "match": {"at": [...], "classname": "..."}, "set": {...}, "unset": [...]},
  {"op": "remove", "list": "volumes", "index": 0, "match": {"entity": 85, "classname": "func_regenerate"}},
  {"op": "add", "list": "entities", "item": {...}}]}
```

- A `props` op only sets fields (other records name props by index, so none is added or removed). Setting `phys` also writes `phys_edit`, and unsetting it writes `phys_edit: false` (the prop stays put); a regen obeys `phys_edit` over its own table. `GSSpawnWorldDoc.phys_fields(phys)` makes the edit.
- Ops match by identity: a prop by `model` and `at`, a spawn by `at` and `classname`, a control point by `id`, a volume or entity by `entity` and `classname`. `index` is only a hint, so a regen that reorders a list does not break the patch.
- Applying is idempotent. A set already present, a removal already gone or an add already there counts as `already`.
- A set whose item is gone is an error.
- gs-map-convert `tools/apply_world_edits.py` uses the same rules after `keep_world_fields.py` in `regen_worlds.sh`.

## Checks

`GSSpawnWorldCheck.run(doc, mode, zone_modes)` returns findings `{rule, list, key, at, message, other}`, plus `bad` per key and `sides` per spawn.

| Rule | From | Default |
| --- | --- | --- |
| `few`, `team_short` | check_spawns | 16 spawns, 4 a team |
| `high`, `facing_wall` | check_spawns | 96 units drop, 32 units ahead at eye 64 |
| `modes_missing`, `side_short` | check_modes | ffa, tdm, gungame; 4 a side after `split_sides` |
| `cp_schema`, `cp_few_points`, `cp_radius`, `cp_no_floor`, `cp_wrong_side`, `cp_ends` | check_control_points | radius 48-640 units, drop 128, 1.25 |
| `clustered` | editor | 0.9 m, grid bucketed |
| `enemy_sight` | editor | red-blue eye pairs with a clear ray; `sight_range`, `max_sight_pairs` 0 = all |
| `off_nav`, `cp_off_nav` | editor | 1 m from `nav_fn`'s closest point |

- Any threshold set to 0 turns its rule off.
- Without `ray_fn` or `nav_fn`, the geometry rules are listed in `skipped` instead of passing silently.
- `space_ray(world3d)` and `nav_closest(map)` build both callables from a live level.
- A run is on demand, never per frame. `GSSpawnCheckView.rebuild` draws one mesh from a run (translucent fills, see-through thick strokes, thin lines) and one billboard label per item named by `label_of` ("spawn 3 (red)", "new spawn 1 (any team)", "point A", "regen 1"); a flagged item is magenta and the selected item's label lists its failed rules. `labels`, `label_font_size`, `label_range` (0 = always) tune the labels.
