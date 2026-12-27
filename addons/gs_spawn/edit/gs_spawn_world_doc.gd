class_name GSSpawnWorldDoc
extends RefCounted

## A converted map's world document (`worlds/<id>/<id>.json`, format `gs-bsp-mesh`) opened for editing. [constant LISTS]: `spawns` (`at` metres in Godot axes, `team` red|blue|any, `yaw` degrees, optional `modes`, `disabled`), `control_points` (`position`/`origin`, `radius`, `owner`, `order`),
## `volumes` (brush volumes, `brushes` planes `[nx, ny, nz, d]` with n.p = d) `entities` (`origin`, `classname`, `keys`) and `props` (`model`, `at`, `phys`; other records name a prop by its index, so none is added or removed); every other field is kept byte for byte in [member world]. Items have stable keys (`spawns#3` loaded, `spawns+1` added), so removals renumber nothing [GSSpawnWorldPatch] reports.
## Every change goes through [method put] (one [GSSpawnEditHistory] step; [method undo], [method redo]). Nothing here runs per frame.

signal changed(list: String, key: String)

const WORLD_FORMAT := "gs-bsp-mesh"
## The format of the BSP entity lump (`<id>.doc.json`) the converter ships beside the world.
const SOURCE_FORMAT := "gs-bsp-source"
## Older spellings of [constant SOURCE_FORMAT]; [method normalise_source_doc] rewrites them.
const STALE_SOURCE_FORMATS: PackedStringArray = ["dot-bsp-source"]
const LISTS: PackedStringArray = ["spawns", "control_points", "volumes", "entities", "props"]
## The lists whose items are only edited, never added or removed.
const FIXED_LISTS: PackedStringArray = ["props"]
const TEAMS: PackedStringArray = ["any", "red", "blue"]
## Source units to metres (the converter's `units.metres_per_unit`).
const METRES_PER_UNIT := 0.01905

var map_id := ""
## The whole document; the editable lists inside it are the live ones.
var world: Dictionary = {}
## The edits so far; `history.limit` 0 keeps every step.
var history := GSSpawnEditHistory.new()
## Problems found on load (wrong format, a list that is not a list); empty when the document is usable.
var errors := PackedStringArray()

## The editable lists exactly as loaded, keyed like [method keys]; [GSSpawnWorldPatch.diff] compares against them.
var _base: Dictionary = {}
var _keys: Dictionary = {}
var _added := 0


## Reads a world document from [param path]; check [member errors] on the result.
static func load_file(path: String, id: String = "") -> GSSpawnWorldDoc:
	var doc := GSSpawnWorldDoc.new()
	var text := FileAccess.get_file_as_string(path)
	if text.is_empty():
		doc.errors.append("cannot read %s" % path)
		return doc
	var parsed: Variant = JSON.parse_string(text)
	if not (parsed is Dictionary):
		doc.errors.append("%s is not a JSON object" % path)
		return doc
	if id.is_empty():
		id = path.get_file().get_basename()
	doc.open(parsed as Dictionary, id)
	return doc


## Rewrites a stale [constant SOURCE_FORMAT] spelling in a `<id>.doc.json` dictionary; true when it changed one.
static func normalise_source_doc(source: Dictionary) -> bool:
	var f := str(source.get("format", ""))
	if STALE_SOURCE_FORMATS.has(f):
		source["format"] = SOURCE_FORMAT
		return true
	return false


## Why a `<id>.doc.json` dictionary is not a current source document, or "" when it is.
static func source_doc_error(source: Dictionary) -> String:
	var f := str(source.get("format", ""))
	if f == SOURCE_FORMAT:
		return ""
	if STALE_SOURCE_FORMATS.has(f):
		return "stale source format %s (want %s): regenerate the world" % [f, SOURCE_FORMAT]
	return "not a source document (format %s)" % f


