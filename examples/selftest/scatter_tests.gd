extends "res://examples/selftest/strategy_tests.gd"

## The free-for-all scatter strategy, team filtering, authored overrides and the floor sampler.


func _grid_director(rules: GSSpawnRules) -> GSSpawnDirector:
	var d := _director(rules)

	# A 10 x 10 grid over 100 m; the first 10 sites (a 30 m corner) are the "default area" with the top priority.
	for ix in 10:
		for iz in 10:
			var s := GSSpawnSite.point(StringName("g%d_%d" % [ix, iz]), Vector3(ix * 10.0 + 5.0, 0.0, iz * 10.0 + 5.0))
			s.priority = 10 if ix < 3 and iz < 3 else 0
			d.add_site(s)

	return d


func _test_scatter() -> void:
	_section("Scatter: free-for-all spreads over the whole map")
	var rules := GSSpawnRules.deathmatch()
	_check(rules.strategy == "scatter,map" and rules.validate().ok, "the deathmatch preset scatters and is valid")
	var d := _grid_director(rules)
	var regions := {}
	var in_default := 0
	var total := 400

	for i in total:
		var res := d.choose(GSSpawnRequest.make("p%d" % (i % 24), &"", &"", i * 7))
		var o: Vector3 = (res.value as GSSpawnChoice).transform.origin
		regions[Vector2i(int(o.x / 25.0), int(o.z / 25.0))] = true

		if o.x < 30.0 and o.z < 30.0:
			in_default += 1

	_check(regions.size() == 16, "every one of the 16 map regions is used in %d spawns (%d)" % [total, regions.size()])
	var share := float(in_default) / float(total)
	_check(share <= 0.16, "the high-priority default corner (9 of 100 sites) gets %.0f%% of spawns, not the majority" % (share * 100.0))

	var d2 := _grid_director(rules)
	var res_a := d2.choose(GSSpawnRequest.make("bot1", &"", &"", 5))
	var d3 := _grid_director(rules)
	var res_b := d3.choose(GSSpawnRequest.make("bot1", &"", &"", 5))
	_check((res_a.value as GSSpawnChoice).site.id == (res_b.value as GSSpawnChoice).site.id, "the same request on a fresh director is the same site")

	var recent_gap := INF
	var last: Vector3 = Vector3(1e6, 0.0, 1e6)
	var d4 := _grid_director(rules)
	var near_repeat := 0

	for i in 60:
		var o4: Vector3 = (d4.choose(GSSpawnRequest.make("q", &"", &"", i)).value as GSSpawnChoice).transform.origin
		recent_gap = minf(recent_gap, o4.distance_to(last)) if i > 0 else recent_gap
		near_repeat += 1 if o4.distance_to(last) < 1.0 else 0
		last = o4

	_check(near_repeat == 0, "no site is picked twice running (%d repeats)" % near_repeat)

	_test_scatter_batches(rules)
	_test_scatter_enemies(rules)
	_test_scatter_sight(rules)
	_test_scatter_friends(rules)
	_test_scatter_native()


## A round start in a team mode: the team-mates already standing are friends, not enemies, and
## the pick put the next body inside them.
func _test_scatter_friends(rules: GSSpawnRules) -> void:
	var placed: Array = []
	var make := func() -> GSSpawnDirector:
		var d := _director(rules)
		for i in 20:
			d.add_site(GSSpawnSite.point(StringName("f%d" % i), Vector3(i * 4.0, 0.0, 0.0)))
		d.friends_fn = func(_t: StringName, _k: String) -> Array: return placed
		return d

	for i in 15:
		placed.append(Vector3(i * 4.0, 0.0, 0.0))

	var inside := 0

	for i in 40:
		var d: GSSpawnDirector = make.call()
		var at: Vector3 = (d.choose(GSSpawnRequest.make("p%d" % i, &"red", &"", i)).value as GSSpawnChoice).transform.origin
		inside += 1 if GSSpawnScoring.nearest_to(at, placed) < rules.scatter_min_gap else 0

	_check(inside == 0, "never on a standing team-mate while a free site exists (%d of 40)" % inside)

	placed.clear()
	var round_start: GSSpawnDirector = make.call()
	var shared := 0

	for i in 20:
		var at2: Vector3 = (round_start.choose(GSSpawnRequest.make("r%d" % i, &"red", &"", 1)).value as GSSpawnChoice).transform.origin
		shared += 1 if GSSpawnScoring.nearest_to(at2, placed) < rules.scatter_min_gap else 0
		placed.append(at2)

	_check(shared == 0, "20 team-mates spawned in one tick on 20 sites: nobody shares one (%d do)" % shared)
	_check(round_start.choose(GSSpawnRequest.make("late", &"red", &"", 1)).ok, "with every site held a 21st still spawns")


