extends Node

## Exercises the world editor's data side without a level: [GSSpawnWorldDoc] edits and undo, [GSSpawnWorldPatch] diff/apply/round trip and
## [GSSpawnWorldCheck] rules against a fake level (floor at y 0 for |x| < 15, a wall at x 0 for |z| <= 5 up to 3 m).
## [code]godot --headless --path . res://examples/world_edit_selftest.tscn[/code]

const CHECKS := 74

var _passed := 0
var _failed := 0


func _check(ok: bool, what: String) -> void:
	if ok:
		_passed += 1
	else:
		_failed += 1
		printerr("FAIL: " + what)


func _ready() -> void:
	GSLog.set_level(GSLog.Level.ERROR)
	_model()
	_history()
	_patch()
	_props()
	_source_format()
	_checks()
	_control_points()
	_view()
	print("world edit: %d passed, %d failed" % [_passed, _failed])
	if _passed + _failed != CHECKS:
		printerr("ERROR: %d checks ran, expected %d" % [_passed + _failed, CHECKS])
		_failed += 1
	get_tree().quit(1 if _failed > 0 else 0)


static func _spawn(x: float, z: float, team: String, yaw: float) -> Dictionary:
	return GSSpawnWorldDoc.new_spawn(Vector3(x, 0, z), yaw, team)


## A fresh world each call: red spawns west of the wall, blue east, two stragglers.
static func _world() -> Dictionary:
	var spawns: Array = [
		_spawn(-10, 0, "red", 90), _spawn(-10, 3, "red", 90), _spawn(-10, -3, "red", 90), _spawn(-10, 0.5, "red", 90),
		_spawn(10, 0, "blue", -90), _spawn(10, 3, "blue", -90), _spawn(10, -3, "blue", -90), _spawn(10, 20, "blue", -90),
		_spawn(-0.3, -3, "red", -90), _spawn(20, 0, "blue", -90),
	]
	var locker := GSSpawnWorldDoc.new_locker(Vector3(-12, 1, 0), Vector3(2, 2, 2), "red")
	locker["entity"] = 85
	var target := GSSpawnWorldDoc.new_entity("info_target", Vector3(0, 1, 8), {"targetname": "t1"})
	target["entity"] = 90
	return {"format": "gs-bsp-mesh", "version": 2, "spawns": spawns, "volumes": [locker], "entities": [target],
		"control_points": [
			{"id": 1, "index": 1, "name": "A", "order": 0, "owner": "red", "position": [-8, 0, 0], "origin": [-8, 0, 0], "radius": 3.6576},
			{"id": 2, "index": 2, "name": "B", "order": 1, "owner": "", "position": [0, 0, 10], "origin": [0, 0, 10], "radius": 3.6576},
			{"id": 3, "index": 3, "name": "C", "order": 2, "owner": "red", "position": [8, 0, 0], "origin": [8, 0, 0], "radius": 3.6576},
			{"id": 3, "index": 4, "name": "D", "order": 3, "owner": "", "position": [0, 0, -10], "origin": [0, 0, -10], "radius": 0.1},
		]}


func _model() -> void:
	var doc := GSSpawnWorldDoc.new()
	doc.open(_world(), "test")
	_check(doc.errors.is_empty() and doc.count("spawns") == 10 and doc.keys("volumes").size() == 1, "a world opens with every list keyed")
	_check(doc.edit("spawns", "spawns#1", {"team": "blue", "yaw": null}) and doc.item("spawns", "spawns#1")["team"] == "blue"
		and not doc.item("spawns", "spawns#1").has("yaw"), "edit sets a field and a null erases one")
	_check(not doc.edit("spawns", "spawns#99", {"team": "red"}), "editing a missing key fails")
	var box := GSSpawnWorldDoc.bounds_of(doc.item("volumes", "volumes#0"))
	_check(box.get_center().is_equal_approx(Vector3(-12, 1, 0)) and box.size.is_equal_approx(Vector3(2, 2, 2)), "a locker's box comes from its planes")
	doc.edit("volumes", "volumes#0", GSSpawnWorldDoc.move_fields("volumes", doc.item("volumes", "volumes#0"), Vector3(-11, 2, 1)))
	box = GSSpawnWorldDoc.bounds_of(doc.item("volumes", "volumes#0"))
	_check(box.get_center().is_equal_approx(Vector3(-11, 2, 1)) and box.size.is_equal_approx(Vector3(2, 2, 2)), "moving a volume shifts every plane")
	_check(GSSpawnWorldDoc.team_of(doc.item("volumes", "volumes#0")) == "red", "a volume's numeric team reads as red")
	var cp := doc.new_control_point(Vector3(1, 0, 1))
	_check(int(cp["id"]) == 4 and int(cp["order"]) == 4 and GSSpawnWorldDoc.position_of("control_points", cp) == Vector3(1, 0, 1), "a new point follows the highest id and order")
	var tagged := GSSpawnWorldDoc.new_spawn(Vector3.ZERO, 0, "any", PackedStringArray(["cp"]))
	_check(GSSpawnWorldDoc.in_mode(tagged, "cp") and not GSSpawnWorldDoc.in_mode(tagged, "ffa") and GSSpawnWorldDoc.in_mode(tagged, ""), "a mode tag limits a spawn to that mode")
	tagged["disabled"] = true
	_check(not GSSpawnWorldDoc.in_mode(tagged, "cp"), "a disabled spawn is in no mode")


