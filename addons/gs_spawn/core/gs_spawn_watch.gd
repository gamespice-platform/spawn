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
var _kind_names: Array[StringName] = []
var _wanted := PackedInt64Array()

# The movers told of by [method report]: a slot each, and a number for the native rows, which know no other ids.
var _slots: Dictionary = {}
var _ids: Array = []
var _slot_of: Dictionary = {}
var _numbers := PackedInt64Array()
var _at := PackedVector3Array()
var _goals := PackedByteArray()
var _kinds: Array[StringName] = []
var _next := 1


func _init(p_rules: GSSpawnCullRules = null) -> void:
	if p_rules != null:
		rules = p_rules

	_rows = GSNativeHooks.make(NATIVE, WITHOUT)


## Positions of the living players, for the far and unreachable verdicts.
func set_players(positions: PackedVector3Array) -> void:
	_players = positions


## One mover's state this tick; call for every live mover, it only stores.
func report(id: Variant, position: Vector3, kind: StringName, has_goal: bool) -> void:
	var slot: int = _slots.get(id, -1)

	if slot >= 0:
		_at[slot] = position
		_goals[slot] = int(has_goal)
		_kinds[slot] = kind
		return

	_slots[id] = _ids.size()
	_slot_of[_next] = _ids.size()
	_ids.append(id)
	_numbers.append(_next)
	_at.append(position)
	_goals.append(int(has_goal))
	_kinds.append(kind)
	_next += 1


## Stop watching a mover that left the world. [method open] forgets by itself whoever it is no longer told of.
func forget(id: Variant) -> void:
	var slot: int = _slots.get(id, -1)

	if slot < 0:
		return

	var last := _ids.size() - 1
	_slot_of.erase(_numbers[slot])
	_slots.erase(id)

	if slot != last:
		_ids[slot] = _ids[last]
		_numbers[slot] = _numbers[last]
		_at[slot] = _at[last]
		_goals[slot] = _goals[last]
		_kinds[slot] = _kinds[last]
		_slots[_ids[slot]] = slot
		_slot_of[_numbers[slot]] = slot

	_ids.resize(last)
	_numbers.resize(last)
	_at.resize(last)
	_goals.resize(last)
	_kinds.resize(last)


## Advance the clock and sample this tick's share of the reported movers; returns the verdicts found.
func advance(delta: float) -> Array[GSSpawnVerdict]:
	var at := PackedVector3Array()
	var goals := PackedByteArray()
	var kinds: Array[StringName] = []

	for number in open(_numbers, delta):
		var slot: int = _slot_of[number]
		at.append(_at[slot])
		goals.append(_goals[slot])
		kinds.append(_kinds[slot])

	var out := judge(at, goals, kinds)

	for v in out:
		v.id = _ids[_slot_of[v.id]]

	return out


## The first half of a tick: [param ids] are every living mover. Returns the ids [method judge] wants to hear about.
func open(ids: PackedInt64Array, delta: float) -> PackedInt64Array:
	var t0 := Time.get_ticks_usec()
	now += delta

	if _rows == null:
		return PackedInt64Array()

	var _set: bool = _rows.set_rules(PackedFloat64Array([1.0 if rules.enabled else 0.0, rules.sample_sec, rules.max_per_tick,  # perf-lint: allow dynamic_call one call a tick
		rules.kill_y, rules.stuck_radius, rules.stuck_sec, rules.probe_sec, rules.off_nav_sec, rules.unreachable_sec,
		rules.far_distance, rules.far_sec]))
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
	var numbers := PackedByteArray()

	for kind in kinds:
		var number := _kind_names.find(kind)

		if number < 0:
			number = _kind_names.size()
			_kind_names.append(kind)

		numbers.append(number)

	var due: int = _rows.due()  # perf-lint: allow dynamic_call one call a tick
	var flags := _probe(at, goals) if nav_distance_fn.is_valid() or reachable_fn.is_valid() else goals
	var found: PackedFloat64Array = _rows.judge(at, flags, numbers, _players)  # perf-lint: allow dynamic_call one call for every sample of the tick
	samples += due
	max_visited = maxi(max_visited, due)

	for i in range(0, found.size(), 3):
		var row := int(found[i])
		var v := GSSpawnVerdict.new()
		v.id = _wanted[row]
		v.kind = kinds[row]
		v.category = int(found[i + 1])
		v.seconds = found[i + 2]
		v.position = at[row]
		v.time = now
		out.append(v)

	last_advance_usec += Time.get_ticks_usec() - t0
	max_advance_usec = maxi(max_advance_usec, last_advance_usec)
	return out


## [param goals] with the answers of the game's own probes added, for the rows whose turn it is.
func _probe(at: PackedVector3Array, goals: PackedByteArray) -> PackedByteArray:
	var flags := goals.duplicate()
	var probing: PackedByteArray = _rows.probing()  # perf-lint: allow dynamic_call one call a tick

	for i in probing.size():
		var pos := at[i]

		if probing[i] == 0 or not pos.is_finite() or pos.y < rules.kill_y:
			continue

		if nav_distance_fn.is_valid():
			flags[i] |= 2 | (4 if float(nav_distance_fn.call(pos)) > rules.off_nav_distance else 0)

		if reachable_fn.is_valid() and not _players.is_empty():
			flags[i] |= 8 | (0 if bool(reachable_fn.call(pos)) else 16)

	return flags


## Movers reported and not forgotten, or told of in the last [method open].
func tracked() -> int:
	if not _ids.is_empty() or _rows == null:
		return _ids.size()

	return _rows.tracked()  # perf-lint: allow dynamic_call a readout


## Seconds with a goal, seconds stuck and the longest stretch, per kind.
func kind_stats() -> Dictionary:
	var out := {}

	if _rows == null:
		return out

	var stats: PackedFloat64Array = _rows.kind_stats()  # perf-lint: allow dynamic_call a readout

	for i in range(0, stats.size(), 4):
		out[_kind_names[int(stats[i])]] = {"goal_sec": stats[i + 1], "stuck_sec": stats[i + 2], "longest": stats[i + 3]}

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