## Takes [param doc] as the document (not copied) and forgets any history.
func open(doc: Dictionary, id: String) -> void:
	world = doc
	map_id = id
	errors.clear()
	history.clear()
	_added = 0
	if str(world.get("format", "")) != WORLD_FORMAT:
		errors.append("format %s is not %s" % [str(world.get("format", "")), WORLD_FORMAT])
	for list in LISTS:
		var items: Variant = world.get(list, [])
		if not (items is Array):
			errors.append("%s is not a list" % list)
			items = []
		if world.has(list) or not FIXED_LISTS.has(list):
			world[list] = items
		var keys := PackedStringArray()
		var base := {}
		var i := 0
		for item: Variant in items as Array:
			var key := "%s#%d" % [list, i]
			keys.append(key)
			# a map can have thousands of props: they are kept by reference, an edit replaces the item (_write)
			if item is Dictionary:
				base[key] = item if FIXED_LISTS.has(list) else (item as Dictionary).duplicate(true)
			else:
				base[key] = {}
			i += 1
		_keys[list] = keys
		_base[list] = base


## The keys of [param list] in document order.
func keys(list: String) -> PackedStringArray:
	return (_keys.get(list, PackedStringArray()) as PackedStringArray).duplicate()


func count(list: String) -> int:
	return (world.get(list, []) as Array).size()


## The index of [param key] in its list, or -1.
func index_of(list: String, key: String) -> int:
	var ks := _keys.get(list, PackedStringArray()) as PackedStringArray
	# a loaded key names its index, right until something before it is removed
	var guess := key.get_slice("#", 1).to_int() if key.contains("#") else -1
	return guess if guess >= 0 and guess < ks.size() and ks[guess] == key else ks.find(key)


## The live item for [param key] (edit it only through [method put]), or an empty dictionary.
func item(list: String, key: String) -> Dictionary:
	var i := index_of(list, key)
	if i < 0:
		return {}
	return (world[list] as Array)[i] as Dictionary


## The item [param key] had when the document was loaded; empty for an added item.
func base_item(list: String, key: String) -> Dictionary:
	return ((_base.get(list, {}) as Dictionary).get(key, {}) as Dictionary)


## The loaded keys of [param list], in load order.
func base_keys(list: String) -> PackedStringArray:
	var out := PackedStringArray()
	for k: Variant in (_base.get(list, {}) as Dictionary).keys():
		out.append(str(k))
	return out


## Sets [param fields] on [param key] (a null value erases that field); one undo step. False when no such item.
func edit(list: String, key: String, fields: Dictionary) -> bool:
	var before := item(list, key)
	if before.is_empty() and index_of(list, key) < 0:
		return false
	var after := before.duplicate(true)
	for f: Variant in fields.keys():
		if fields[f] == null:
			after.erase(f)
		else:
			after[f] = fields[f]
	if GSValue.same_dictionary(before, after):
		return true
	put(list, key, after)
	return true


## Appends [param value] to [param list] and returns its new key; one undo step. "" for a [constant FIXED_LISTS] list.
func add(list: String, value: Dictionary) -> String:
	if FIXED_LISTS.has(list):
		return ""
	_added += 1
	var key := "%s+%d" % [list, _added]
	put(list, key, value.duplicate(true))
	return key


## Removes [param key]; one undo step. False when no such item, or the list is one of [constant FIXED_LISTS].
func remove(list: String, key: String) -> bool:
	if FIXED_LISTS.has(list) or index_of(list, key) < 0:
		return false
	put(list, key, null)
	return true


## The one way anything changes: [param value] null removes, an unknown key appends. Records the step.
func put(list: String, key: String, value: Variant) -> void:
	var i := index_of(list, key)
	var before: Variant = null if i < 0 else ((world[list] as Array)[i] as Dictionary).duplicate(true)
	_write(list, key, i, value)
	history.record(list, key, i if i >= 0 else count(list) - 1, before, value)
	changed.emit(list, key)


## Steps one edit back; false when there is nothing to undo.
func undo() -> bool:
	var step := history.undo()
	if step.is_empty():
		return false
	_replay(step, step["before"])
	return true


