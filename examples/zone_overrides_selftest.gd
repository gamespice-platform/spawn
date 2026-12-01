extends Node

## Exercises [GSZoneOverrides]: the volumes a map's map_zone profile yields.
##
## [codeblock]
## godot --headless --path . res://examples/zone_overrides_selftest.tscn
## [/codeblock]

const CHECKS := 6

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
		"b": GSZoneOverrides.entry(Vector3(1, 2, 3), "END", Vector3(8, 4, 8), 2.0, 1),
		"a": GSZoneOverrides.entry(Vector3(4, 0, 0), "START"),
		"gone": {"removed": true},
		"off": {"pos": [0, 0, 0], "zone": "STOP", "enabled": false},
		"bare": {"pos": [0, 0, 0]},
		"bad": {"pos": [1, 2], "zone": "STOP"},
	}
	var live := GSZoneOverrides.zones_of(pts)
	_check(live.size() == 2, "removed, disabled, unnamed and malformed entries are left out")
	_check(live[0]["id"] == "a" and live[1]["id"] == "b", "zones come ordered by id")
	_check(live[1]["position"] == Vector3(1, 2, 3) and live[1]["size"] == Vector3(8, 4, 8), "an entry keeps its centre and extent")
	_check(live[1]["zone"] == "END" and int(live[1]["track"]) == 1 and is_equal_approx(float(live[1]["number"]), 2.0), "an entry keeps its zone, track and number")
	_check(live[0]["size"] == GSZoneOverrides.DEFAULT_SIZE, "a new entry has the default size")
	var set := GSZoneOverrides.make_set("mygame")
	_check(set.rel_path == GSZoneOverrides.KIND and GSZoneOverrides.load_zones(set, "arena").is_empty() and GSZoneOverrides.load_zones(null, "x").is_empty(), "no profile or set gives none")
	print("zone overrides: %d passed, %d failed" % [_passed, _failed])
	if _passed + _failed != CHECKS:
		printerr("ERROR: %d checks ran, expected %d" % [_passed + _failed, CHECKS])
		_failed += 1
	get_tree().quit(1 if _failed > 0 else 0)
