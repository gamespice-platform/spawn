class_name GSSpawnWorldCheck
extends RefCounted

## The validation view's rules over a [GSSpawnWorldDoc]: gs-map-convert's `check_spawns.py`,
## `check_control_points.py` and `check_modes.py` in metres, plus what a mapper sees in game and the
## offline checks cannot: spawns an enemy spawn can see, spawns clustered on one spot, spawns off the
## navigation mesh.
##
## Geometry comes through callables, so the rules run on values and a suite needs no level:
## [member ray_fn] `(from: Vector3, to: Vector3) -> bool` is true when solid lies between, and
## [member nav_fn] `(p: Vector3) -> Vector3` is the nearest point on the nav mesh. Without one, the
## rules that need it are skipped and named in `skipped`. [method space_ray] and [method nav_closest]
## build both from a live world. Every threshold is a member; 0 turns that rule off.
##
## [method run] is on demand (a key in the editor, a suite), never per frame: the enemy-sight rule casts
## one ray per red-blue pair, [member max_sight_pairs] (0 = every pair) bounds it on a huge map.

## Source units to metres.
const U := 0.01905
## `check_modes.py`'s REQUIRED_MODES.
const DEFAULT_MODES: PackedStringArray = ["ffa", "tdm", "gungame"]
const CP_KEYS: PackedStringArray = ["id", "order", "position", "radius", "owner"]
const CP_OWNERS: PackedStringArray = ["", "red", "blue"]

## `few`: fewer spawns than this (check_spawns --min-spawns 16).
var min_spawns := 16
## `team_short` and `side_short`: a side with fewer (--min-team 4, check_modes MIN_TEAM).
var min_team := 4
## `high`: no floor within this drop under a spawn or a point, metres (96 units).
var max_drop := 96.0 * U
## `facing_wall`: solid this close ahead at eye height, metres (32 units).
var wall_distance := 32.0 * U
## A standing player's eye over the feet, metres (64 units).
var eye_height := 64.0 * U
## `clustered`: two enabled spawns closer than this, metres.
var cluster_distance := 0.9
## `enemy_sight`: an enemy spawn within this range with a clear line, metres; 0 = any range.
var sight_range := 0.0
## How many red-blue pairs the sight rule may cast; 0 = every pair.
var max_sight_pairs := 0
## `off_nav`: the nav mesh is further than this from the feet, metres.
var nav_tolerance := 1.0
## `cp_radius`: a capture radius outside these, metres (48 and 640 units).
var min_radius := 48.0 * U
var max_radius := 640.0 * U
## `cp_no_floor`: like [member max_drop] for points (128 units).
var cp_max_drop := 128.0 * U
## `cp_wrong_side`: an owned point this many times further from its team than from the other.
var wrong_side := 1.25
## `modes_missing`: the modes a map's zone must list.
var required_modes := DEFAULT_MODES

## `(from, to) -> bool`, true when blocked; empty skips sight, wall and floor rules.
var ray_fn := Callable()
## `(p) -> Vector3`, the nearest nav-mesh point; empty skips `off_nav`.
var nav_fn := Callable()


## Every problem in [param doc] for [param mode] ("" = every enabled spawn). [param zone_modes] is the
## map's `zones/<id>.json` `modes` (empty skips `modes_missing`). Returns
## `{findings: [{rule, list, key, at, message, other}], bad: {key: PackedStringArray rules}, skipped: PackedStringArray, sides: {key: 1 red | 2 blue | 0 shared}}`.
func run(doc: GSSpawnWorldDoc, mode: String = "", zone_modes: PackedStringArray = PackedStringArray()) -> Dictionary:
	var out := {"findings": [], "bad": {}, "skipped": PackedStringArray(), "sides": {}}
	var keys := PackedStringArray()
	var points := PackedVector3Array()
	var yaws := PackedFloat32Array()
	for key in doc.keys("spawns"):
		var it := doc.item("spawns", key)
		if GSSpawnWorldDoc.in_mode(it, mode):
			keys.append(key)
			points.append(GSSpawnWorldDoc.position_of("spawns", it))
			yaws.append(float(it.get("yaw", 0.0)))
	var sides := sides_of(doc, keys, points)
	for i in keys.size():
		(out["sides"] as Dictionary)[keys[i]] = sides[i]
	_count_rules(doc, keys, sides, out)
	_cluster(keys, points, out)
	if ray_fn.is_valid():
		_geometry(keys, points, yaws, out)
		_sight(keys, points, sides, out)
	else:
		_skip(out, PackedStringArray(["facing_wall", "high", "enemy_sight", "cp_no_floor"]))
	if nav_fn.is_valid():
		_nav(keys, points, out)
	else:
		_skip(out, PackedStringArray(["off_nav"]))
	_modes(zone_modes, sides, out)
	_control_points(doc, keys, points, sides, zone_modes, out)
	return out