func _test_scatter_batches(rules: GSSpawnRules) -> void:
	var db := _grid_director(rules)
	var placed: Array = []
	db.enemies_fn = func(_t: StringName, _k: String) -> Array: return placed
	var used := {}
	var shared := 0
	var per_site := {}

	for i in 32:
		var cb := db.choose(GSSpawnRequest.make("b%d" % i, &"", &"", 900)).value as GSSpawnChoice
		placed.append(cb.transform.origin)
		shared += 1 if used.has(cb.site.id) else 0
		used[cb.site.id] = true

	_check(shared == 0, "32 players spawning on one tick share no point (%d shared)" % shared)

	for r in 40:
		placed.clear()

		for i in 32:
			var cr := db.choose(GSSpawnRequest.make("b%d" % i, &"", &"", 1000 + r)).value as GSSpawnChoice
			placed.append(cr.transform.origin)
			per_site[cr.site.id] = int(per_site.get(cr.site.id, 0)) + 1

	var most := 0

	for k in per_site:
		most = maxi(most, int(per_site[k]))

	_check(most <= 1280 * 4 / 100, "over 40 batches no point takes more than 4%% of spawns (%d of 1280)" % most)
	_check(per_site.size() >= 90, "over 40 batches nearly every one of the 100 points is used (%d)" % per_site.size())


func _test_scatter_enemies(rules: GSSpawnRules) -> void:
	var seen := _grid_director(rules)
	var enemy := Vector3(55.0, 0.0, 55.0)
	seen.enemies_fn = func(_t: StringName, _k: String) -> Array: return [enemy]
	var close := 0

	for i in 200:
		var o5: Vector3 = (seen.choose(GSSpawnRequest.make("v%d" % (i % 9), &"", &"", i * 3)).value as GSSpawnChoice).transform.origin
		close += 1 if o5.distance_to(enemy) < rules.scatter_enemy_radius else 0

	_check(close <= 16, "spawns within %.0f m of a living enemy are rare (%d of 200)" % [rules.scatter_enemy_radius, close])

	var blind := _grid_director(rules)
	blind.enemies_fn = func(_t: StringName, _k: String) -> Array: return [Vector3(5.0, 1.0, 5.0)]
	blind.can_see_fn = func(_from: Vector3, to: Vector3) -> bool: return to.x < 50.0
	var visible := 0

	for i in 200:
		var o6: Vector3 = (blind.choose(GSSpawnRequest.make("w%d" % (i % 9), &"", &"", i * 5)).value as GSSpawnChoice).transform.origin
		visible += 1 if o6.x < 50.0 else 0

	_check(visible <= 30, "sites an enemy can see are mostly skipped (%d of 200)" % visible)


