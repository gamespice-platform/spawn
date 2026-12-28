class_name GSSpawnWatch
extends RefCounted

## Finds movers that are stuck, off the navigation, fallen out, cut off or lost; decides nothing.
## The rows and rules are GameSpice Sim's (`GSSimSpawnWatch`), two calls a tick; without the library nothing is found and
## the log says so once. A host tells it of one mover at a time ([method report], [method advance]), or of a whole horde
## ([method open], [method judge]), which asks only for the movers whose sample is due. One watch takes one of the two.

const NATIVE := &"GSSimSpawnWatch"
const WITHOUT := "stuck, fallen and lost movers are not found"

var rules: GSSpawnCullRules = GSSpawnCullRules.new()
## (position: Vector3) -> float, metres from the navigation. Unset skips the off-nav verdict.
var nav_distance_fn: Callable = Callable()
## (position: Vector3) -> bool, whether any living player has a path to it. Unset skips unreachable.
var reachable_fn: Callable = Callable()
## The watch's clock, advanced by [method advance] or [method open].
var now: float = 0.0
var samples: int = 0
var max_visited: int = 0
var last_advance_usec: int = 0
var max_advance_usec: int = 0

var _rows: Object
var _players: PackedVector3Array = PackedVector3Array()
var _wanted := PackedInt64Array()


func _init(p_rules: GSSpawnCullRules = null) -> void:
	if p_rules != null:
		rules = p_rules

	_rows = GSNativeHooks.make(NATIVE, WITHOUT)


## Positions of the living players, for the far and unreachable verdicts.
func set_players(positions: PackedVector3Array) -> void:
	_players = positions


## One mover's state this tick; call for every live mover, it only stores.
func report(id: Variant, position: Vector3, kind: StringName, has_goal: bool) -> void:
	if _rows != null:
		_rows.report(id, position, kind, has_goal)  # perf-lint: allow dynamic_call gs-sim holds the rows


## Stop watching a mover that left the world. [method open] forgets by itself whoever it is no longer told of.
func forget(id: Variant) -> void:
	if _rows != null:
		_rows.forget(id)  # perf-lint: allow dynamic_call gs-sim holds the rows


## Advance the clock and sample this tick's share of the reported movers; returns the verdicts found.
func advance(delta: float) -> Array[GSSpawnVerdict]:
	var t0 := Time.get_ticks_usec()
	now += delta

	if _rows == null:
		return []

	_tell_rules()
	var found: Array = _rows.advance(delta, _players, nav_distance_fn, rules.off_nav_distance, reachable_fn)  # perf-lint: allow dynamic_call one call a tick
	_count(t0)
	var out: Array[GSSpawnVerdict] = []

	for row: Array in found:
		out.append(_verdict(row[0], row))

	return out


## The first half of a tick: [param ids] are every living mover. Returns the ids [method judge] wants to hear about.
func open(ids: PackedInt64Array, delta: float) -> PackedInt64Array:
	var t0 := Time.get_ticks_usec()
	now += delta

	if _rows == null:
		return PackedInt64Array()

	_tell_rules()
	_wanted = _rows.open(ids, delta)  # perf-lint: allow dynamic_call one call for the whole horde
	last_advance_usec = Time.get_ticks_usec() - t0
	return _wanted


## The ids the last [method open] was no longer told of.
func gone() -> PackedInt64Array:
	return _rows.gone() if _rows != null else PackedInt64Array()  # perf-lint: allow dynamic_call one call a tick


## The second half: for each id [method open] returned, where it is, whether it has somewhere to go (1 or 0) and its kind.
func judge(at: PackedVector3Array, goals: PackedByteArray, kinds: Array[StringName]) -> Array[GSSpawnVerdict]:
	var out: Array[GSSpawnVerdict] = []

	if _wanted.is_empty() or at.size() != _wanted.size():
		return out

	var t0 := Time.get_ticks_usec()
	var found: Array = _rows.judge(at, goals, kinds, _players, nav_distance_fn, rules.off_nav_distance, reachable_fn)  # perf-lint: allow dynamic_call one call for every sample of the tick
	_count(t0 - last_advance_usec)

	for row: Array in found:
		out.append(_verdict(_wanted[row[0]], row))

	return out


func _tell_rules() -> void:
	var _set: bool = _rows.set_rules(PackedFloat64Array([1.0 if rules.enabled else 0.0, rules.sample_sec, rules.max_per_tick,  # perf-lint: allow dynamic_call one call a tick
		rules.kill_y, rules.stuck_radius, rules.stuck_sec, rules.probe_sec, rules.off_nav_sec, rules.unreachable_sec,
		rules.far_distance, rules.far_sec]))


## The tick's own time and share, after its samples were judged.
func _count(t0: int) -> void:
	var due: int = _rows.due()  # perf-lint: allow dynamic_call one call a tick
	samples += due
	max_visited = maxi(max_visited, due)
	last_advance_usec = Time.get_ticks_usec() - t0
	max_advance_usec = maxi(max_advance_usec, last_advance_usec)


## A native verdict row (`[_, kind, category, seconds, position]`) about [param id].
func _verdict(id: Variant, row: Array) -> GSSpawnVerdict:
	var v := GSSpawnVerdict.new()
	v.id = id
	v.kind = row[1]
	v.category = row[2]
	v.seconds = row[3]
	v.position = row[4]
	v.time = now
	return v


## Movers reported and not forgotten, or told of in the last [method open].
func tracked() -> int:
	return _rows.tracked() if _rows != null else 0  # perf-lint: allow dynamic_call a readout


## Seconds with a goal, seconds stuck and the longest stretch, per kind.
func kind_stats() -> Dictionary:
	var out := {}

	if _rows == null:
		return out

	var stats: PackedFloat64Array = _rows.kind_stats()  # perf-lint: allow dynamic_call a readout

	for i in range(0, stats.size(), 4):
		out[_rows.kind_name(int(stats[i]))] = {"goal_sec": stats[i + 1], "stuck_sec": stats[i + 2], "longest": stats[i + 3]}

	return out


func ever_stuck_count() -> int:
	return _rows.ever_stuck() if _rows != null else 0  # perf-lint: allow dynamic_call a readout


## The worst stuck spots, rounded to 4 m, as [cell, count] pairs, worst first.
func worst_spots(limit: int = 5) -> Array:
	var pairs: Array = []

	if _rows == null:
		return pairs

	var spots: PackedVector3Array = _rows.spots()  # perf-lint: allow dynamic_call a readout
	var counts: PackedInt64Array = _rows.spot_counts()  # perf-lint: allow dynamic_call a readout

	for i in spots.size():
		pairs.append([spots[i], counts[i]])

	pairs.sort_custom(func(a: Array, b: Array) -> bool: return a[1] > b[1])
	return pairs.slice(0, limit)


func describe() -> String:
	return "GSSpawnWatch(%s, %d tracked, %d samples, last %d us)" % [
		"on" if rules.enabled else "off", tracked(), samples, last_advance_usec]


func describe_lines() -> PackedStringArray:
	var lines := PackedStringArray([describe()])
	lines.append("  ever stuck %d, max advance %d us, max visited %d" % [ever_stuck_count(), max_advance_usec, max_visited])

	var kinds := kind_stats()

	for kind in kinds:
		var k: Dictionary = kinds[kind]
		lines.append("  %s: goal %.1fs stuck %.1fs longest %.1fs" % [kind, k["goal_sec"], k["stuck_sec"], k["longest"]])

	for pair in worst_spots(3):
		lines.append("  spot %s x%d" % [(pair[0] as Vector3), pair[1]])

	return lines
