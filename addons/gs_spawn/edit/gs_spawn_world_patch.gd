class_name GSSpawnWorldPatch
extends RefCounted

## A [GSSpawnWorldDoc]'s edits as the file a maps repo commits beside the world: `worlds/<id>/<id>.edits.json`, format [constant FORMAT]:
## `{"format": "gs-world-edits", "version": 1, "map": .., "ops": [{"op": "set"|"remove"|"add", "list": .., "index": .., "match": {..}, "set": {..}, "unset": [..], "item": {..}}]}`. An op finds its item by `match` (the converter's identity: spawn place, control point id, BSP entity number), `index` only the first place to look, so it survives a reordering regen.
## Applying is idempotent (done ops count as `already`), so gs-map-convert's `tools/apply_world_edits.py` (same rules) can rerun after every regen; an op finding neither is a loud error.

const FORMAT := "gs-world-edits"
const VERSION := 1
## The fields that identify an item of each list across a regen.
const IDENTITY := {
	"spawns": ["at", "classname"],
	"control_points": ["id"],
	"volumes": ["entity", "classname"],
	"entities": ["entity", "classname"],
	"props": ["model", "at"],
}
## Two numbers this close are the same coordinate (the converter rounds to 4 decimals).
const EPSILON := 0.0005


## The patch that turns the loaded document into the edited one; `ops` is empty when nothing changed.
static func diff(doc: GSSpawnWorldDoc) -> Dictionary:
	var ops: Array = []
	for list in GSSpawnWorldDoc.LISTS:
		var removes: Array = []
		var base_keys := doc.base_keys(list)
		var i := 0
		for key in base_keys:
			var was := doc.base_item(list, key)
			var now := doc.item(list, key)
			if is_same(was, now):
				i += 1
				continue
			if doc.index_of(list, key) < 0:
				removes.append({"op": "remove", "list": list, "index": i, "match": identity(list, was)})
			else:
				var fields := {}
				var unset: Array = []
				for f: Variant in now.keys():
					if not was.has(f) or not same(was[f], now[f]):
						fields[f] = now[f]
				for f: Variant in was.keys():
					if not now.has(f):
						unset.append(f)
				if not fields.is_empty() or not unset.is_empty():
					ops.append({"op": "set", "list": list, "index": i, "match": identity(list, was), "set": fields, "unset": unset})
			i += 1
		ops.append_array(removes)
		for key in doc.keys(list):
			if not base_keys.has(key):
				ops.append({"op": "add", "list": list, "item": doc.item(list, key).duplicate(true)})
	return {"format": FORMAT, "version": VERSION, "map": doc.map_id, "ops": ops}


## The identity fields of [param it] in [param list].
static func identity(list: String, it: Dictionary) -> Dictionary:
	var out := {}
	for f: Variant in IDENTITY.get(list, []) as Array:
		if it.has(f):
			out[f] = it[f]
	return out


## The props [param op] with the `phys_edit` its `phys` stands for (or the `phys` its `phys_edit` does), as gs-map-convert reads it.
static func prop_op(op: Dictionary) -> Dictionary:
	var fields := (op.get("set", {}) as Dictionary).duplicate(true)
	var unset := (op.get("unset", []) as Array).duplicate()
	var phys: Variant = false
	if fields.has("phys_edit"):
		phys = fields["phys_edit"]
	elif fields.has("phys"):
		phys = fields["phys"]
	elif not unset.has("phys"):
		return op
	fields.erase("phys")
	if phys is Dictionary and not (phys as Dictionary).is_empty():
		fields["phys"] = phys
		fields["phys_edit"] = phys
	else:
		fields["phys_edit"] = false
		if not unset.has("phys"):
			unset.append("phys")
	var out := op.duplicate()
	out["set"] = fields
	out["unset"] = unset
	return out