## Steps one undone edit forward; false when there is nothing to redo.
func redo() -> bool:
	var step := history.redo()
	if step.is_empty():
		return false
	_replay(step, step["after"])
	return true


func _replay(step: Dictionary, value: Variant) -> void:
	var list := str(step["list"])
	var key := str(step["key"])
	var i := index_of(list, key)
	if i < 0 and value != null:
		# re-inserting a removed item puts it back where it was
		var at := mini(int(step["index"]), count(list))
		(world[list] as Array).insert(at, (value as Dictionary).duplicate(true))
		var ks := _keys[list] as PackedStringArray
		ks.insert(at, key)
		_keys[list] = ks  # a packed array is a value: write it back
	else:
		_write(list, key, i, value)
	changed.emit(list, key)


func _write(list: String, key: String, i: int, value: Variant) -> void:
	var items := world[list] as Array
	var ks := _keys[list] as PackedStringArray
	if value == null:
		if i >= 0:
			items.remove_at(i)
			ks.remove_at(i)
	elif i < 0:
		items.append((value as Dictionary).duplicate(true))
		ks.append(key)
	else:
		items[i] = (value as Dictionary).duplicate(true)
	_keys[list] = ks  # a packed array is a value: write it back


# Typed reads of one item.

## A JSON `[x, y, z]` as a vector; ZERO for anything else.
static func vec(v: Variant) -> Vector3:
	if v is Array and (v as Array).size() >= 3:
		var a := v as Array
		return Vector3(float(a[0]), float(a[1]), float(a[2]))
	return Vector3.ZERO


## A vector as the JSON `[x, y, z]` the converter writes (4 decimals, like its rounding).
static func arr(p: Vector3) -> Array:
	return [snappedf(p.x, 0.0001), snappedf(p.y, 0.0001), snappedf(p.z, 0.0001)]


## The [method edit] fields that give a prop the physics [param phys] (an object, or anything else for a prop that stays put).
## `phys_edit` is the author's word: the converter's regen obeys it over its own table.
static func phys_fields(phys: Variant) -> Dictionary:
	if phys is Dictionary and not (phys as Dictionary).is_empty():
		return {"phys": (phys as Dictionary).duplicate(true), "phys_edit": (phys as Dictionary).duplicate(true)}
	return {"phys": null, "phys_edit": false}


## Where an item stands: `at` (spawns, props), `position` (control points), `origin` (entities), the brush centre (volumes).
static func position_of(list: String, it: Dictionary) -> Vector3:
	match list:
		"spawns", "props":
			return vec(it.get("at"))
		"control_points":
			return vec(it.get("position", it.get("origin")))
		"volumes":
			return bounds_of(it).get_center()
		_:
			return vec(it.get("origin"))


## The fields that move [param it] to [param p] (both `position` and `origin` for a control point;
## every brush plane shifted for a volume).
static func move_fields(list: String, it: Dictionary, p: Vector3) -> Dictionary:
	match list:
		"spawns", "props":
			return {"at": arr(p)}
		"control_points":
			return {"position": arr(p), "origin": arr(p)}
		"volumes":
			var offset := p - bounds_of(it).get_center()
			var brushes: Array = []
			for brush: Variant in it.get("brushes", []) as Array:
				var planes: Array = []
				for plane: Variant in brush as Array:
					var q := plane as Array
					var n := Vector3(float(q[0]), float(q[1]), float(q[2]))
					planes.append([q[0], q[1], q[2], snappedf(float(q[3]) + n.dot(offset), 0.00001)])
				brushes.append(planes)
			return {"brushes": brushes}
		_:
			return {"origin": arr(p)}