func _history() -> void:
	var doc := GSSpawnWorldDoc.new()
	doc.open(_world(), "test")
	var before := doc.world.duplicate(true)
	var emitted: Array[String] = []
	doc.changed.connect(func(_list: String, key: String) -> void: emitted.append(key))
	doc.edit("spawns", "spawns#0", {"team": "blue"})
	doc.remove("spawns", "spawns#2")
	var added := doc.add("control_points", doc.new_control_point(Vector3(2, 0, 2)))
	var after := doc.world.duplicate(true)
	_check(emitted.size() == 3 and doc.history.undo_count() == 3, "each change is one step and one signal")
	_check(doc.count("spawns") == 9 and doc.index_of("control_points", added) == 4, "remove and add change the lists")
	doc.undo()
	doc.undo()
	_check(doc.index_of("spawns", "spawns#2") == 2 and doc.count("spawns") == 10, "undoing a removal puts the item back in its place")
	doc.undo()
	_check(GSSpawnWorldPatch.same(doc.world, before) and not doc.undo(), "undoing every step restores the loaded world")
	doc.redo()
	doc.redo()
	doc.redo()
	_check(GSSpawnWorldPatch.same(doc.world, after) and not doc.redo(), "redoing every step restores the edits")
	doc.undo()
	doc.edit("spawns", "spawns#5", {"yaw": 0})
	_check(not doc.history.can_redo(), "a new change clears the redo side")
	var h := GSSpawnEditHistory.new()
	h.limit = 2
	for i in 5:
		h.record("spawns", "k%d" % i, i, null, {})
	_check(h.undo_count() == 2 and str(h.undo()["key"]) == "k4", "a limit keeps the newest steps")


func _edited() -> GSSpawnWorldDoc:
	var doc := GSSpawnWorldDoc.new()
	doc.open(_world(), "test")
	doc.edit("spawns", "spawns#1", {"team": "blue", "modes": ["ffa"]})
	doc.remove("spawns", "spawns#2")
	doc.add("spawns", GSSpawnWorldDoc.new_spawn(Vector3(-5, 0, 7), 45, "red"))
	doc.edit("control_points", "control_points#0", {"radius": 5.0})
	doc.edit("volumes", "volumes#0", GSSpawnWorldDoc.move_fields("volumes", doc.item("volumes", "volumes#0"), Vector3(-11, 1, 0)))
	doc.remove("entities", "entities#0")
	doc.add("entities", GSSpawnWorldDoc.new_entity("info_target", Vector3(3, 1, 3)))
	return doc