func _test_scatter_sight(rules: GSSpawnRules) -> void:
	_section("Scatter: sight is exhausted, not sampled eight times")
	# Only the three sites at x < 20 on one row are unseen: the old 8-draw rejection missed them most of the time.
	var seen := 0

	for i in 100:
		var d := _grid_director(rules)
		d.enemies_fn = func(_t: StringName, _k: String) -> Array: return [Vector3(95.0, 1.0, 95.0)]
		d.can_see_fn = func(_from: Vector3, to: Vector3) -> bool: return not (to.x < 20.0 and to.z < 10.0)
		var o: Vector3 = (d.choose(GSSpawnRequest.make("s", &"", &"", 100 + i * 977)).value as GSSpawnChoice).transform.origin
		seen += 0 if (o.x < 20.0 and o.z < 10.0) else 1

	# seen_factor 0.05 still lets a few through on purpose; the old 8-draw rejection let most through.
	_check(seen <= 15, "with 2 of 100 sites unseen, seen picks stay near the 5%% factor (%d of 100)" % seen)

	var all := _grid_director(rules)
	all.enemies_fn = func(_t: StringName, _k: String) -> Array: return [Vector3(5.0, 1.0, 5.0)]
	all.can_see_fn = func(_from: Vector3, _to: Vector3) -> bool: return true
	var far := 0
	var warned := 0
	var distinct := {}

	for i in 50:
		var c2 := all.choose(GSSpawnRequest.make("a%d" % (i % 9), &"", &"", i * 13)).value as GSSpawnChoice
		warned += 1 if c2.fell_back and c2.reason != "" else 0
		far += 1 if c2.transform.origin.distance_to(Vector3(5.0, 1.0, 5.0)) > 60.0 else 0
		distinct[c2.transform.origin] = true

	_check(distinct.size() >= 8, "...and varies it: no single far site takes every spawn (%d distinct of 50)" % distinct.size())
	_check(warned >= 40, "when every site is seen the choice says so (%d of 50 flagged)" % warned)
	_check(far >= 40, "...and takes a site far from the enemy (%d of 50 beyond 60 m)" % far)

	var strict := GSSpawnRules.deathmatch()
	strict.scatter_seen_factor = 0.0
	strict.scatter_draws = 1
	var one := _grid_director(strict)
	one.enemies_fn = func(_t: StringName, _k: String) -> Array: return [Vector3(95.0, 1.0, 95.0)]
	one.can_see_fn = func(_from: Vector3, _to: Vector3) -> bool: return true
	_check((one.choose(GSSpawnRequest.make("x", &"", &"", 1)).value as GSSpawnChoice).fell_back, "scatter_draws = 1 stops after one sight test and flags the choice")

	_section("Scatter: a gap that vetoes everything is loosened, enemies kept")
	var tight := GSSpawnRules.deathmatch()
	tight.scatter_min_gap = 5.0
	var small := _director(tight)

	for i in 3:
		small.add_site(GSSpawnSite.point(StringName("t%d" % i), Vector3(i * 3.0, 0.0, 0.0)))

	var enemy := Vector3(0.0, 0.0, 0.0)
	small.enemies_fn = func(_t: StringName, _k: String) -> Array: return [enemy]
	var res := small.choose(GSSpawnRequest.make("g", &"", &"", 5))
	_check(res.ok and (res.value as GSSpawnChoice).transform.origin.distance_to(enemy) >= 2.0, "a 5 m gap on a 6 m map still places the player, away from the enemy")

	_section("Scatter: rested sites are preferred")
	var rr := GSSpawnRules.deathmatch()
	rr.scatter_recent = 0
	var repeats := 0

	for i in 100:
		var rest := _director(rr)
		rest.tick_rate = 60
		rest.add_site(GSSpawnSite.point(&"a", Vector3(0.0, 0.0, 0.0)))
		rest.add_site(GSSpawnSite.point(&"b", Vector3(100.0, 0.0, 0.0)))
		var first := (rest.choose(GSSpawnRequest.make("r", &"", &"", 1000 + i * 977)).value as GSSpawnChoice).site.id
		var again := (rest.choose(GSSpawnRequest.make("r2", &"", &"", 1001 + i * 977)).value as GSSpawnChoice).site.id
		repeats += 1 if first == again else 0

	_check(repeats <= 15, "the site used a tick ago is rarely drawn again (%d of 100; ~50 without the rest ramp)" % repeats)