## The box of a volume's axis-aligned brush planes (a slanted plane does not widen it); empty without any.
static func bounds_of(it: Dictionary) -> AABB:
	var lo := Vector3(INF, INF, INF)
	var hi := Vector3(-INF, -INF, -INF)
	for brush: Variant in it.get("brushes", []) as Array:
		for plane: Variant in brush as Array:
			var q := plane as Array
			if q.size() < 4:
				continue
			var n := Vector3(float(q[0]), float(q[1]), float(q[2]))
			var d := float(q[3])
			for axis in 3:
				if is_equal_approx(n[axis], 1.0):
					hi[axis] = maxf(hi[axis], d)
				elif is_equal_approx(n[axis], -1.0):
					lo[axis] = minf(lo[axis], -d)
	if lo.x > hi.x or lo.y > hi.y or lo.z > hi.z:
		return AABB()
	return AABB(lo, hi - lo)


## A spawn's team as `red`, `blue` or `any`; a volume's numeric team (2 red, 3 blue) reads the same.
static func team_of(it: Dictionary) -> String:
	var t: Variant = it.get("team", "any")
	if t is float or t is int:
		return "red" if int(t) == 2 else ("blue" if int(t) == 3 else "any")
	var s := str(t)
	return s if TEAMS.has(s) else "any"


## The modes a spawn is for; empty means every mode.
static func modes_of(it: Dictionary) -> PackedStringArray:
	var out := PackedStringArray()
	var m: Variant = it.get("modes", [])
	if m is Array:
		for v: Variant in m as Array:
			out.append(str(v))
	elif m is PackedStringArray:
		out = (m as PackedStringArray).duplicate()
	return out


## Whether [param it] is used in [param mode]: not disabled, and untagged or tagged with it.
static func in_mode(it: Dictionary, mode: String) -> bool:
	if bool(it.get("disabled", false)):
		return false
	var m := modes_of(it)
	return m.is_empty() or mode.is_empty() or m.has(mode)


## A new spawn item as the converter writes one.
static func new_spawn(p: Vector3, yaw: float, team: String = "any", modes: PackedStringArray = PackedStringArray()) -> Dictionary:
	var it := {"at": arr(p), "classname": "info_player_teamspawn", "targetname": "", "team": team, "yaw": snappedf(yaw, 0.01)}
	if not modes.is_empty():
		it["modes"] = Array(modes)
	return it


## A new control point after the last one (`id` and `order` one past the highest).
func new_control_point(p: Vector3, radius: float = 3.6576, owner: String = "") -> Dictionary:
	var top := 0
	var order := -1
	for cp: Variant in world.get("control_points", []) as Array:
		top = maxi(top, int((cp as Dictionary).get("id", 0)))
		order = maxi(order, int((cp as Dictionary).get("order", -1)))
	return {"id": top + 1, "index": top + 1, "name": "Control Point %d" % (top + 1), "order": order + 1,
		"origin": arr(p), "position": arr(p), "owner": owner, "radius": radius}


## A new resupply locker volume: one box brush of [param size] centred on [param p].
static func new_locker(p: Vector3, size: Vector3, team: String = "any") -> Dictionary:
	var h := size * 0.5
	var planes: Array = []
	for axis in 3:
		var n := Vector3.ZERO
		n[axis] = 1.0
		planes.append([n.x, n.y, n.z, snappedf(p[axis] + h[axis], 0.00001)])
		planes.append([-n.x, -n.y, -n.z, snappedf(-(p[axis] - h[axis]), 0.00001)])
	var numeric := 2 if team == "red" else (3 if team == "blue" else 0)
	return {"associatedmodel": "", "brushes": [planes], "classname": "func_regenerate", "disabled": false, "entity": -1,
		"filter": "", "kind": "regenerate", "model": -1, "outputs": [], "spawnflags": 0, "targetname": "", "team": numeric}


## A new placed entity (kept as data by the game's `GSMapEntity` component unless it knows the class).
static func new_entity(classname: String, p: Vector3, entity_keys: Dictionary = {}) -> Dictionary:
	return {"classname": classname, "component": "GSMapEntity", "entity": -1, "keys": entity_keys.duplicate(true),
		"model": -1, "origin": arr(p), "rule": "editor", "target": "", "targetname": str(entity_keys.get("targetname", "")),
		"treatment": "data"}
