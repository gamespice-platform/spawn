class_name GSSpawnWalkableFloor
extends RefCounted

## Spawn sites for a map that has too few: floor the players can really walk to, found with a ray function, spread as evenly as the floor allows.
##
## Physics-free like [GSSpawnFloorSampler] (the game passes `ray_fn`), but it floods outward from the map's own sites over floor cells that step into each other, so a roof, a sealed room or the void under the level never gets a site. A site is kept only when a standing player fits (free ring at knee, waist and head), the ground is level round it (no ledge or pit within the ring) and it looks onto open space.

## Whether the farthest-point picks run in GameSpice Sim where its library has them: the same sites as the script.
static var native := true

## Cell size in metres; raised automatically when the bounds would need more than [member max_cells].
var cell: float = 1.0
## Highest step up or drop between neighbouring cells that still counts as walkable (stairs, ramps, kerbs).
var step_height: float = 1.0
## Free height above the floor a standing player needs.
var head_room: float = 1.9
## Free radius round a site, in metres: the distance a site keeps from walls and props.
var clearance: float = 1.0
## A site must see at least this far in some direction; it is turned to face the longest.
var open_min: float = 4.0
## How far the open-space look reaches.
var open_range: float = 20.0
## Cells the flood may visit (0 = unlimited).
var max_cells: int = 250000
## Closest two sites may be, in metres; the sampling stops when no spot is further than this from every site (0 = never stops early).
var min_gap: float = 2.0
## `hazard_fn(position: Vector3) -> bool` is true where a site would be unsafe (a hurt volume, a kill plane); optional.
var hazard_fn: Callable = Callable()

var _nx := 0
var _nz := 0
var _step := 1.0
var _origin := Vector2.ZERO
var _floor := PackedFloat32Array()
var _ray: Callable


## Sites (id `gen_N`, source generated) up to [param need], placed furthest from [param existing] and from each other.
func sample(bounds: AABB, need: int, existing: Array[Vector3], ray_fn: Callable) -> Array[GSSpawnSite]:
	var out: Array[GSSpawnSite] = []

	if need <= 0 or not ray_fn.is_valid() or bounds.size.x <= 0.0 or bounds.size.z <= 0.0:
		return out

	_ray = ray_fn
	_setup_grid(bounds)
	var cells := _flood(bounds, existing)

	if cells.is_empty():
		return out

	var spots := PackedVector3Array()

	for ci in cells:
		spots.append(_centre(ci))

	var gap2 := min_gap * min_gap
	var spread := _find_spread()

	if spread != null:
		spread.open(spots, PackedVector3Array(existing))  # perf-lint: allow dynamic_call gs-sim may be absent; once per sampling

		while out.size() < need:
			var pick: int = spread.farthest(gap2)  # perf-lint: allow dynamic_call one call for a walk of every spot

			if pick < 0:
				break

			if _stand(spots[pick], out):
				spread.take(pick)  # perf-lint: allow dynamic_call one call for a walk of every spot
			else:
				spread.refuse(pick)  # perf-lint: allow dynamic_call gs-sim may be absent; once per refused spot

		return out

	_spread_script(spots, existing, need, gap2, out)
	return out


static func _find_spread() -> Object:
	return ClassDB.instantiate(&"GSSimSpawnSpread") if native and ClassDB.class_exists(&"GSSimSpawnSpread") else null


## The picks without GameSpice Sim; `GSSimSpawnSpread` makes the same ones.
func _spread_script(spots: PackedVector3Array, existing: Array[Vector3], need: int, gap2: float, out: Array[GSSpawnSite]) -> void:
	var near := PackedFloat32Array()
	near.resize(spots.size())
	near.fill(INF)

	for e in existing:
		for i in spots.size():
			near[i] = minf(near[i], spots[i].distance_squared_to(e))

	var dead := {}

	while out.size() < need:
		var best := -1
		var best_d := -1.0

		for i in spots.size():
			if near[i] > best_d and not dead.has(i):
				best_d = near[i]
				best = i

		if best < 0 or best_d <= gap2:
			break

		if not _stand(spots[best], out):
			dead[best] = true
			continue

		for i in spots.size():
			near[i] = minf(near[i], spots[i].distance_squared_to(spots[best]))


## Adds a site at [param at] to [param out] when a player can stand there.
func _stand(at: Vector3, out: Array[GSSpawnSite]) -> bool:
	var yaw := _validate(at)

	if is_nan(yaw):
		return false

	var site := GSSpawnSite.point(StringName("gen_%d" % out.size()), at, yaw)
	site.source = GSSpawnFloorSampler.GENERATED
	out.append(site)
	return true


func _setup_grid(bounds: AABB) -> void:
	_step = maxf(cell, 0.25)

	if max_cells > 0:
		_step = maxf(_step, sqrt(bounds.size.x * bounds.size.z / float(max_cells)))

	_nx = maxi(int(ceil(bounds.size.x / _step)), 1)
	_nz = maxi(int(ceil(bounds.size.z / _step)), 1)
	_origin = Vector2(bounds.position.x, bounds.position.z)
	_floor.resize(_nx * _nz)
	_floor.fill(NAN)


