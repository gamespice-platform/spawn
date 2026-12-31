class_name GSSpawnCull
extends RefCounted

## Turns watch verdicts into one decision per mover; the host moves, kills or despawns.

const CHANNEL := "spawn"

var rules: GSSpawnCullRules = GSSpawnCullRules.new()
## (position: Vector3, id) -> bool, whether a player can see it. Unset means never seen.
var seen_fn: Callable = Callable()
## Optional appliers for apply(): each takes (id, verdict).
var nudge_fn: Callable = Callable()
var teleport_fn: Callable = Callable()
var despawn_fn: Callable = Callable()
var kill_fn: Callable = Callable()

var counts: Dictionary = {}
var by_category: Dictionary = {}

var _state: Dictionary = {}

## The judge and the pass are GameSpice Sim's; a game's own [method decide], [method process] or rules are still asked.
var _native: RefCounted = GSNativeHooks.make(&"GSSimSpawnWatch", "stuck, fallen and lost movers are not culled")


func _init(p_rules: GSSpawnCullRules = null) -> void:
	if p_rules != null:
		rules = p_rules


## One decision for one verdict (IGNORE with a reason when nothing is due).
func decide(v: GSSpawnVerdict) -> GSSpawnDecision:
	var d := GSSpawnDecision.new()
	d.id = v.id
	d.verdict = v

	if _native == null:
		d.reason = "disabled"
		return d

	_native.cull_decide(self, v, d)  # perf-lint: allow dynamic_call gs-sim judges

	if d.action != GSSpawnDecision.Action.IGNORE:
		GSLog.debug(CHANNEL, "cull decision", {"mover": str(v.id), "verdict": GSSpawnVerdict.category_name(v.category),
			"action": GSSpawnDecision.action_name(d.action), "at": str(v.position.snappedf(0.1))})

	return d


## Decisions for a batch of verdicts: at most one per mover, its worst verdict, IGNOREs left out.
func process(verdicts: Array[GSSpawnVerdict]) -> Array[GSSpawnDecision]:
	var out: Array[GSSpawnDecision] = []

	if _native != null:
		out.assign(_native.cull_process(self, verdicts))  # perf-lint: allow dynamic_call one call a pass

	return out


## Hand decisions to the applier callables; returns how many were applied.
func apply(decisions: Array[GSSpawnDecision]) -> int:
	return _native.cull_apply(self, decisions) if _native != null else 0  # perf-lint: allow dynamic_call one call a pass


## Drop a mover's nudge and cooldown state once it has left the world.
func forget(id: Variant) -> void:
	_state.erase(id)


func describe() -> String:
	var parts: PackedStringArray = []

	for a in counts:
		parts.append("%s %d" % [GSSpawnDecision.action_name(a), counts[a]])

	return "GSSpawnCull(%s, %d tracked%s)" % ["on" if rules.enabled else "off", _state.size(), ", " + ", ".join(parts) if not parts.is_empty() else ""]


func describe_lines() -> PackedStringArray:
	var lines := PackedStringArray([describe()])

	for c in by_category:
		lines.append("  %s: %d" % [GSSpawnVerdict.category_name(c), by_category[c]])

	return lines
