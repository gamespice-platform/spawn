extends GSSpawnWatch

## [GSSpawnWatch] with its rows kept in GameSpice Sim (`GSSimSpawnWatch`): the same verdicts in the same order.
##
## A tick is two calls instead of a [method GSSpawnWatch.report] per mover: [method open] with every living id says which
## movers are sampled now, [method judge] takes where those are and whether they are going anywhere. The caller works that
## out for one tick's share of the horde only. Get one with [method make], which is null without the library.
## `rules.budget_usec` is not read here: the native walk has no slow part to break off, and `max_per_tick` still holds.

const NATIVE := &"GSSimSpawnWatch"

## Whether [method make] uses the library where it is installed.
static var native := true

var _rows: Object
var _kind_names: Array[StringName] = []
var _wanted := PackedInt64Array()


## A watch on native rows, or null when GameSpice Sim (or this class in it) is not there.
static func make(p_rules: GSSpawnCullRules) -> GSSpawnWatch:
	if not native or not ClassDB.class_exists(NATIVE):
		return null

	var watch: GSSpawnWatch = new(p_rules)
	return watch


func _init(p_rules: GSSpawnCullRules = null) -> void:
	super(p_rules)
	_rows = ClassDB.instantiate(NATIVE)


## Not for this watch: it is told everyone at once, in [method open].
func report(id: Variant, _position: Vector3, _kind: StringName, _has_goal: bool) -> void:
	push_error("GSSpawnWatch on native rows is fed with open() and judge(), not report(): %s" % id)


## [method open] forgets whoever it is no longer told of.
func forget(_id: Variant) -> void:
	pass


func advance(_delta: float) -> Array[GSSpawnVerdict]:
	push_error("GSSpawnWatch on native rows is fed with open() and judge(), not advance()")
	return []


## The first half of a tick: [param ids] are every living mover. Returns the ids [method judge] wants to hear about.
func open(ids: PackedInt64Array, delta: float) -> PackedInt64Array:
	var t0 := Time.get_ticks_usec()
	now += delta
	var _set: bool = _rows.set_rules(PackedFloat64Array([1.0 if rules.enabled else 0.0, rules.sample_sec, rules.max_per_tick,  # perf-lint: allow dynamic_call one call a tick
		rules.kill_y, rules.stuck_radius, rules.stuck_sec, rules.probe_sec, rules.off_nav_sec, rules.unreachable_sec,
		rules.far_distance, rules.far_sec]))
	_wanted = _rows.open(ids, delta)  # perf-lint: allow dynamic_call one call for the whole horde
	last_advance_usec = Time.get_ticks_usec() - t0
	return _wanted


## The ids the last [method open] was no longer told of.
func gone() -> PackedInt64Array:
	return _rows.gone()  # perf-lint: allow dynamic_call one call a tick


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


func tracked() -> int:
	return _rows.tracked()  # perf-lint: allow dynamic_call a readout


func ever_stuck_count() -> int:
	return _rows.ever_stuck()  # perf-lint: allow dynamic_call a readout


func kind_stats() -> Dictionary:
	var out := {}
	var stats: PackedFloat64Array = _rows.kind_stats()  # perf-lint: allow dynamic_call a readout

	for i in range(0, stats.size(), 4):
		out[_kind_names[int(stats[i])]] = {"goal_sec": stats[i + 1], "stuck_sec": stats[i + 2], "longest": stats[i + 3]}

	return out


func worst_spots(limit: int = 5) -> Array:
	var spots: PackedVector3Array = _rows.spots()  # perf-lint: allow dynamic_call a readout
	var counts: PackedInt64Array = _rows.spot_counts()  # perf-lint: allow dynamic_call a readout
	_spots.clear()

	for i in spots.size():
		_spots[spots[i]] = counts[i]

	return super(limit)