func _patch() -> void:
	var clean := GSSpawnWorldDoc.new()
	clean.open(_world(), "test")
	_check((GSSpawnWorldPatch.diff(clean)["ops"] as Array).is_empty(), "an unedited world diffs to no ops")
	var doc := _edited()
	var patch := GSSpawnWorldPatch.diff(doc)
	var ops := patch["ops"] as Array
	var kinds := PackedStringArray()
	for op: Variant in ops:
		kinds.append("%s:%s" % [(op as Dictionary)["op"], (op as Dictionary)["list"]])
	_check(ops.size() == 7 and patch["map"] == "test" and patch["format"] == GSSpawnWorldPatch.FORMAT, "seven edits give seven ops: %s" % ",".join(kinds))
	var world := _world()
	var r := GSSpawnWorldPatch.apply(world, patch)
	_check((r["errors"] as PackedStringArray).is_empty() and int(r["applied"]) == 7, "the patch applies cleanly: %s" % str(r))
	_check(GSSpawnWorldPatch.same(world, doc.world), "the patched world is the edited world")
	r = GSSpawnWorldPatch.apply(world, patch)
	_check((r["errors"] as PackedStringArray).is_empty() and int(r["applied"]) == 0 and int(r["already"]) == 7, "applying again changes nothing: %s" % str(r))
	_check(GSSpawnWorldPatch.same(world, doc.world), "the twice-patched world is still the edited world")
	var shuffled := _world()
	(shuffled["spawns"] as Array).reverse()
	r = GSSpawnWorldPatch.apply(shuffled, patch)
	var spawns := shuffled["spawns"] as Array
	var moved := GSSpawnWorldPatch.find(spawns, {"at": [-10, 0, 3]}, -1)
	_check((r["errors"] as PackedStringArray).is_empty() and spawns.size() == 10 and moved >= 0
		and (spawns[moved] as Dictionary)["team"] == "blue" and GSSpawnWorldPatch.find(spawns, {"at": [-10, 0, -3]}, -1) < 0,
		"ops find their items after a regen reorders the list")
	var path := "user://world_edit_selftest.edits.json"
	_check(GSSpawnWorldPatch.save_file(path, patch) == OK, "the patch saves")
	var loaded := GSSpawnWorldPatch.load_file(path)
	world = _world()
	r = GSSpawnWorldPatch.apply(world, loaded)
	_check((r["errors"] as PackedStringArray).is_empty() and GSSpawnWorldPatch.same(world, doc.world), "a patch read back from JSON gives the same world")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	_check(GSSpawnWorldPatch.path_for("res://worlds/x/x.json") == "res://worlds/x/x.edits.json", "the edits file sits beside the world")
	r = GSSpawnWorldPatch.apply(_world(), {"format": "nope", "ops": []})
	_check((r["errors"] as PackedStringArray).size() == 1, "a foreign file is refused")
	r = GSSpawnWorldPatch.apply(_world(), {"format": GSSpawnWorldPatch.FORMAT, "version": 1, "ops": [
		{"op": "set", "list": "spawns", "index": 0, "match": {"at": [99, 0, 99], "classname": "x"}, "set": {"team": "red"}, "unset": []}]})
	_check((r["errors"] as PackedStringArray).size() == 1 and int(r["applied"]) == 0, "a set whose item is gone is an error, not a skip")


