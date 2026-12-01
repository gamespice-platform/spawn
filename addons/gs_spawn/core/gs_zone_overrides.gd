class_name GSZoneOverrides
extends RefCounted

## Per-map volumes an admin authors: the `map_zone` profile kind, one profile per map id.
##
## The profile's `points` mapping holds id -> {pos, size, zone, number, track, enabled, removed}. [code]zone[/code] names what the volume is (a game's own vocabulary, such as a timer's START, END or CHECKPOINT); [code]pos[/code] is the box centre and [code]size[/code] its full extent.

const ADDON := "gs_spawn"
const KIND := "map_zone"
const DEFAULT_SIZE := Vector3(4.0, 3.0, 4.0)


## The fields of a `map_zone` profile.
static func schema() -> Array:
	return [GSProfileSet.field("points", "dict", {})]


## The profile set for a game's map zones (`cfg/server/game/<game>/map_zone/<map>.yml` over the game's).
static func make_set(game: String, roots: PackedStringArray = PackedStringArray(), cmdline: PackedStringArray = PackedStringArray()) -> GSProfileSet:
	var s := GSProfileSet.create(ADDON, game, KIND, schema())
	s.roots = roots
	s.cmdline = cmdline
	return s


## A new entry for a [param zone] volume centred at [param pos].
static func entry(pos: Vector3, zone: String, size := DEFAULT_SIZE, number := 0.0, track := 0) -> Dictionary:
	return {"pos": [pos.x, pos.y, pos.z], "size": [size.x, size.y, size.z], "zone": zone, "number": number, "track": track, "enabled": true}


## The live zones of [param points] as [{id, position, size, zone, number, track}]: removed, disabled and unnamed entries left out, ordered by id.
static func zones_of(points: Dictionary) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var ids := points.keys()
	ids.sort()
	for key: Variant in ids:
		var e: Variant = points[key]
		if not (e is Dictionary):
			continue
		var d: Dictionary = e
		var pos: Variant = d.get("pos")
		var size: Variant = d.get("size", [DEFAULT_SIZE.x, DEFAULT_SIZE.y, DEFAULT_SIZE.z])
		var zone := str(d.get("zone", ""))
		if bool(d.get("removed", false)) or not bool(d.get("enabled", true)) or zone == "" or not (pos is Array) or (pos as Array).size() != 3 or not (size is Array) or (size as Array).size() != 3:
			continue
		out.append({
			"id": str(key),
			"position": Vector3(float(pos[0]), float(pos[1]), float(pos[2])),
			"size": Vector3(float(size[0]), float(size[1]), float(size[2])),
			"zone": zone,
			"number": float(d.get("number", 0.0)),
			"track": int(d.get("track", 0)),
		})
	return out


## The live zones of [param set] for [param map_id], or [] when the map has no profile.
static func load_zones(set: GSProfileSet, map_id: String) -> Array[Dictionary]:
	if set == null or map_id.is_empty() or not set.has_id(map_id):
		return []
	var res := set.load_profile(map_id)
	if not res.ok:
		return []
	var values: Variant = (res.value as GSProfile).get_value("points", {})
	return zones_of(values as Dictionary) if values is Dictionary else []