## Each spawn's side: its own `red`/`blue` tag, or, when the map tags no red or no blue spawn, the
## position split the game makes ([method split_sides]); 0 is shared.
static func sides_of(doc: GSSpawnWorldDoc, keys: PackedStringArray, points: PackedVector3Array) -> PackedInt32Array:
	var out := PackedInt32Array()
	out.resize(keys.size())
	var red := 0
	var blue := 0
	for i in keys.size():
		var t := GSSpawnWorldDoc.team_of(doc.item("spawns", keys[i]))
		out[i] = 1 if t == "red" else (2 if t == "blue" else 0)
		red += 1 if out[i] == 1 else 0
		blue += 1 if out[i] == 2 else 0
	if red > 0 and blue > 0:
		return out
	return split_sides(points)


## The two-side split of untagged spawns: `gsbsp/teams.py split_sides` and FC's
## `split_spawns_for_teams`. Anchors are the spawn furthest from the centroid and the one furthest from
## it; spawns rank by the difference of their distances to them, the first half is red (1), the last
## half blue (2), an odd middle one shared (0).
static func split_sides(points: PackedVector3Array) -> PackedInt32Array:
	var out := PackedInt32Array()
	out.resize(points.size())
	out.fill(0)
	var n := points.size()
	if n < 2:
		return out
	var centroid := Vector3.ZERO
	for p in points:
		centroid += p
	centroid /= float(n)
	var first := 0
	for i in n:
		if points[i].distance_squared_to(centroid) > points[first].distance_squared_to(centroid) + 0.0001:
			first = i
	var second := 0 if first != 0 else 1
	for i in n:
		if points[i].distance_squared_to(points[first]) > points[second].distance_squared_to(points[first]) + 0.0001:
			second = i
	var order: Array = []
	for i in n:
		order.append([points[i].distance_to(points[first]) - points[i].distance_to(points[second]), i])
	order.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0] or (a[0] == b[0] and a[1] < b[1]))
	var half := n / 2
	for k in n:
		var index: int = order[k][1]
		if k < half:
			out[index] = 1
		elif k >= n - half:
			out[index] = 2
	return out


## A ray callable over [param world3d]'s physics space, for [member ray_fn].
static func space_ray(world3d: World3D, mask: int = 1) -> Callable:
	var query := PhysicsRayQueryParameters3D.new()
	query.collision_mask = mask
	return func(from: Vector3, to: Vector3) -> bool:
		query.from = from
		query.to = to
		return not world3d.direct_space_state.intersect_ray(query).is_empty()


## A nearest-point callable over a navigation map, for [member nav_fn].
static func nav_closest(map: RID) -> Callable:
	return func(p: Vector3) -> Vector3: return NavigationServer3D.map_get_closest_point(map, p)


## "1 spawn", "3 spawns".
static func _n(count: int, noun: String) -> String:
	return "%d %s%s" % [count, noun, "" if count == 1 else "s"]


func _add(out: Dictionary, rule: String, list: String, key: String, at: Vector3, message: String, other: String = "") -> void:
	(out["findings"] as Array).append({"rule": rule, "list": list, "key": key, "at": at, "message": message, "other": other})
	if key.is_empty():
		return
	var bad := out["bad"] as Dictionary
	if not bad.has(key):
		bad[key] = PackedStringArray()
	var rules: PackedStringArray = bad[key]
	if not rules.has(rule):
		rules.append(rule)
		bad[key] = rules


# packed arrays are values: write the grown one back
func _skip(out: Dictionary, rules: PackedStringArray) -> void:
	var skipped: PackedStringArray = out["skipped"]
	skipped.append_array(rules)
	out["skipped"] = skipped