## A converted map's props: static, physics and explosive, through undo, the edits file and a regen.
func _props() -> void:
	var barrel := {"kind": "barrel", "mass": 0.0, "health": 40.0, "material": "metal"}
	var fresh := func() -> Dictionary:
		var w := _world()
		w["props"] = [{"model": "models/a.mdl", "at": [1, 0, 2], "yaw": 90}, {"model": "models/a.mdl", "at": [4, 0, 2], "phys": barrel.duplicate()},
			{"model": "models/b.mdl", "at": [6, 0, 2]}]
		return w
	var doc := GSSpawnWorldDoc.new()
	doc.open(fresh.call(), "test")
	_check(GSSpawnWorldPatch.diff(doc)["ops"].is_empty(), "an untouched prop list has no ops")
	_check(not doc.remove("props", "props#0") and doc.add("props", {"model": "c"}).is_empty() and doc.count("props") == 3, "a prop is neither added nor removed")
	_check(GSSpawnWorldDoc.position_of("props", doc.item("props", "props#1")) == Vector3(4, 0, 2), "a prop stands at its `at`")
	var bomb := barrel.duplicate()
	bomb["explode"] = {"damage": 150.0, "radius": 6.0, "force": 12.0}
	doc.edit("props", "props#0", GSSpawnWorldDoc.phys_fields(bomb))
	doc.edit("props", "props#1", GSSpawnWorldDoc.phys_fields(null))
	_check(doc.item("props", "props#0").has("phys") and not doc.item("props", "props#1").has("phys") and doc.item("props", "props#1")["phys_edit"] == false,
		"one prop takes physics, another gives it up")
	var path := "user://world_edit_props.edits.json"
	GSSpawnWorldPatch.save_file(path, GSSpawnWorldPatch.diff(doc))
	var patch := GSSpawnWorldPatch.load_file(path)
	_check((patch["ops"] as Array).size() == 2, "only the two edited props are written")
	# a regen that put another prop first still finds both
	var again: Dictionary = fresh.call()
	(again["props"] as Array).push_front({"model": "models/z.mdl", "at": [0, 0, 0]})
	var res := GSSpawnWorldPatch.apply(again, patch)
	var props := again["props"] as Array
	_check(int(res["applied"]) == 2 and (res["errors"] as PackedStringArray).is_empty() and GSSpawnWorldPatch.same(props[1]["phys"], bomb)
		and GSSpawnWorldPatch.same(props[1]["phys_edit"], bomb) and not props[2].has("phys") and props[2]["phys_edit"] == false, "the saved edits apply to a reordered regen")
	_check(int(GSSpawnWorldPatch.apply(again, patch)["already"]) == 2, "applying them again changes nothing")
	# the short forms: `phys` alone, and `phys` unset
	var short: Dictionary = fresh.call()
	GSSpawnWorldPatch.apply(short, {"format": "gs-world-edits", "version": 1, "ops": [
		{"op": "set", "list": "props", "index": 2, "match": {"model": "models/b.mdl"}, "set": {"phys": barrel}},
		{"op": "set", "list": "props", "index": 1, "match": {"at": [4, 0, 2]}, "unset": ["phys"]}]})
	_check(GSSpawnWorldPatch.same(short["props"][2]["phys_edit"], barrel) and short["props"][1]["phys_edit"] == false and not short["props"][1].has("phys"),
		"an op with only `phys` also writes `phys_edit`")
	res = GSSpawnWorldPatch.apply(short, {"format": "gs-world-edits", "version": 1, "ops": [{"op": "remove", "list": "props", "index": 0, "match": {"model": "models/a.mdl"}}]})
	_check((res["errors"] as PackedStringArray).size() == 1 and (short["props"] as Array).size() == 3, "removing a prop is a loud error")
	doc.undo()
	doc.undo()
	_check(GSSpawnWorldPatch.diff(doc)["ops"].is_empty(), "undo puts the props back as they were converted")


func _source_format() -> void:
	var src := {"format": "dot-bsp-source", "version": 1}
	_check(GSSpawnWorldDoc.source_doc_error(src).begins_with("stale"), "the stale source key is named")
	_check(GSSpawnWorldDoc.normalise_source_doc(src) and src["format"] == "gs-bsp-source" and GSSpawnWorldDoc.source_doc_error(src) == "", "the stale source key is rewritten")
	_check(not GSSpawnWorldDoc.normalise_source_doc(src), "a current source document is left alone")
	var bad := GSSpawnWorldDoc.new()
	bad.open({"format": "x"}, "x")
	_check(bad.errors.size() == 1 and bad.count("spawns") == 0, "a foreign world opens empty with an error")


## Solid between [param a] and [param b]: the floor (y 0, |x| < 15) or the wall (x 0, |z| <= 5, y < 3).
static func _ray(a: Vector3, b: Vector3) -> bool:
	if (a.y > 0.0) != (b.y > 0.0):
		var t := a.y / (a.y - b.y)
		if absf(lerpf(a.x, b.x, t)) < 15.0:
			return true
	if (a.x > 0.0) != (b.x > 0.0):
		var t := a.x / (a.x - b.x)
		if absf(lerpf(a.z, b.z, t)) <= 5.0 and lerpf(a.y, b.y, t) < 3.0:
			return true
	return false


static func _nav(p: Vector3) -> Vector3:
	return Vector3(clampf(p.x, -15.0, 15.0), 0.0, p.z)


func _rules(r: Dictionary, key: String) -> PackedStringArray:
	return (r["bad"] as Dictionary).get(key, PackedStringArray()) as PackedStringArray