func _centre(ci: int) -> Vector3:
	return Vector3(_origin.x + (ci % _nx + 0.5) * _step, _floor[ci], _origin.y + (ci / _nx + 0.5) * _step)


func _cell_of(p: Vector3) -> int:
	var ix := int((p.x - _origin.x) / _step)
	var iz := int((p.z - _origin.y) / _step)

	if ix < 0 or iz < 0 or ix >= _nx or iz >= _nz:
		return -1

	return iz * _nx + ix


## The floor height under `(x, z)` within a step of `from_y`, or NAN: level enough, with head room.
func _floor_at(x: float, z: float, from_y: float) -> float:
	var hit: Variant = _ray.call(Vector3(x, from_y + step_height, z), Vector3(x, from_y - step_height, z))

	if not (hit is Dictionary) or (hit as Dictionary).is_empty():
		return NAN

	if ((hit as Dictionary).get("normal", Vector3.UP) as Vector3).y < 0.7:
		return NAN

	var at: Vector3 = (hit as Dictionary)["position"]

	if _blocked(at + Vector3(0.0, 0.1, 0.0), at + Vector3(0.0, head_room, 0.0)):
		return NAN

	return at.y


func _blocked(from: Vector3, to: Vector3) -> bool:
	var hit: Variant = _ray.call(from, to)
	return hit is Dictionary and not (hit as Dictionary).is_empty()


## Breadth-first from the existing sites (or the cell nearest the middle when there are none); returns the cell indices reached.
func _flood(bounds: AABB, existing: Array[Vector3]) -> PackedInt32Array:
	var queue := PackedInt32Array()
	var seeds: Array[Vector3] = existing.duplicate()

	if seeds.is_empty():
		seeds.append(bounds.get_center())

	for s in seeds:
		var ci := _cell_of(s)

		if ci < 0 or not is_nan(_floor[ci]):
			continue

		var fy := _floor_at(s.x, s.z, s.y if not existing.is_empty() else bounds.position.y + bounds.size.y * 0.5)

		if is_nan(fy):
			if existing.is_empty():
				continue

			fy = s.y

		_floor[ci] = fy
		queue.append(ci)

	var head := 0
	var dirs := [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]

	while head < queue.size():
		var ci := queue[head]
		head += 1
		var ix := ci % _nx
		var iz := ci / _nx
		var y0 := _floor[ci]
		var c0 := _centre(ci)

		for d: Vector2i in dirs:
			var jx := ix + d.x
			var jz := iz + d.y

			if jx < 0 or jz < 0 or jx >= _nx or jz >= _nz or not is_nan(_floor[jz * _nx + jx]):
				continue

			var x := _origin.x + (jx + 0.5) * _step
			var z := _origin.y + (jz + 0.5) * _step
			var y1 := _floor_at(x, z, y0)

			if is_nan(y1) or _blocked(c0 + Vector3(0.0, 0.5, 0.0), Vector3(x, y1 + 0.5, z)):
				continue

			_floor[jz * _nx + jx] = y1
			queue.append(jz * _nx + jx)

	return queue


## The yaw a site at `at` should face, or NAN when a standing player does not fit, the ground is not level round it, there is no open space to look onto, or it is a hazard.
func _validate(at: Vector3) -> float:
	if hazard_fn.is_valid() and bool(hazard_fn.call(at)):
		return NAN

	var ring := 8

	for k in ring:
		var a := TAU * k / ring
		var out := Vector3(cos(a), 0.0, sin(a))

		for h in [0.4, 0.9, 1.7]:
			if _blocked(at + Vector3(0.0, h, 0.0), at + Vector3(0.0, h, 0.0) + out * clearance):
				return NAN

		var edge := at + out * clearance * 0.7
		var g: Variant = _ray.call(edge + Vector3(0.0, step_height * 0.5, 0.0), edge - Vector3(0.0, step_height, 0.0))

		if not (g is Dictionary) or (g as Dictionary).is_empty():
			return NAN

		if absf(((g as Dictionary)["position"] as Vector3).y - at.y) > step_height * 0.5:
			return NAN

	var eye := at + Vector3(0.0, 1.6, 0.0)
	var longest := 0.0
	var yaw := NAN

	for k in 16:
		var a := TAU * k / 16.0
		var dir := Vector3(cos(a), 0.0, sin(a))
		var h: Variant = _ray.call(eye, eye + dir * open_range)
		var length := open_range if not (h is Dictionary) or (h as Dictionary).is_empty() else eye.distance_to((h as Dictionary)["position"])

		if length > longest:
			longest = length
			yaw = atan2(-dir.x, -dir.z)

	return yaw if longest >= open_min else NAN
