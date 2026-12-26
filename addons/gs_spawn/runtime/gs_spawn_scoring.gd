class_name GSSpawnScoring
extends RefCounted
## The pure half of site choice: scoring, tie-breaking and the scatter draw. [GSSpawnDirector] keeps the state and passes it in.

## Whether the scatter weights and the draw run in GameSpice Sim where its library has them: the same picks as the script's loops.
static var native := true
static var _kernel: Object = _find_kernel()
## Whether that library also sorts sites against friends and earlier picks (its API level 107).
static var _clears: bool = _kernel != null and _kernel.has_method(&"clear_of")


static func _find_kernel() -> Object:
	return ClassDB.instantiate(&"GSSimSpawnPick") if ClassDB.class_exists(&"GSSimSpawnPick") and ClassDB.class_has_method(&"GSSimSpawnPick", &"scatter_field") else null


## Random over every site by weight, damped near recent picks and living enemies. Priority is ignored: a "preferred" start put every bot in the default area. Only the drawn site is sight-tested (a few rays): with probability [member GSSpawnRules.scatter_seen_factor] sight is ignored, else a seen site is struck and redrawn, up to [member GSSpawnRules.scatter_draws] (0 = the whole pool).
## Reported in `context["scatter_info"]`: `all_seen` (also the bool `context["scatter_all_seen"]`; every candidate seen, so one drawn by squared distance to the nearest enemy) and `relaxed_gap` (the minimum gap vetoed every site and was loosened).
## A site within that gap of a living friend (`context["friends"]`) is left out of the draw altogether while another stands clear. A zero total of the base weights returns null.
static func pick_scatter(
	rules: GSSpawnRules,
	recent: Array[Vector3],
	pool: Array[GSSpawnSite],
	context: Dictionary,
	rng: RandomNumberGenerator
) -> GSSpawnSite:
	var enemies: Array = context.get("enemies", [])
	var info := {"all_seen": false, "relaxed_gap": -1.0, "draws": 0}
	context["scatter_info"] = info
	# Packed once, not per site: the damping reads both lists for every site in the pool.
	var enemy_pts := _packed(enemies)
	var recent_pts := _packed(recent)
	var tick: int = int(context.get("tick", 0))
	var tick_rate: int = int(context.get("tick_rate", 0))
	var kernel: Object = _kernel if native else null
	var friend_pts := _packed(context.get("friends", []))
	pool = _clear_native(rules.scatter_min_gap, pool, friend_pts) if kernel != null and _clears else _clear_of_friends(rules.scatter_min_gap, pool, friend_pts)
	# A weight per site, then their sum, then the gap they were loosened to (-1 when they were not).
	var weights := _field_native(kernel, rules, pool, recent_pts, enemy_pts, tick, tick_rate) if kernel != null else _field(rules, pool, recent_pts, enemy_pts, tick, tick_rate)
	var count := pool.size()
	info["relaxed_gap"] = weights[count + 1]
	var total: float = weights[count]
	weights.resize(count)

	if total <= 0.0:
		return null

	var can_see: Variant = context.get("can_see", null)
	var seen_factor := rules.scatter_seen_factor

	if rules.protection_sec > 0.0:
		seen_factor += (1.0 - seen_factor) * rules.scatter_protection_relief

	# The factor is a chance, rolled once, that this pick ignores sight; a per-draw chance would let a fully seen map through after a few dozen draws.
	var checks: bool = can_see is Callable and (can_see as Callable).is_valid() and not enemies.is_empty() and rng.randf() >= seen_factor
	var site_seen: Variant = context.get("site_seen")
	var seen_w := PackedFloat64Array()
	var draws := 0

	if checks:
		# (weights, total, places, enemies, budget, rng) -> [index or -1, draws, all seen]: every draw in one call; empty leaves them to the loop.
		var ahead: Variant = context.get("scatter_draw") if native else null

		if ahead is Callable and (ahead as Callable).is_valid():
			var found: PackedFloat64Array = (ahead as Callable).call(weights, total, _places(pool), enemy_pts, rules.scatter_draws, rng)  # perf-lint: allow dynamic_call the whole draw in one call, once per spawn

			if not found.is_empty():
				info["draws"] = int(found[1])
				info["all_seen"] = found[2] != 0.0

				if found[0] < 0.0 or found[2] != 0.0:
					context["scatter_all_seen"] = found[2] != 0.0

				return pool[int(found[0])] if found[0] >= 0.0 else null

		seen_w.resize(pool.size())

	while total > 1e-12 and (rules.scatter_draws <= 0 or draws < rules.scatter_draws):
		var roll := rng.randf() * total
		var idx: int = kernel.call(&"draw_site", weights, roll) if kernel != null else _draw_site(weights, roll)

		if idx < 0:
			break

		var drawn := pool[idx]

		if not checks:
			return drawn

		draws += 1
		info["draws"] = draws

		if not seen_by_any(drawn.position, enemies, can_see as Callable, site_seen):
			return drawn

		var d := _nearest_packed(drawn.position, enemy_pts)
		seen_w[idx] = weights[idx] * (d * d + 0.01)
		total -= weights[idx]
		weights[idx] = 0.0

	# Every candidate was in sight (or the sight budget ran out): a seen one, far from enemies by weight, and say so.
	var seen_total := 0.0

	for w in seen_w:
		seen_total += w

	info["all_seen"] = seen_total > 0.0
	context["scatter_all_seen"] = seen_total > 0.0

	if seen_total <= 0.0:
		return null

	var pick := rng.randf() * seen_total
	var last := 0

	for i in seen_w.size():
		if seen_w[i] <= 0.0:
			continue

		last = i
		pick -= seen_w[i]

		if pick <= 0.0:
			break

	return pool[last]