func _checks() -> void:
	var doc := GSSpawnWorldDoc.new()
	doc.open(_world(), "test")
	var check := GSSpawnWorldCheck.new()
	var bare := check.run(doc)
	_check((bare["skipped"] as PackedStringArray).has("enemy_sight") and (bare["skipped"] as PackedStringArray).has("off_nav"), "without a level the geometry rules are skipped")
	check.ray_fn = _ray
	check.nav_fn = _nav
	var r := check.run(doc, "", PackedStringArray(["ffa", "tdm"]))
	_check(_rules(r, "spawns#3").has("clustered") and _rules(r, "spawns#0").has("clustered"), "two spawns half a metre apart are clustered")
	_check(_rules(r, "spawns#7").has("enemy_sight") and _rules(r, "spawns#1").has("enemy_sight"), "a spawn round the wall's end sees the enemy")
	_check(not _rules(r, "spawns#4").has("enemy_sight"), "spawns behind the wall do not")
	_check(_rules(r, "spawns#8").has("facing_wall") and not _rules(r, "spawns#0").has("facing_wall"), "a spawn facing the wall close up is flagged")
	_check(_rules(r, "spawns#9").has("high") and _rules(r, "spawns#9").has("off_nav") and not _rules(r, "spawns#4").has("off_nav"), "a spawn past the floor is high and off the nav mesh")
	var rules := PackedStringArray()
	for f: Variant in r["findings"] as Array:
		rules.append(str((f as Dictionary)["rule"]))
	_check(rules.has("few") and not rules.has("team_short") and not rules.has("side_short"), "ten spawns are few, five a side is enough")
	_check(rules.has("modes_missing"), "a zone without gungame lacks a required mode")
	var sight := 0
	for f: Variant in r["findings"] as Array:
		if str((f as Dictionary)["rule"]) == "enemy_sight" and str((f as Dictionary)["other"]) != "":
			sight += 1
	_check(sight > 0 and sight % 2 == 0, "each seeing pair is reported from both ends with the other key")
	check.cluster_distance = 0.0
	check.min_spawns = 0
	check.max_sight_pairs = 1
	r = check.run(doc)
	rules.clear()
	for f: Variant in r["findings"] as Array:
		rules.append(str((f as Dictionary)["rule"]))
	_check(not rules.has("clustered") and not rules.has("few"), "a 0 threshold turns its rule off")
	_check(not (r["skipped"] as PackedStringArray).is_empty() and rules.count("enemy_sight") <= 2, "the sight pair budget stops the casts and says so")
	var line := PackedVector3Array([Vector3(-9, 0, 0), Vector3(-8, 0, 0), Vector3(-7, 0, 0), Vector3(7, 0, 0), Vector3(8, 0, 0), Vector3(9, 0, 0), Vector3(0, 0, 0)])
	var sides := GSSpawnWorldCheck.split_sides(line)
	_check(sides[0] == sides[1] and sides[1] == sides[2] and sides[3] == sides[4] and sides[4] == sides[5] and sides[0] != sides[5]
		and sides[0] != 0 and sides[6] == 0, "untagged spawns split by position, an odd middle one shared")
	var untagged := _world()
	for s: Variant in untagged["spawns"] as Array:
		(s as Dictionary)["team"] = "any"
	doc.open(untagged, "test")
	var s2 := GSSpawnWorldCheck.sides_of(doc, doc.keys("spawns").slice(0, 2), PackedVector3Array([Vector3(-10, 0, 0), Vector3(10, 0, 0)]))
	_check(s2[0] != s2[1] and s2[0] != 0, "a map with no team tags takes the position split")
	var modes := GSSpawnWorldDoc.new()
	var w := _world()
	((w["spawns"] as Array)[7] as Dictionary)["modes"] = ["ffa"]
	modes.open(w, "test")
	check.max_sight_pairs = 0
	r = check.run(modes, "tdm")
	_check(not (r["bad"] as Dictionary).has("spawns#7") and not (r["sides"] as Dictionary).has("spawns#7"), "a spawn tagged for another mode is left out")


