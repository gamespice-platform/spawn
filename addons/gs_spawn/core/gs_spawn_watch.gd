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
## The empty list every answer is a copy of, and the class GameSpice Sim makes each verdict from.
var _none: Array[GSSpawnVerdict] = []
var _verdict_script: Script = GSSpawnVerdict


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
# native-twin: GSSimSpawnWatch.advance_watch
func advance(delta: float) -> Array[GSSpawnVerdict]:
	return _rows.advance_watch(self, delta) if _rows != null else _none


## The first half of a tick: [param ids] are every living mover. Returns the ids [method judge] wants to hear about.
# native-twin: GSSimSpawnWatch.open_watch
func open(ids: PackedInt64Array, delta: float) -> PackedInt64Array:
	return _rows.open_watch(self, ids, delta) if _rows != null else PackedInt64Array()


## The ids the last [method open] was no longer told of.
# native-twin: GSSimSpawnWatch.gone
func gone() -> PackedInt64Array:
	return _rows.gone() if _rows != null else PackedInt64Array()  # perf-lint: allow dynamic_call one call a tick


## The second half: for each id [method open] returned, where it is, whether it has somewhere to go (1 or 0) and its kind.
# native-twin: GSSimSpawnWatch.judge_watch
func judge(at: PackedVector3Array, goals: PackedByteArray, kinds: Array[StringName]) -> Array[GSSpawnVerdict]:
	return _rows.judge_watch(self, at, goals, kinds) if _rows != null else _none