func _test_team_filter() -> void:
	_section("Scatter: team, enabled and weight filtering")
	var d := _director(GSSpawnRules.deathmatch())
	var red := GSSpawnSite.point(&"red1", Vector3(0.0, 0.0, 0.0), 0.0, &"red")
	var blue := GSSpawnSite.point(&"blue1", Vector3(50.0, 0.0, 0.0), 0.0, &"blue")
	var any := GSSpawnSite.point(&"any1", Vector3(0.0, 0.0, 50.0))
	var off := GSSpawnSite.point(&"off1", Vector3(50.0, 0.0, 50.0))
	off.enabled = false
	var zero := GSSpawnSite.point(&"zero1", Vector3(25.0, 0.0, 25.0))
	zero.weight = 0.0

	for s in [red, blue, any, off, zero]:
		d.add_site(s)

	var red_ok := true
	var blue_ok := true
	var ffa_ids := {}
	var hidden := true

	for i in 120:
		var r := (d.choose(GSSpawnRequest.make("r", &"red", &"", i)).value as GSSpawnChoice).site.id
		var b := (d.choose(GSSpawnRequest.make("b", &"blue", &"", i)).value as GSSpawnChoice).site.id
		var f := (d.choose(GSSpawnRequest.make("f", &"", &"", i)).value as GSSpawnChoice).site.id
		red_ok = red_ok and (r == &"red1" or r == &"any1")
		blue_ok = blue_ok and (b == &"blue1" or b == &"any1")
		ffa_ids[f] = true
		hidden = hidden and f != &"off1" and f != &"zero1" and r != &"zero1" and b != &"zero1"

	_check(red_ok, "red spawns only on red and any-team points")
	_check(blue_ok, "blue spawns only on blue and any-team points")
	_check(ffa_ids.has(&"red1") and ffa_ids.has(&"blue1") and ffa_ids.has(&"any1"), "a team-less (FFA) request reaches every enabled point")
	_check(hidden, "disabled and zero-weight points are never picked")
	_check(red.duplicate_site().weight == 1.0 and zero.duplicate_site().weight == 0.0, "weight survives duplicate_site")


func _flat_ray(from: Vector3, to: Vector3) -> Dictionary:
	if from.y <= to.y or from.x != to.x or from.z != to.z:
		return {}

	if from.x > 60.0 and from.x < 90.0 and from.z > 60.0 and from.z < 90.0:
		return {}

	return {"position": Vector3(from.x, 0.0, from.z), "normal": Vector3.UP}


func _test_floor_sampler() -> void:
	_section("Floor sampler: generated spawn candidates")
	var bounds := AABB(Vector3(0.0, -2.0, 0.0), Vector3(120.0, 20.0, 120.0))
	var made := GSSpawnFloorSampler.sample(bounds, 40, 1.0, _flat_ray)
	_check(made.size() == 40, "asks for 40 and gets 40 (%d)" % made.size())
	var quads := {}
	var in_hole := 0
	var ids := {}

	for s in made:
		quads[Vector2i(int(s.position.x / 60.0), int(s.position.z / 60.0))] = true
		ids[s.id] = true

		if s.position.x > 60.0 and s.position.x < 90.0 and s.position.z > 60.0 and s.position.z < 90.0:
			in_hole += 1

	_check(quads.size() == 4, "all four quarters of the map get candidates (%d)" % quads.size())
	_check(in_hole == 0, "nothing lands where there is no floor")
	_check(ids.size() == made.size() and made[0].source == &"generated", "ids are unique and marked generated")
	_check(GSSpawnFloorSampler.sample(bounds, 5, 1.0, Callable()).is_empty(), "no ray function yields nothing, not an error")

	var rules := GSSpawnRules.deathmatch()
	rules.generate = "when_few"
	rules.generate_count = 24
	var d := _director(rules)
	d.add_site(GSSpawnSite.point(&"only", Vector3(1.0, 0.0, 1.0)))
	d.generate_fn = func(count: int, clearance: float, _map: String) -> Array: return GSSpawnFloorSampler.sample(bounds, count, clearance, _flat_ray)
	var added := d.ensure_generated("m1")
	_check(added == 24 and d.sites().size() == 25, "a map with one site is topped up to 24 generated candidates (%d)" % added)
	var far := 0

	for i in 100:
		var o: Vector3 = (d.choose(GSSpawnRequest.make("g%d" % (i % 7), &"", &"", i * 11)).value as GSSpawnChoice).transform.origin
		far += 1 if o.distance_to(Vector3(1.0, 0.0, 1.0)) > 20.0 else 0

	_check(far >= 85, "scatter uses the generated candidates, not only the lone map site (%d of 100)" % far)