static func _field(rules: GSSpawnRules, pool: Array[GSSpawnSite], recent_pts: PackedVector3Array, enemy_pts: PackedVector3Array, tick: int, tick_rate: int) -> PackedFloat64Array:
	var weights := PackedFloat64Array()
	var total := 0.0
	var gap := rules.scatter_min_gap
	var relaxed := -1.0

	# Loosen the gap, never drop enemies: a gap that vetoes every site (a small map, many recent picks) is halved until something is left.
	while true:
		weights.clear()
		total = 0.0

		for site in pool:
			var w := maxf(site.weight, 0.0)

			if w > 0.0:
				w *= _damping(rules, recent_pts, site.position, enemy_pts, gap)
				w *= _rest_factor(rules, site, tick, tick_rate)

			weights.append(w)
			total += w

		if total > 0.0 or gap <= 0.0:
			break

		gap = gap * 0.5 if gap > 0.05 else 0.0
		relaxed = gap

	weights.append(total)
	weights.append(relaxed)
	return weights


## [method _field] in GameSpice Sim: the sites are packed once and the loops run there.
static func _field_native(kernel: Object, rules: GSSpawnRules, pool: Array[GSSpawnSite], recent_pts: PackedVector3Array, enemy_pts: PackedVector3Array, tick: int, tick_rate: int) -> PackedFloat64Array:
	var count := pool.size()
	var at := PackedVector3Array()
	var own := PackedFloat64Array()
	var used := PackedInt64Array()
	at.resize(count)
	own.resize(count)
	used.resize(count)

	for i in count:
		var site := pool[i]
		at[i] = site.position
		own[i] = site.weight
		used[i] = site.last_used_tick

	var numbers := PackedFloat64Array([rules.scatter_min_gap, rules.scatter_radius, rules.scatter_enemy_radius, rules.scatter_rest_sec, rules.scatter_rest_floor])  # perf-lint: allow alloc five rule numbers, once per spawn
	return kernel.call(&"scatter_field", at, own, used, recent_pts, enemy_pts, numbers, tick, tick_rate)  # perf-lint: allow dynamic_call gs-sim is optional and reached by name, once per spawn