func _count_rules(doc: GSSpawnWorldDoc, keys: PackedStringArray, sides: PackedInt32Array, out: Dictionary) -> void:
	if min_spawns > 0 and keys.size() < min_spawns:
		_add(out, "few", "spawns", "", Vector3.ZERO, "%s, needs at least %d" % [_n(keys.size(), "spawn"), min_spawns])
	if min_team <= 0:
		return
	var tagged := {}
	for key in keys:
		var t := GSSpawnWorldDoc.team_of(doc.item("spawns", key))
		if t != "any":
			tagged[t] = int(tagged.get(t, 0)) + 1
	for t: Variant in tagged.keys():
		if int(tagged[t]) < min_team:
			_add(out, "team_short", "spawns", "", Vector3.ZERO, "%s has %s, needs %d" % [str(t), _n(int(tagged[t]), "spawn"), min_team])


## Pairs closer than [member cluster_distance], found through a grid of that cell size (no all-pairs scan).
func _cluster(keys: PackedStringArray, points: PackedVector3Array, out: Dictionary) -> void:
	if cluster_distance <= 0.0:
		return
	var cell := cluster_distance
	var grid := {}
	for i in points.size():
		var c := Vector3i((points[i] / cell).floor())
		if not grid.has(c):
			grid[c] = PackedInt32Array()
		var list: PackedInt32Array = grid[c]
		list.append(i)
		grid[c] = list
	var limit := cluster_distance * cluster_distance
	for i in points.size():
		var c := Vector3i((points[i] / cell).floor())
		for dx in range(-1, 2):
			for dy in range(-1, 2):
				for dz in range(-1, 2):
					var near: PackedInt32Array = grid.get(c + Vector3i(dx, dy, dz), PackedInt32Array())
					for j in near:
						if j != i and points[i].distance_squared_to(points[j]) < limit:
							_add(out, "clustered", "spawns", keys[i], points[i], "only %.1f m from %s" % [points[i].distance_to(points[j]), keys[j]], keys[j])


func _geometry(keys: PackedStringArray, points: PackedVector3Array, yaws: PackedFloat32Array, out: Dictionary) -> void:
	for i in keys.size():
		var feet := points[i]
		var eye := feet + Vector3.UP * eye_height
		if wall_distance > 0.0:
			var r := deg_to_rad(yaws[i])
			var ahead := Vector3(-sin(r), 0.0, -cos(r)) * wall_distance
			if bool(ray_fn.call(eye, eye + ahead)):
				_add(out, "facing_wall", "spawns", keys[i], feet, "faces a wall within %.1f m" % wall_distance)
		if max_drop > 0.0 and not bool(ray_fn.call(feet + Vector3.UP * 0.15, feet - Vector3.UP * max_drop)):
			_add(out, "high", "spawns", keys[i], feet, "no floor within %.1f m below" % max_drop)


func _sight(keys: PackedStringArray, points: PackedVector3Array, sides: PackedInt32Array, out: Dictionary) -> void:
	var cast := 0
	var range_sq := sight_range * sight_range
	var up := Vector3.UP * eye_height
	for i in keys.size():
		if sides[i] != 1:
			continue
		for j in keys.size():
			if sides[j] != 2:
				continue
			if sight_range > 0.0 and points[i].distance_squared_to(points[j]) > range_sq:
				continue
			if max_sight_pairs > 0 and cast >= max_sight_pairs:
				_skip(out, PackedStringArray(["enemy_sight past %d pairs" % max_sight_pairs]))
				return
			cast += 1
			if not bool(ray_fn.call(points[i] + up, points[j] + up)):
				var d := points[i].distance_to(points[j])
				_add(out, "enemy_sight", "spawns", keys[i], points[i], "in sight of enemy %s, %.0f m away" % [keys[j], d], keys[j])
				_add(out, "enemy_sight", "spawns", keys[j], points[j], "in sight of enemy %s, %.0f m away" % [keys[i], d], keys[i])


func _nav(keys: PackedStringArray, points: PackedVector3Array, out: Dictionary) -> void:
	if nav_tolerance <= 0.0:
		return
	for i in keys.size():
		var on: Vector3 = nav_fn.call(points[i])
		var d := on.distance_to(points[i])
		if d > nav_tolerance:
			_add(out, "off_nav", "spawns", keys[i], points[i], "%.1f m from the navmesh" % d)


func _modes(zone_modes: PackedStringArray, sides: PackedInt32Array, out: Dictionary) -> void:
	if zone_modes.is_empty():
		return
	for m in required_modes:
		if not zone_modes.has(m):
			_add(out, "modes_missing", "", "", Vector3.ZERO, "no spawn is tagged for mode %s" % m)
	if min_team <= 0 or not (zone_modes.has("tdm") or zone_modes.has("cp") or zone_modes.has("ctf")):
		return
	var red := 0
	var blue := 0
	for s in sides:
		red += 1 if s != 2 else 0
		blue += 1 if s != 1 else 0
	if red < min_team or blue < min_team:
		_add(out, "side_short", "spawns", "", Vector3.ZERO, "red side has %s, blue %s, needs %d each" % [_n(red, "spawn"), _n(blue, "spawn"), min_team])


