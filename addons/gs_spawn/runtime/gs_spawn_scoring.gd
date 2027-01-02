class_name GSSpawnScoring
extends RefCounted
## The pure half of site choice, all of it GameSpice Sim's: scoring, distances, the scatter draw and the stock conditions. [GSSpawnDirector] keeps the state and passes it in.

static var _native: RefCounted = GSNativeHooks.make(&"GSSimSpawnChoice", "no spawn site is chosen")


## Random over every site by weight, damped near recent picks and living enemies. Priority is ignored: a "preferred" start put every bot in the default area. Only the drawn site is sight-tested (a few rays): with probability [member GSSpawnRules.scatter_seen_factor] sight is ignored, else a seen site is struck and redrawn, up to [member GSSpawnRules.scatter_draws] (0 = the whole pool).
## Reported in `context["scatter_info"]`: `all_seen` (also the bool `context["scatter_all_seen"]`; every candidate seen, so one drawn by squared distance to the nearest enemy) and `relaxed_gap` (the minimum gap vetoed every site and was loosened).
## A site within that gap of a living friend (`context["friends"]`) is left out of the draw altogether while another stands clear. A zero total of the base weights returns null.
# hot-script: hook the native spawn pick does this itself; the script is for a game that overrides it or for reports. Per-tick work here: WRITE IT IN RUST.
static func pick_scatter(
	rules: GSSpawnRules,
	recent: Array[Vector3],
	pool: Array[GSSpawnSite],
	context: Dictionary,
	rng: RandomNumberGenerator
) -> GSSpawnSite:
	return _native.scatter(rules, recent, pool, context, rng) if _native != null else null  # perf-lint: allow dynamic_call one native call


## How far each site of [param pool] is from the nearest of [param points]; INF for none.
static func nearest_distances(pool: Array[GSSpawnSite], points: PackedVector3Array) -> PackedFloat64Array:
	return _native.nearest_distances(pool, points) if _native != null else PackedFloat64Array()  # perf-lint: allow dynamic_call one native call


static func nearest_to(at: Vector3, points: Array) -> float:
	return _native.nearest_to(at, points) if _native != null else INF  # perf-lint: allow dynamic_call one native call


static func score(rules: GSSpawnRules, conditions: Array[GSSpawnCondition], site: GSSpawnSite, context: Dictionary) -> float:
	return _native.score(rules, conditions, site, context) if _native != null else 0.0  # perf-lint: allow dynamic_call one native call


## A stock condition's answer, also for a class that extends one and calls [code]super[/code].
# hot-script: hook the native spawn pick does this itself; the script is for a game that overrides it or for reports. Per-tick work here: WRITE IT IN RUST.
static func allows(condition: GSSpawnCondition, site: GSSpawnSite, context: Dictionary[Variant, Variant]) -> bool:
	return _native.allows(condition, site, context) if _native != null else true  # perf-lint: allow dynamic_call one native call


# hot-script: hook the native spawn pick does this itself; the script is for a game that overrides it or for reports. Per-tick work here: WRITE IT IN RUST.
static func bonus(condition: GSSpawnCondition, site: GSSpawnSite, context: Dictionary[Variant, Variant]) -> float:
	return _native.bonus(condition, site, context) if _native != null else 0.0  # perf-lint: allow dynamic_call one native call


## [method GSSpawnSite.admits] and [method GSSpawnSite.sample], which a game's own site class may override.
# hot-script: hook the native spawn pick does this itself; the script is for a game that overrides it or for reports. Per-tick work here: WRITE IT IN RUST.
static func admits(site: GSSpawnSite, team: StringName, player_class: StringName) -> bool:
	return _native.admits(site, team, player_class) if _native != null else site.enabled  # perf-lint: allow dynamic_call one native call


# hot-script: hook the native spawn pick does this itself; the script is for a game that overrides it or for reports. Per-tick work here: WRITE IT IN RUST.
static func sample(site: GSSpawnSite, rng: RandomNumberGenerator) -> Transform3D:
	return _native.sample(site, rng) if _native != null else Transform3D(Basis(Vector3.UP, site.yaw), site.position)  # perf-lint: allow dynamic_call one native call
