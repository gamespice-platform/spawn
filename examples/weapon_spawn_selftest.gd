extends Node

## Exercises [GSWeaponSpawnOverrides]: the points a map's weapon_spawn profile yields.
##
## [codeblock]
## godot --headless --path . res://examples/weapon_spawn_selftest.tscn
## [/codeblock]

const CHECKS := 8
const BASE := "user://weapon_spawn_selftest"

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
	var pts := {
		"b": GSWeaponSpawnOverrides.entry(Vector3(1, 2, 3), 0.5, "rifle", 30.0),
		"a": GSWeaponSpawnOverrides.entry(Vector3(4, 0, 0), 0.0, "pistol"),
		"gone": {"removed": true},
		"off": {"pos": [0, 0, 0], "weapon": "smg", "enabled": false},
		"bare": {"pos": [0, 0, 0]},
		"bad": {"pos": [1, 2], "weapon": "smg"},
	}
	var live := GSWeaponSpawnOverrides.points_of(pts)
	_check(live.size() == 2, "removed, disabled, weaponless and malformed entries are left out")
	_check(live[0]["id"] == "a" and live[1]["id"] == "b", "points come ordered by id")
	_check(live[1]["position"] == Vector3(1, 2, 3) and is_equal_approx(float(live[1]["respawn_sec"]), 30.0), "an entry keeps its place and respawn time")
	_check(is_equal_approx(float(live[0]["respawn_sec"]), GSWeaponSpawnOverrides.DEFAULT_RESPAWN_SEC), "a new entry refills after the default time")
	_check(GSWeaponSpawnOverrides.points_of({"x": {"pos": [0, 0, 0], "weapon": "w", "respawn_sec": -5}})[0]["respawn_sec"] == 0.0, "a negative respawn time is 0 (never)")
	var set := GSWeaponSpawnOverrides.make_set("mygame")
	set.roots = PackedStringArray([BASE])
	_check(GSWeaponSpawnOverrides.load_points(set, "arena").is_empty(), "a map with no profile has no weapon spawns")
	_check(set.rel_path == GSWeaponSpawnOverrides.KIND, "the set is the weapon_spawn kind")
	_check(GSWeaponSpawnOverrides.load_points(null, "arena").is_empty(), "no set gives none")
	print("weapon spawn: %d passed, %d failed" % [_passed, _failed])
	if _passed + _failed != CHECKS:
		printerr("ERROR: %d checks ran, expected %d" % [_passed + _failed, CHECKS])
		_failed += 1
	get_tree().quit(1 if _failed > 0 else 0)