func _control_points(doc: GSSpawnWorldDoc, keys: PackedStringArray, points: PackedVector3Array, sides: PackedInt32Array,
		zone_modes: PackedStringArray, out: Dictionary) -> void:
	var cps := doc.keys("control_points")
	var red := PackedVector3Array()
	var blue := PackedVector3Array()
	for i in keys.size():
		if sides[i] == 1:
			red.append(points[i])
		elif sides[i] == 2:
			blue.append(points[i])
	if zone_modes.has("cp") and (cps.size() < 2 or red.is_empty() or blue.is_empty()):
		_add(out, "cp_few_points", "control_points", "", Vector3.ZERO, "%s: red side %d, blue side %d" % [_n(cps.size(), "control point"), red.size(), blue.size()])
	var ids := {}
	var orders := {}
	var good: Array[Dictionary] = []
	for key in cps:
		var cp := doc.item("control_points", key)
		var at := GSSpawnWorldDoc.position_of("control_points", cp)
		var lacks := PackedStringArray()
		for k in CP_KEYS:
			if not cp.has(k):
				lacks.append(k)
		if not lacks.is_empty():
			_add(out, "cp_schema", "control_points", key, at, "lacks " + ",".join(lacks))
			continue
		if not CP_OWNERS.has(str(cp["owner"])):
			_add(out, "cp_schema", "control_points", key, at, "owner %s" % str(cp["owner"]))
		var id := int(cp["id"])
		var order := int(cp["order"])
		if ids.has(id) or orders.has(order):
			_add(out, "cp_schema", "control_points", key, at, "duplicate id/order %d/%d" % [id, order])
		ids[id] = true
		orders[order] = true
		var radius := float(cp["radius"])
		if (min_radius > 0.0 and radius < min_radius) or (max_radius > 0.0 and radius > max_radius):
			_add(out, "cp_radius", "control_points", key, at, "radius %.2f m" % radius)
		if ray_fn.is_valid() and cp_max_drop > 0.0 and not bool(ray_fn.call(at + Vector3.UP * 0.15, at - Vector3.UP * cp_max_drop)):
			_add(out, "cp_no_floor", "control_points", key, at, "no floor within %.2f m" % cp_max_drop)
		if nav_fn.is_valid() and nav_tolerance > 0.0 and (nav_fn.call(at) as Vector3).distance_to(at) > nav_tolerance:
			_add(out, "cp_off_nav", "control_points", key, at, "off the navmesh")
		good.append({"key": key, "at": at, "owner": str(cp["owner"]), "order": order, "red": _flat_near(at, red), "blue": _flat_near(at, blue)})
	if good.is_empty() or red.is_empty() or blue.is_empty():
		return
	for g in good:
		var own := str(g["owner"])
		if own == "red" or own == "blue":
			var other := "blue" if own == "red" else "red"
			if wrong_side > 0.0 and float(g[own]) > float(g[other]) * wrong_side:
				_add(out, "cp_wrong_side", "control_points", str(g["key"]), g["at"] as Vector3, "owned by %s, nearer the %s spawns" % [own, other])
	if good.size() < 2:
		return
	var first_red := good[0]
	var first_blue := good[0]
	for g in good:
		if float(g["red"]) < float(first_red["red"]):
			first_red = g
		if float(g["blue"]) < float(first_blue["blue"]):
			first_blue = g
	if GSValue.same(first_red["key"], first_blue["key"]):
		_add(out, "cp_ends", "control_points", str(first_red["key"]), first_red["at"] as Vector3, "both teams are nearest this point")
	elif int(first_red["order"]) > int(first_blue["order"]):
		_add(out, "cp_ends", "control_points", str(first_red["key"]), first_red["at"] as Vector3, "red is nearest a later point than blue: the order runs the wrong way")


## The horizontal distance from [param at] to the nearest of [param points].
static func _flat_near(at: Vector3, points: PackedVector3Array) -> float:
	var best := INF
	for p in points:
		best = minf(best, Vector2(p.x - at.x, p.z - at.z).length())
	return best