## The site [param roll] is spent on, or the last with weight; -1 when none weighs anything.
static func _draw_site(weights: PackedFloat64Array, roll: float) -> int:
	var idx := -1

	for i in weights.size():
		if weights[i] <= 0.0:
			continue

		idx = i
		roll -= weights[i]

		if roll <= 0.0:
			break

	return idx


## Weight ramp by time since the site was last used: 1 after [member GSSpawnRules.scatter_rest_sec], [member GSSpawnRules.scatter_rest_floor] at once. Off without a tick rate or with rest 0.
static func _rest_factor(rules: GSSpawnRules, site: GSSpawnSite, tick: int, tick_rate: int) -> float:
	if rules.scatter_rest_sec <= 0.0 or tick_rate <= 0:
		return 1.0

	var idle := float(tick - site.last_used_tick) / float(tick_rate)

	if idle >= rules.scatter_rest_sec:
		return 1.0

	return rules.scatter_rest_floor + (1.0 - rules.scatter_rest_floor) * maxf(idle, 0.0) / rules.scatter_rest_sec


static func scatter_damping(rules: GSSpawnRules, recent: Array[Vector3], at: Vector3, enemies: Array) -> float:
	return _damping(rules, _packed(recent), at, _packed(enemies), rules.scatter_min_gap)


## The sites of [param pool] that no friend stands within [param gap] of, the gap halved while that leaves none;
## [param pool] itself with no gap, no friends, or friends on every site.
static func _clear_of_friends(gap: float, pool: Array[GSSpawnSite], friends: PackedVector3Array) -> Array[GSSpawnSite]:
	if friends.is_empty():
		return pool

	while gap > 0.1:
		var clear: Array[GSSpawnSite] = []

		for site in pool:
			if site.weight > 0.0 and _nearest_packed(site.position, friends) >= gap:
				clear.append(site)

		if not clear.is_empty():
			return clear

		gap *= 0.5

	return pool


## [method _clear_of_friends] in GameSpice Sim, which names the sites that stay (none for the whole pool).
static func _clear_native(gap: float, pool: Array[GSSpawnSite], friends: PackedVector3Array) -> Array[GSSpawnSite]:
	if friends.is_empty():
		return pool

	var own := PackedFloat64Array()
	own.resize(pool.size())

	for i in pool.size():
		own[i] = pool[i].weight

	var kept: PackedInt32Array = _kernel.call(&"clear_of", _places(pool), own, friends, gap)  # perf-lint: allow dynamic_call gs-sim is optional and reached by name, once per spawn

	if kept.is_empty():
		return pool

	var clear: Array[GSSpawnSite] = []
	clear.resize(kept.size())

	for i in kept.size():
		clear[i] = pool[kept[i]]

	return clear


static func _places(pool: Array[GSSpawnSite]) -> PackedVector3Array:
	var at := PackedVector3Array()
	at.resize(pool.size())

	for i in pool.size():
		at[i] = pool[i].position

	return at


## [method nearest_distance] of every site of [param pool], in GameSpice Sim where its library has it.
static func nearest_distances(pool: Array[GSSpawnSite], points: PackedVector3Array) -> PackedFloat64Array:
	if native and _clears:
		return _kernel.call(&"nearest_to", _places(pool), points)  # perf-lint: allow dynamic_call gs-sim is optional and reached by name, once per spawn

	var out := PackedFloat64Array()
	out.resize(pool.size())

	for i in pool.size():
		var nearest := INF

		for p in points:
			nearest = minf(nearest, pool[i].position.distance_to(p))

		out[i] = nearest

	return out


static func _packed(points: Array) -> PackedVector3Array:
	var out := PackedVector3Array()
	out.resize(points.size())

	for i in points.size():
		out[i] = points[i] as Vector3

	return out


## The same answer as [method nearest_to]: the minimum of the square roots is the square root of the minimum.
static func _nearest_packed(at: Vector3, points: PackedVector3Array) -> float:
	var nearest_sq := INF

	for p in points:
		var d := at.distance_squared_to(p)

		if d < nearest_sq:
			nearest_sq = d

	return sqrt(nearest_sq)


