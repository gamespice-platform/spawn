class_name GSWeaponSpawnOverrides
extends RefCounted

## Per-map weapon spawn points an admin authors: the `weapon_spawn` profile kind, one profile per map id.
##
## The profile's `points` mapping holds id -> {pos, yaw, weapon, respawn_sec, enabled, removed}. A point is a place a weapon lies on the map; [member respawn_sec] is how long after someone takes it before it lies there again (0 never refills it).

const ADDON := "gs_spawn"
const KIND := "weapon_spawn"
const DEFAULT_RESPAWN_SEC := 20.0


## The fields of a `weapon_spawn` profile.
static func schema() -> Array:
	return [GSProfileSet.field("points", "dict", {})]


## The profile set for a game's weapon spawns (`cfg/server/game/<game>/weapon_spawn/<map>.yml` over the game's).
static func make_set(game: String, roots: PackedStringArray = PackedStringArray(), cmdline: PackedStringArray = PackedStringArray()) -> GSProfileSet:
	var s := GSProfileSet.create(ADDON, game, KIND, schema())
	s.roots = roots
	s.cmdline = cmdline
	return s


## A new entry for [param weapon] at [param pos].
static func entry(pos: Vector3, yaw: float, weapon: String, respawn_sec := DEFAULT_RESPAWN_SEC) -> Dictionary:
	return {"pos": [pos.x, pos.y, pos.z], "yaw": yaw, "weapon": weapon, "respawn_sec": respawn_sec, "enabled": true}


## The live points of [param points] (the profile's mapping) as [{id, position, yaw, weapon, respawn_sec}]: removed, disabled and weaponless entries left out, ordered by id.
static func points_of(points: Dictionary) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var ids := points.keys()
	ids.sort()
	for key: Variant in ids:
		var e: Variant = points[key]
		if not (e is Dictionary):
			continue
		var d: Dictionary = e
		var pos: Variant = d.get("pos")
		var weapon := str(d.get("weapon", ""))
		if bool(d.get("removed", false)) or not bool(d.get("enabled", true)) or weapon == "" or not (pos is Array) or (pos as Array).size() != 3:
			continue
		out.append({
			"id": str(key),
			"position": Vector3(float(pos[0]), float(pos[1]), float(pos[2])),
			"yaw": float(d.get("yaw", 0.0)),
			"weapon": weapon,
			"respawn_sec": maxf(float(d.get("respawn_sec", DEFAULT_RESPAWN_SEC)), 0.0),
		})
	return out


## The live points of [param set] for [param map_id], or [] when the map has no profile.
static func load_points(set: GSProfileSet, map_id: String) -> Array[Dictionary]:
	if set == null or map_id.is_empty() or not set.has_id(map_id):
		return []
	var res := set.load_profile(map_id)
	if not res.ok:
		return []
	var values: Variant = (res.value as GSProfile).get_value("points", {})
	return points_of(values as Dictionary) if values is Dictionary else []