## Nearest hit of a segment against boxes, with the face normal: a stand-in for a game's trace.
func _box_ray(boxes: Array[AABB], from: Vector3, to: Vector3) -> Dictionary:
	var best := INF
	var normal := Vector3.UP
	var span := to - from

	for b in boxes:
		var t0 := 0.0
		var t1 := 1.0
		var n := Vector3.ZERO
		var ok := true

		for axis in 3:
			var lo: float = b.position[axis]
			var hi: float = b.position[axis] + b.size[axis]
			var f: float = from[axis]
			var d: float = span[axis]

			if absf(d) < 0.000001:
				if f < lo or f > hi:
					ok = false
					break

				continue

			var ta := (lo - f) / d
			var tb := (hi - f) / d
			var face := -1.0

			if ta > tb:
				var tmp := ta
				ta = tb
				tb = tmp
				face = 1.0

			if ta > t0:
				t0 = ta
				n = Vector3.ZERO
				n[axis] = face

			t1 = minf(t1, tb)

			if t0 > t1:
				ok = false
				break

		if ok and n != Vector3.ZERO and t0 < best:
			best = t0
			normal = n

	if best == INF:
		return {}

	return {"position": from + span * best, "normal": normal}


func _test_walkable_floor() -> void:
	_section("Walkable floor: top-up sites on floor the players can reach")
	var boxes: Array[AABB] = [
		AABB(Vector3(-40.0, -1.0, -40.0), Vector3(80.0, 1.0, 80.0)),
		AABB(Vector3(-40.0, 0.0, -41.0), Vector3(80.0, 6.0, 1.0)),
		AABB(Vector3(-40.0, 0.0, 40.0), Vector3(80.0, 6.0, 1.0)),
		AABB(Vector3(-41.0, 0.0, -40.0), Vector3(1.0, 6.0, 80.0)),
		AABB(Vector3(40.0, 0.0, -40.0), Vector3(1.0, 6.0, 80.0)),
		AABB(Vector3(10.0, 0.0, 10.0), Vector3(6.0, 6.0, 1.0)),
		AABB(Vector3(-30.0, 3.0, -30.0), Vector3(14.0, 0.5, 14.0)),
	]
	var ray := func(from: Vector3, to: Vector3) -> Dictionary: return _box_ray(boxes, from, to)
	var bounds := AABB(Vector3(-40.0, -1.0, -40.0), Vector3(80.0, 12.0, 80.0))
	var gen := GSSpawnWalkableFloor.new()
	var seeds: Array[Vector3] = [Vector3(-35.0, 0.0, 35.0)]
	var made := gen.sample(bounds, 30, seeds, ray)
	_check(made.size() == 30, "asks for 30 and gets 30 (%d)" % made.size())
	var walls_ok := true
	var under_roof := 0
	var east := 0
	var ids := {}
	var faces_open := true

	for s in made:
		ids[s.id] = true
		east += 1 if s.position.x > 0.0 else 0
		under_roof += 1 if s.position.x < -16.0 and s.position.x > -30.0 and s.position.z < -16.0 and s.position.z > -30.0 and s.position.y > 1.0 else 0

		for dir in [Vector3.RIGHT, Vector3.LEFT, Vector3.FORWARD, Vector3.BACK]:
			if not _box_ray(boxes, s.position + Vector3(0.0, 0.9, 0.0), s.position + Vector3(0.0, 0.9, 0.0) + (dir as Vector3) * 0.9).is_empty():
				walls_ok = false

		var fwd := Vector3(-sin(s.yaw), 0.0, -cos(s.yaw))
		var eye := s.position + Vector3(0.0, 1.6, 0.0)
		var h := _box_ray(boxes, eye, eye + fwd * 4.0)
		faces_open = faces_open and h.is_empty()

	_check(ids.size() == made.size() and made[0].source == &"generated", "ids are unique and marked generated")
	_check(walls_ok, "no site within a metre of a wall")
	_check(faces_open, "every site faces at least four metres of open space")
	_check(under_roof == 0, "nothing lands on the raised slab no ramp leads to")
	_check(east >= 10, "the spread reaches away from the one existing site (%d east)" % east)
	_check(gen.sample(bounds, 5, seeds, Callable()).is_empty(), "no ray function yields nothing, not an error")
	var hazard := GSSpawnWalkableFloor.new()
	hazard.hazard_fn = func(p: Vector3) -> bool: return p.x > 0.0
	var safe := hazard.sample(bounds, 20, seeds, ray)
	var in_hazard := 0

	for s in safe:
		in_hazard += 1 if s.position.x > 0.0 else 0

	_check(not safe.is_empty() and in_hazard == 0, "a hazard keeps sites out of its volume (%d of %d)" % [in_hazard, safe.size()])

	var rules := GSSpawnRules.deathmatch()
	rules.generate = "top_up"
	rules.generate_count = 40
	var d := _director(rules)

	for i in 8:
		d.add_site(GSSpawnSite.point(StringName("m%d" % i), Vector3(-35.0 + i, 0.0, 35.0)))

	d.generate_fn = func(count: int, clearance: float, _map: String) -> Array:
		var w := GSSpawnWalkableFloor.new()
		w.clearance = clearance
		var at: Array[Vector3] = []

		for s in d.sites():
			at.append(s.position)

		return w.sample(bounds, count, at, ray)

	var added := d.ensure_generated("m2")
	_check(added == 32 and d.sites().size() == 40, "top_up asks only for the sites the map lacks (%d added)" % added)
	rules.generate_count = 6
	_check(d.ensure_generated("m2") == 0 and d.sites().size() == 8, "a map that already has enough gets none and loses its old generated ones")


