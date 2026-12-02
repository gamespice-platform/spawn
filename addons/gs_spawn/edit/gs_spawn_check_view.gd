class_name GSSpawnCheckView
extends Node3D

## Draws a [GSSpawnWorldDoc] and a [GSSpawnWorldCheck] result as lines: each spawn a post with a facing
## tick (green good, red flagged, team-tinted base), each control point a ring of its radius, each
## volume its box, and a line between every pair of spawns that see each other. One [ImmediateMesh],
## rebuilt only by [method rebuild] (on an edit or a new check), never per frame.

const OK_COLOR := Color(0.25, 0.9, 0.35)
const BAD_COLOR := Color(1.0, 0.2, 0.15)
const RED_TEAM := Color(0.95, 0.35, 0.3)
const BLUE_TEAM := Color(0.3, 0.55, 1.0)
const ANY_TEAM := Color(0.85, 0.85, 0.85)
const POINT_COLOR := Color(1.0, 0.8, 0.2)
const VOLUME_COLOR := Color(0.3, 0.9, 0.95)
const SELECT_COLOR := Color(1.0, 1.0, 1.0)

## Marker height and facing tick length, metres.
@export var post_height := 1.8
@export var tick_length := 0.8
## Segments of a control point ring.
@export var ring_segments := 32

## The key drawn in [constant SELECT_COLOR].
var selected := ""

var _mesh := ImmediateMesh.new()
var _instance := MeshInstance3D.new()


func _ready() -> void:
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.vertex_color_use_as_albedo = true
	mat.no_depth_test = true
	mat.render_priority = 10
	_instance.mesh = _mesh
	_instance.material_override = mat
	_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_instance)


## Redraws everything from [param doc] and [param check] (a [method GSSpawnWorldCheck.run] result, or empty).
func rebuild(doc: GSSpawnWorldDoc, check: Dictionary = {}) -> void:
	_mesh.clear_surfaces()
	if doc == null:
		return
	var bad := check.get("bad", {}) as Dictionary
	_mesh.surface_begin(Mesh.PRIMITIVE_LINES)
	var any := false
	for key in doc.keys("spawns"):
		var it := doc.item("spawns", key)
		var p := GSSpawnWorldDoc.position_of("spawns", it)
		var c := SELECT_COLOR if key == selected else (BAD_COLOR if bad.has(key) else OK_COLOR)
		var team := GSSpawnWorldDoc.team_of(it)
		var base := RED_TEAM if team == "red" else (BLUE_TEAM if team == "blue" else ANY_TEAM)
		if bool(it.get("disabled", false)):
			c = c.darkened(0.6)
		_line(p, p + Vector3.UP * post_height, c)
		_cross(p, 0.35, base)
		var r := deg_to_rad(float(it.get("yaw", 0.0)))
		var top := p + Vector3.UP * post_height * 0.85
		_line(top, top + Vector3(-sin(r), 0.0, -cos(r)) * tick_length, c)
		any = true
	for key in doc.keys("control_points"):
		var it := doc.item("control_points", key)
		var p := GSSpawnWorldDoc.position_of("control_points", it)
		var c := SELECT_COLOR if key == selected else (BAD_COLOR if bad.has(key) else POINT_COLOR)
		_ring(p + Vector3.UP * 0.05, float(it.get("radius", 3.6576)), c)
		_line(p, p + Vector3.UP * post_height * 1.5, c)
		any = true
	for key in doc.keys("volumes"):
		var box := GSSpawnWorldDoc.bounds_of(doc.item("volumes", key))
		if box.size == Vector3.ZERO:
			continue
		_box(box, SELECT_COLOR if key == selected else VOLUME_COLOR)
		any = true
	for key in doc.keys("entities"):
		var p := GSSpawnWorldDoc.position_of("entities", doc.item("entities", key))
		_cross(p, 0.25, SELECT_COLOR if key == selected else ANY_TEAM)
		any = true
	for f: Variant in check.get("findings", []) as Array:
		var finding := f as Dictionary
		if str(finding.get("rule", "")) != "enemy_sight":
			continue
		var other := str(finding.get("other", ""))
		if doc.index_of("spawns", other) >= 0:
			var to := GSSpawnWorldDoc.position_of("spawns", doc.item("spawns", other))
			var up := Vector3.UP * 1.2
			_line((finding["at"] as Vector3) + up, to + up, BAD_COLOR)
			any = true
	if not any:
		_line(Vector3.ZERO, Vector3.ZERO, OK_COLOR)  # an empty surface is an engine error
	_mesh.surface_end()


func _line(a: Vector3, b: Vector3, c: Color) -> void:
	_mesh.surface_set_color(c)
	_mesh.surface_add_vertex(a)
	_mesh.surface_set_color(c)
	_mesh.surface_add_vertex(b)


func _cross(p: Vector3, s: float, c: Color) -> void:
	_line(p - Vector3(s, 0, 0), p + Vector3(s, 0, 0), c)
	_line(p - Vector3(0, 0, s), p + Vector3(0, 0, s), c)


func _ring(p: Vector3, radius: float, c: Color) -> void:
	var n := maxi(ring_segments, 3)
	for i in n:
		var a := TAU * float(i) / float(n)
		var b := TAU * float(i + 1) / float(n)
		_line(p + Vector3(cos(a), 0, sin(a)) * radius, p + Vector3(cos(b), 0, sin(b)) * radius, c)


func _box(box: AABB, c: Color) -> void:
	for i in 12:
		var e := _edge(i)
		_line(box.get_endpoint(e.x), box.get_endpoint(e.y), c)


static func _edge(i: int) -> Vector2i:
	const EDGES: Array[Vector2i] = [Vector2i(0, 1), Vector2i(1, 3), Vector2i(3, 2), Vector2i(2, 0),
		Vector2i(4, 5), Vector2i(5, 7), Vector2i(7, 6), Vector2i(6, 4),
		Vector2i(0, 4), Vector2i(1, 5), Vector2i(2, 6), Vector2i(3, 7)]
	return EDGES[i]