static func _damping(rules: GSSpawnRules, recent: PackedVector3Array, at: Vector3, enemies: PackedVector3Array, gap: float) -> float:
	var f := 1.0
	var e_near := -1.0
	var r_near := -1.0

	if gap > 0.0:
		e_near = _nearest_packed(at, enemies)

		if e_near < gap:
			return 0.0

		r_near = _nearest_packed(at, recent)

		if r_near < gap:
			return 0.0

	if rules.scatter_radius > 0.0:
		if r_near < 0.0:
			r_near = _nearest_packed(at, recent)

		if r_near < rules.scatter_radius:
			f *= 0.02 + 0.98 * (r_near / rules.scatter_radius)

	if rules.scatter_enemy_radius > 0.0:
		if e_near < 0.0:
			e_near = _nearest_packed(at, enemies)

		if e_near < rules.scatter_enemy_radius:
			var t := e_near / rules.scatter_enemy_radius
			f *= 0.01 + 0.99 * t * t

	return f


static func nearest_to(at: Vector3, points: Array) -> float:
	var nearest := INF

	for p: Variant in points:
		nearest = minf(nearest, at.distance_to(p as Vector3))

	return nearest


## Whether any of [param enemies] sees [param at]: [param site_seen]'s one answer when the game has it, else [param can_see] of each.
static func seen_by_any(at: Vector3, enemies: Array, can_see: Callable, site_seen: Variant = null) -> bool:
	if site_seen is Callable and (site_seen as Callable).is_valid():
		return not enemies.is_empty() and bool((site_seen as Callable).call(at, enemies))  # perf-lint: allow dynamic_call one question for all enemies

	for e: Variant in enemies:
		if bool(can_see.call(e as Vector3, at)):
			return true

	return false


## Highest scorer, with ties broken by priority and then by id.
##
## Deterministic ties: scene-tree order differs between a client and a server that loaded the level differently.
static func best(pool: Array[GSSpawnSite], scorer: Callable) -> GSSpawnSite:
	var best: GSSpawnSite = null
	var best_score := -INF

	for site in pool:
		var s := float(scorer.call(site))

		if best == null or s > best_score:
			best = site
			best_score = s
			continue

		if is_equal_approx(s, best_score):
			if site.priority > best.priority:
				best = site
			elif site.priority == best.priority and String(site.id) < String(best.id):
				best = site

	return best


static func score(rules: GSSpawnRules, conditions: Array[GSSpawnCondition], site: GSSpawnSite, context: Dictionary) -> float:
	var score := float(site.priority) * rules.priority_weight

	var enemies: Array = context.get("enemies", [])
	var friends: Array = context.get("friends", [])

	var enemy_d := nearest_distance(site, enemies)
	if enemy_d < INF:
		score += enemy_d * rules.enemy_distance_weight

	var friend_d := nearest_distance(site, friends)
	if friend_d < INF:
		score += friend_d * rules.friend_distance_weight

	var tick := int(context.get("tick", 0))
	var cooldown := site.cooldown_ticks if site.cooldown_ticks >= 0 else rules.cooldown_ticks

	if cooldown > 0 and tick - site.last_used_tick < cooldown:
		score -= rules.cooldown_penalty

	score -= rules.occupancy_penalty * float(site.occupants)

	var can_see: Variant = context.get("can_see", null)

	if can_see is Callable and (can_see as Callable).is_valid():
		if seen_by_any(site.position, enemies, can_see as Callable, context.get("site_seen")):
			score -= rules.visible_penalty

	for condition in conditions:
		if condition != null and condition.enabled:
			score += condition.bonus(site, context)

	return score


## Distance to the nearest of a set of points, or INF when the set is empty.
##
## INF, not zero: an empty list means "no information", and zero would make every site equally terrible.
static func nearest_distance(site: GSSpawnSite, points: Array) -> float:
	var nearest := INF

	for p: Variant in points:
		var d := site.position.distance_to(p as Vector3)
		if d < nearest:
			nearest = d

	return nearest