func _test_overrides() -> void:
	_section("Overrides: authored spawn points per map")
	var sites: Array[GSSpawnSite] = [
		GSSpawnSite.point(&"a", Vector3(0.0, 0.0, 0.0)),
		GSSpawnSite.point(&"b", Vector3(10.0, 0.0, 0.0)),
		GSSpawnSite.point(&"c", Vector3(20.0, 0.0, 0.0)),
	]
	var points := {
		"a": {"team": "red", "weight": 3.0, "tags": ["roof"], "pos": [1.0, 2.0, 3.0], "yaw": 1.5},
		"b": {"removed": true},
		"n1": {"pos": [5.0, 0.0, 5.0], "team": "blue", "enabled": false},
		"ghost": {"removed": true},
		"bad": {"team": "x"},
	}
	var n := GSSpawnOverrides.apply(sites, points)
	_check(n == 3, "patch, removal and addition took effect, a ghost and a position-less addition did not (%d)" % n)
	_check(sites.size() == 3 and sites[0].team == &"red" and sites[0].weight == 3.0 and sites[0].position == Vector3(1.0, 2.0, 3.0), "an edited point carries team, weight, position")
	_check(sites[0].tags == PackedStringArray(["roof"]) and is_equal_approx(sites[0].yaw, 1.5), "tags and facing are set")
	_check(sites[2].id == &"n1" and sites[2].source == &"authored" and not sites[2].enabled and sites[2].team == &"blue", "an added point is authored with its properties")

	var tmp := ProjectSettings.globalize_path("user://spawn_override_test_%d" % Time.get_ticks_usec())
	var set := GSSpawnOverrides.make_set("selftest", PackedStringArray([tmp]))
	var rt := GSProfileRuntime.new()
	rt.save_root = tmp
	rt.permit = func(_a: Variant, _f: String) -> bool: return true
	rt.add_set(set)
	var added := rt.handle_request("admin", GSProfileRuntime.make_request("add", "spawn", "mapx"))
	_check(added.ok, "a spawn profile for a map id is created")
	var entry := {"pos": [7.0, 0.0, 9.0], "yaw": 0.5, "team": "", "enabled": true, "weight": 2.0, "tags": ["mid"]}
	var setr := rt.handle_request("admin", GSProfileRuntime.make_request("set", "spawn", "mapx", "points.new_1", entry))
	var saved := rt.handle_request("admin", GSProfileRuntime.make_request("save", "spawn", "mapx"))
	_check(setr.ok and saved.ok, "an authored point is set and saved to the server layer")

	var fresh := GSSpawnOverrides.make_set("selftest", PackedStringArray([tmp]))
	var d := _director(GSSpawnRules.deathmatch())
	d.add_site(GSSpawnSite.point(&"base", Vector3.ZERO))
	var loaded := d.load_overrides(fresh, "mapx")
	_check(loaded.ok and int(loaded.value) == 1 and d.sites().size() == 2, "a fresh process loads the saved point onto the map's sites")
	var got := d.sites()[1]
	_check(got.id == &"new_1" and got.position == Vector3(7.0, 0.0, 9.0) and got.weight == 2.0 and got.tags == PackedStringArray(["mid"]), "the loaded point keeps its position, weight and tags")
	_check(d.load_overrides(fresh, "no_such_map").ok and d.sites().size() == 2, "a map with no overrides changes nothing")
	DirAccess.remove_absolute(tmp)