func _control_points() -> void:
	var doc := GSSpawnWorldDoc.new()
	doc.open(_world(), "test")
	var check := GSSpawnWorldCheck.new()
	check.ray_fn = _ray
	check.nav_fn = _nav
	var r := check.run(doc, "", PackedStringArray(["cp"]))
	_check(_rules(r, "control_points#3").has("cp_schema") and _rules(r, "control_points#3").has("cp_radius"), "a duplicate id and a tiny radius are flagged")
	_check(_rules(r, "control_points#2").has("cp_wrong_side") and not _rules(r, "control_points#0").has("cp_wrong_side"), "a red point by the blue spawns is on the wrong side")
	_check(not _rules(r, "control_points#0").has("cp_ends") and not _rules(r, "control_points#0").has("cp_no_floor"), "a well placed first point passes")
	doc.edit("control_points", "control_points#0", {"order": 9})
	r = check.run(doc, "", PackedStringArray(["cp"]))
	_check(_rules(r, "control_points#0").has("cp_ends"), "an order running from blue to red is flagged")
	doc.edit("control_points", "control_points#1", {"position": [40, 0, 0], "owner": "green"})
	r = check.run(doc, "", PackedStringArray(["cp"]))
	_check(_rules(r, "control_points#1").has("cp_no_floor") and _rules(r, "control_points#1").has("cp_off_nav") and _rules(r, "control_points#1").has("cp_schema"),
		"a point off the floor with an unknown owner is flagged")
	var few := GSSpawnWorldDoc.new()
	var w := _world()
	w["control_points"] = [(w["control_points"] as Array)[0]]
	few.open(w, "test")
	var rules := PackedStringArray()
	for f: Variant in check.run(few, "", PackedStringArray(["cp"]))["findings"] as Array:
		rules.append(str((f as Dictionary)["rule"]))
	_check(rules.has("cp_few_points"), "a cp map with one point has too few")


func _view() -> void:
	var doc := GSSpawnWorldDoc.new()
	doc.open(_world(), "test")
	var key := doc.add("spawns", GSSpawnWorldDoc.new_spawn(Vector3(1, 0, 1), 0.0, "any"))
	_check(GSSpawnCheckView.label_of("spawns", "spawns#2", doc.item("spawns", "spawns#2")) == "spawn 3 (red)", "a loaded spawn is labelled by its 1-based number and team")
	var numbered := GSSpawnCheckView.label_of("spawns", key, doc.item("spawns", key), doc)
	_check(numbered == "spawn %d (any team, new)" % (doc.base_keys("spawns").size() + 1)
		and GSSpawnCheckView.label_of("spawns", key, doc.item("spawns", key)) == "spawn 1 (any team, new)", "an added spawn is numbered after the loaded ones and marked new (%s)" % numbered)
	_check(GSSpawnCheckView.rule_name("enemy_sight") == "enemy in sight" and GSSpawnCheckView.rule_name("some_rule") == "some rule", "rule ids read as words")
	_check(GSSpawnCheckView.label_of("control_points", "control_points#0", doc.item("control_points", "control_points#0")) == "point A"
		and GSSpawnCheckView.label_of("volumes", "volumes#0", doc.item("volumes", "volumes#0")) == "regen 1", "points use their name, lockers read regen")
	var view := GSSpawnCheckView.new()
	add_child(view)
	var check := GSSpawnWorldCheck.new()
	check.ray_fn = _ray
	check.nav_fn = _nav
	view.rebuild(doc, check.run(doc))
	var mesh := (view.get_child(0) as MeshInstance3D).mesh as ArrayMesh
	_check(mesh.get_surface_count() == 3, "fills, solids and lines are three surfaces, got %d" % mesh.get_surface_count())
	var labels := view.get_child(1).get_child_count()
	view.rebuild(GSSpawnWorldDoc.new())
	_check(labels == doc.count("spawns") + doc.count("control_points") + doc.count("volumes") + doc.count("entities")
		and mesh.get_surface_count() == 0, "one label per item, and an empty doc draws no surface (%d labels)" % labels)
	var crowd := GSSpawnWorldDoc.new()
	crowd.open({"format": GSSpawnWorldDoc.WORLD_FORMAT, "map": "crowd", "spawns": [
		{"at": [0.0, 0.0, 0.0], "team": "red", "yaw": 0.0}, {"at": [0.3, 0.0, 0.0], "team": "red", "yaw": 0.0},
		{"at": [12.0, 0.0, 0.0], "team": "blue", "yaw": 0.0}], "control_points": [], "volumes": [], "entities": []}, "crowd")
	view.rebuild(crowd)
	var cam := Camera3D.new()
	add_child(cam)
	cam.look_at_from_position(Vector3(0, 2, 10), Vector3(0, 2, 0))
	var moved := view.spread_labels(cam)
	var offs := PackedFloat32Array()
	for l in view.get_child(1).get_children():
		if not l.is_queued_for_deletion():
			offs.append((l as Label3D).offset.y)
	_check(moved == 1 and offs.size() == 3 and offs[0] != offs[1] and offs[2] == view.label_lift_px, "two spawns side by side get stacked labels, a far one keeps its place (%s)" % str(offs))
	_view_panels(view, cam)
	_view_gizmo_cross(view, cam)
	cam.queue_free()
	view.queue_free()