## Applies [param patch] to [param world] in place. Returns `{applied, already, errors: PackedStringArray}`.
static func apply(world: Dictionary, patch: Dictionary) -> Dictionary:
	var errors := PackedStringArray()
	var applied := 0
	var already := 0
	if str(patch.get("format", "")) != FORMAT:
		errors.append("not a %s patch (format %s)" % [FORMAT, str(patch.get("format", ""))])
		return {"applied": 0, "already": 0, "errors": errors}
	if int(patch.get("version", 0)) > VERSION:
		errors.append("patch version %d is newer than %d" % [int(patch.get("version", 0)), VERSION])
		return {"applied": 0, "already": 0, "errors": errors}
	var drops := {}
	for op_v: Variant in patch.get("ops", []) as Array:
		var op := op_v as Dictionary
		var list := str(op.get("list", ""))
		if not GSSpawnWorldDoc.LISTS.has(list):
			errors.append("unknown list %s" % list)
			continue
		if not (world.get(list) is Array):
			world[list] = []
		var items := world[list] as Array
		if GSSpawnWorldDoc.FIXED_LISTS.has(list):
			if str(op.get("op", "")) != "set":
				errors.append("%s: a prop is only edited, other records name props by index" % str(op.get("op", "")))
				continue
			op = prop_op(op)
		match str(op.get("op", "")):
			"set":
				var i := find(items, op.get("match", {}) as Dictionary, int(op.get("index", -1)))
				if i < 0:
					# already applied: the item now carries its identity with the set fields over it
					var done := (op.get("match", {}) as Dictionary).duplicate()
					done.merge(op.get("set", {}) as Dictionary, true)
					i = find(items, done, int(op.get("index", -1)))
					if i >= 0 and _unset_done(items[i] as Dictionary, op):
						already += 1
					else:
						errors.append("set: no %s item matches %s" % [list, JSON.stringify(op.get("match", {}))])
					continue
				var it := items[i] as Dictionary
				var changed := false
				var fields := op.get("set", {}) as Dictionary
				for f: Variant in fields.keys():
					if not it.has(f) or not same(it[f], fields[f]):
						it[f] = fields[f]
						changed = true
				for f: Variant in op.get("unset", []) as Array:
					changed = it.erase(f) or changed
				if changed:
					applied += 1
				else:
					already += 1
			"remove":
				var i := find(items, op.get("match", {}) as Dictionary, int(op.get("index", -1)))
				if i < 0:
					already += 1
					continue
				if not drops.has(list):
					drops[list] = PackedInt32Array()
				var d: PackedInt32Array = drops[list]
				if not d.has(i):
					d.append(i)
					applied += 1
			"add":
				var it := op.get("item", {}) as Dictionary
				if find(items, it, -1) >= 0:
					already += 1
				else:
					items.append(it.duplicate(true))
					applied += 1
			_:
				errors.append("unknown op %s" % str(op.get("op", "")))
	for list: Variant in drops.keys():
		var d: PackedInt32Array = drops[list]
		d.sort()
		var items := world[list] as Array
		for n in range(d.size() - 1, -1, -1):
			items.remove_at(d[n])
	return {"applied": applied, "already": already, "errors": errors}


## Reads a patch file; empty when it is missing or not JSON.
static func load_file(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	return parsed as Dictionary if parsed is Dictionary else {}


## Writes [param patch] with sorted keys, one level of indent; returns the engine error.
static func save_file(path: String, patch: Dictionary) -> Error:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return FileAccess.get_open_error()
	f.store_string(JSON.stringify(patch, " ", true) + "\n")
	f.close()
	return OK


## The edits file of a world document path: `worlds/x/x.json` -> `worlds/x/x.edits.json`.
static func path_for(world_path: String) -> String:
	return world_path.get_basename() + ".edits.json"


## The index in [param items] of the item every field of [param want] matches, trying [param hint] first; -1 when none.
static func find(items: Array, want: Dictionary, hint: int) -> int:
	if want.is_empty():
		return -1
	if hint >= 0 and hint < items.size() and items[hint] is Dictionary and _matches(items[hint] as Dictionary, want):
		return hint
	for i in items.size():
		if items[i] is Dictionary and _matches(items[i] as Dictionary, want):
			return i
	return -1


static func _matches(it: Dictionary, want: Dictionary) -> bool:
	for f: Variant in want.keys():
		if not it.has(f) or not same(it[f], want[f]):
			return false
	return true


static func _unset_done(it: Dictionary, op: Dictionary) -> bool:
	for f: Variant in op.get("unset", []) as Array:
		if it.has(f):
			return false
	return true


## Value equality for JSON data: numbers within [constant EPSILON], arrays and dictionaries element by element.
static func same(a: Variant, b: Variant) -> bool:
	if (a is float or a is int) and (b is float or b is int):
		return absf(float(a) - float(b)) <= EPSILON
	if a is Array and b is Array:
		var x := a as Array
		var y := b as Array
		if x.size() != y.size():
			return false
		for i in x.size():
			if not same(x[i], y[i]):
				return false
		return true
	if a is Dictionary and b is Dictionary:
		var x := a as Dictionary
		var y := b as Dictionary
		if x.size() != y.size():
			return false
		for k: Variant in x.keys():
			if not y.has(k) or not same(x[k], y[k]):
				return false
		return true
	return GSValue.same(a, b)