## The same request picks the same place, with the same report, from the script and from GameSpice Sim. Without the library both sides are the script.
func _test_scatter_native() -> void:
	var was := GSSpawnScoring.native
	var same := 0
	const ROUNDS := 200

	for round_no in ROUNDS:
		var found: Array = []

		for on: bool in [false, true]:
			GSSpawnScoring.native = on
			found.append(_scatter_once(round_no))

		same += 1 if found[0] == found[1] else 0

	GSSpawnScoring.native = was
	_check(same == ROUNDS and (ClassDB.class_exists(&"GSSimSpawnPick") or OS.has_environment("CI")), "GameSpice Sim's scatter pick is the script's (%d of %d)" % [same, ROUNDS])


## One pick over a seeded field: [site index, scatter_info, the generator's state after it, each site's nearest enemy].
func _scatter_once(round_no: int) -> Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = 9000 + round_no
	var rules := GSSpawnRules.new()
	rules.scatter_min_gap = [0.0, 2.0, 60.0][round_no % 3]
	var pool: Array[GSSpawnSite] = []
	var recent: Array[Vector3] = []
	var enemies: Array[Vector3] = []

	for i in 24:
		var site := GSSpawnSite.new()
		site.id = StringName("s%d" % i)
		site.position = Vector3(rng.randf_range(-40.0, 40.0), rng.randf_range(0.0, 6.0), rng.randf_range(-40.0, 40.0))
		site.weight = rng.randf_range(-0.2, 2.0)
		site.last_used_tick = rng.randi_range(0, 1200)
		pool.append(site)

	for i in 6:
		recent.append(pool[rng.randi_range(0, 23)].position)
		enemies.append(Vector3(rng.randf_range(-40.0, 40.0), 0.0, rng.randf_range(-40.0, 40.0)))

	var friends: Array[Vector3] = []

	# None, a few standing on sites, then one on every site.
	for i in [0, 9, 24][round_no / 3 % 3]:
		friends.append(pool[i].position + Vector3(rng.randf_range(-1.5, 1.5), 0.0, 0.0))

	var context := {
		"friends": friends, "enemies": enemies, "tick": 1200, "tick_rate": 64,
		"can_see": func(from: Vector3, to: Vector3) -> bool: return from.distance_to(to) < 30.0,
	}
	var picked := GSSpawnScoring.pick_scatter(rules, recent, pool, context, rng)
	return [pool.find(picked), context["scatter_info"], rng.state, GSSpawnScoring.nearest_distances(pool, PackedVector3Array(enemies))]