func _view_panels(view: GSSpawnCheckView, cam: Camera3D) -> void:
	view.set_screen_exclude([Rect2(-1e5, -1e5, 2e5, 2e5)])
	view.spread_labels(cam)
	var shown := 0
	for l in view.get_child(1).get_children():
		if not l.is_queued_for_deletion() and (l as Label3D).visible:
			shown += 1
	view.set_screen_exclude([])
	view.spread_labels(cam)
	var back := 0
	for l in view.get_child(1).get_children():
		if not l.is_queued_for_deletion() and (l as Label3D).visible:
			back += 1
	_check(shown == 0 and back == 3, "a label under a panel's screen rect is hidden, and shows again when the rect is cleared (%d, %d)" % [shown, back])
	# a panel starting just right of a label's anchor: the label slides left and stays shown
	var far: Label3D = null
	for l in view.get_child(1).get_children():
		if not l.is_queued_for_deletion() and (far == null or cam.global_position.distance_to(l.global_position) > cam.global_position.distance_to(far.global_position)):
			far = l as Label3D
	var anchor := cam.unproject_position(far.global_position)
	view.set_screen_exclude([Rect2(anchor.x + 2.0, -1e5, 1e5, 2e5)])
	view.spread_labels(cam)
	_check(far.visible and far.offset.x < 0.0, "a label running into a panel slides left of it instead of hiding (offset %s)" % str(far.offset))
	# a panel covering the anchor itself (the gizmo is behind it): the label is pinned left of it, pointing right
	var base := far.text
	view.set_screen_exclude([Rect2(anchor.x - 4.0, -1e5, 1e5, 2e5)])
	view.spread_labels(cam)
	var pinned := far.visible and far.offset.x < 0.0 and far.text == base + view.PIN_MARK
	view.set_screen_exclude([])
	view.spread_labels(cam)
	_check(pinned and far.text == base, "a label whose item is behind a panel is pinned beside it with an arrow, and loses the arrow when clear (%s)" % far.text)
	# a panel over the post top but not the foot (the item shows below it): the label goes under the gizmo, no arrow
	var foot_w: Vector3 = far.get_meta(&"gs_foot")
	var foot := cam.unproject_position(foot_w)
	view.set_screen_exclude([Rect2(anchor.x - 4.0, -1e5, 1e5, 1e5 + (anchor.y + foot.y) * 0.5)])
	view.spread_labels(cam)
	_check(far.visible and far.text == base and far.offset.y < 0.0, "a label whose post top is behind a panel but whose foot shows goes under its gizmo (%s, %s)" % [far.text, str(far.offset)])
	view.set_screen_exclude([])


func _view_gizmo_cross(view: GSSpawnCheckView, cam: Camera3D) -> void:
	# a label crossing another item's gizmo moves off it
	var near := GSSpawnWorldDoc.new()
	near.open({"format": GSSpawnWorldDoc.WORLD_FORMAT, "map": "near", "spawns": [{"at": [-1.5, 0.0, 4.0], "team": "red", "yaw": 0.0}],
		"control_points": [{"id": 1, "index": 1, "name": "A", "position": [0.0, 0.0, 0.0], "radius": 3.6576}], "volumes": [], "entities": []}, "near")
	view.rebuild(near)
	view.spread_labels(cam)
	var spawn_label: Label3D = null
	for l in view.get_child(1).get_children():
		if not l.is_queued_for_deletion() and (l as Label3D).text.begins_with("spawn"):
			spawn_label = l as Label3D
	_check(spawn_label != null and spawn_label.visible and spawn_label.offset != Vector2(0.0, view.label_lift_px),
		"a label crossing another item's gizmo moves off it (%s)" % (str(spawn_label.offset) if spawn_label else "no label"))
