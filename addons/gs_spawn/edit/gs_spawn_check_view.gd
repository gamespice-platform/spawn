class_name GSSpawnCheckView
extends GSSimSpawnCheckViewNode

## Draws a [GSSpawnWorldDoc] and its [GSSpawnWorldCheck] result as bold labelled gizmos readable at 1080p: spawns a team-tinted disc and post (green good, magenta flagged) with an orange facing arrow, control points a filled radius ring and post, volumes tinted boxes, entities diamonds, a line between spawns that see each other.
## Each has a one-line billboard label ([method label_of]) just above its marker; the selected one is larger, keeps its colour, lists failed rules and wears a white ring. One [ArrayMesh] (fills, solids, lines) and a [Label3D] pool, rebuilt only by [method rebuild].
## [method spread_labels] stacks overlapping labels, at most [member spread_hz] times a second and only after the camera moves.

const OK_COLOR := Color(0.25, 0.9, 0.35)
## Magenta, so a flagged red-team spawn is never mistaken for its team colour.
const BAD_COLOR := Color(1.0, 0.2, 0.85)
const RED_TEAM := Color(0.95, 0.3, 0.25)
const BLUE_TEAM := Color(0.3, 0.55, 1.0)
const ANY_TEAM := Color(0.85, 0.85, 0.85)
const POINT_COLOR := Color(1.0, 0.8, 0.2)
const VOLUME_COLOR := Color(0.3, 0.9, 0.95)
const ENTITY_COLOR := Color(0.75, 0.6, 1.0)
const SELECT_COLOR := Color(1.0, 1.0, 1.0)
## A spawn's facing arrow: orange, apart from every team, state and point colour.
const ARROW_COLOR := Color(1.0, 0.55, 0.1)
## Added to a label pinned beside an exclude rect: its item is behind the rect, to the right.
const PIN_MARK := " \u2192"
## Readable names of [GSSpawnWorldCheck]'s rule ids, for [method rule_name].
const RULE_NAMES := {
	"few": "too few spawns", "team_short": "team short of spawns", "clustered": "spawns too close",
	"facing_wall": "faces a wall", "high": "no floor below", "enemy_sight": "enemy in sight",
	"off_nav": "not on the navmesh", "modes_missing": "mode without spawns", "side_short": "side short of spawns",
	"cp_few_points": "too few control points", "cp_schema": "point data incomplete", "cp_radius": "point radius",
	"cp_no_floor": "point without floor", "cp_off_nav": "point not on the navmesh",
	"cp_wrong_side": "point on the wrong side", "cp_ends": "point order",
}

## Marker height and facing arrow length, metres.
@export var post_height := 1.8
@export var tick_length := 1.2
## Segments of a control point ring and a spawn disc.
@export var ring_segments := 32
## Width of the thick strokes (posts, rings, box edges), metres.
@export var line_width := 0.09
## Radius of a spawn's footprint disc, metres: larger than a player so it reads at mid distance.
@export var spawn_radius := 0.9
## Half-size of an entity's diamond, metres.
@export var entity_size := 0.8
## Alpha of the translucent fills (discs, volume faces).
@export var fill_alpha := 0.22
## Draw a label over every item.
@export var labels := true
## Label pixel size at [member Label3D.fixed_size] (screen pixels, any distance).
@export var label_font_size := 22
## Labels farther than this from the camera are hidden, metres; 0 = always shown.
@export var label_range := 0.0
## Gap between a label's bottom edge and its anchor, label pixels.
@export var label_lift_px := 10.0
## Label outline width, label pixels.
@export var label_outline := 12
## Smallest gap between two stacked labels, screen pixels.
@export var label_gap_px := 8.0
## How often overlapping labels are stacked apart while the camera moves; 0 = never.
@export var spread_hz := 10.0

## The key drawn in [constant SELECT_COLOR].
var selected := ""

var _mesh := ArrayMesh.new()
var _instance := MeshInstance3D.new()
var _labels_root := Node3D.new()
var _fill_mat := StandardMaterial3D.new()
var _solid_mat := StandardMaterial3D.new()
var _line_mat := StandardMaterial3D.new()

var _fill_v := PackedVector3Array()
var _fill_c := PackedColorArray()
var _solid_v := PackedVector3Array()
var _solid_c := PackedColorArray()
var _line_v := PackedVector3Array()
var _line_c := PackedColorArray()
var _spread_wait := 0.0
var _spread_cam := Transform3D()
var _spread_dirty := true
var _exclude: Array[Rect2] = []

func _ready() -> void:
	for mat: StandardMaterial3D in [_fill_mat, _solid_mat, _line_mat]:
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.vertex_color_use_as_albedo = true
		mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_fill_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_fill_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	_fill_mat.render_priority = 9
	_solid_mat.no_depth_test = true
	_solid_mat.render_priority = 10
	_line_mat.no_depth_test = true
	_line_mat.render_priority = 11
	_instance.mesh = _mesh
	_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_instance)
	add_child(_labels_root)


## Screen rects (viewport pixels) a UI panel covers: a label that would overlap one is hidden rather
## than drawn cut under the panel. Empty = none. Re-stacks the labels on the next frame.
func set_screen_exclude(rects: Array) -> void:
	_exclude.clear()
	for r: Variant in rects:
		if r is Rect2:
			_exclude.append(r)
	_spread_dirty = true
	_spread_wait = 0.0


## A readable name for one item, as the panel and the labels show it: "spawn 3 (red)",
## "spawn 4 (any team, new)", "point A", "regen 2", or an entity's classname. An added item is
## numbered after the loaded ones of its list when [param doc] is given (else by its add order).
static func label_of(list: String, key: String, it: Dictionary, doc: GSSpawnWorldDoc = null) -> String:
	var added := key.contains("+")
	var num := int(key.get_slice("+" if added else "#", 1)) + (0 if added else 1)
	if added and doc != null:
		num = doc.base_keys(list).size()
		for k in doc.keys(list):
			if k.contains("+"):
				num += 1
			if k == key:
				break
	var new_tag := ", new" if added else ""
	match list:
		"spawns":
			var team := GSSpawnWorldDoc.team_of(it)
			return "spawn %d (%s%s)" % [num, "any team" if team == "any" else team, new_tag]
		"control_points":
			var title := str(it.get("name", ""))
			return "point %s%s" % [title if title != "" else str(num), " (new)" if added else ""]
		"volumes":
			var kind := str(it.get("kind", ""))
			return "%s %d%s" % ["regen" if kind == "regenerate" or kind == "" else kind, num, " (new)" if added else ""]
		"entities":
			var cls := str(it.get("classname", ""))
			return "%s %d%s" % [cls if cls != "" else "entity", num, " (new)" if added else ""]
	return key


## Redraws everything from [param doc] and [param check] (a [method GSSpawnWorldCheck.run] result, or empty).
func rebuild(doc: GSSpawnWorldDoc, check: Dictionary = {}) -> void:
	_mesh.clear_surfaces()
	for child in _labels_root.get_children():
		child.queue_free()
	_fill_v.clear(); _fill_c.clear(); _solid_v.clear(); _solid_c.clear(); _line_v.clear(); _line_c.clear()
	if doc == null:
		return
	var bad := check.get("bad", {}) as Dictionary
	for key in doc.keys("spawns"):
		var it := doc.item("spawns", key)
		var p := GSSpawnWorldDoc.position_of("spawns", it)
		var sel := key == selected
		var c := BAD_COLOR if bad.has(key) else OK_COLOR
		var team := _team_color(GSSpawnWorldDoc.team_of(it))
		if bool(it.get("disabled", false)):
			c = c.darkened(0.6)
			team = team.darkened(0.6)
		_disc(p + Vector3.UP * 0.03, spawn_radius, team)
		_ring(p + Vector3.UP * 0.04, spawn_radius, team, line_width * 2.6)
		if sel:
			_ring(p + Vector3.UP * 0.05, spawn_radius + 0.25, SELECT_COLOR, line_width * 1.2)
		_post(p, post_height, c, line_width * 3.2)
		var r := deg_to_rad(float(it.get("yaw", 0.0)))
		_arrow(p + Vector3.UP * 0.07, Vector3(-sin(r), 0.0, -cos(r)), spawn_radius + tick_length, ARROW_COLOR.darkened(0.5) if bool(it.get("disabled", false)) else ARROW_COLOR)
		# the label wears the team colour; the post says good or flagged
		var box := AABB(p - Vector3(spawn_radius, 0.0, spawn_radius), Vector3(spawn_radius * 2.0, post_height, spawn_radius * 2.0))
		box = box.expand(p + Vector3(-sin(r), 0.0, -cos(r)) * (spawn_radius + tick_length))
		_label(p + Vector3.UP * post_height, label_of("spawns", key, it, doc), bad.get(key), team, sel, box, p)
	for key in doc.keys("control_points"):
		var it := doc.item("control_points", key)
		var p := GSSpawnWorldDoc.position_of("control_points", it)
		var sel := key == selected
		var c := BAD_COLOR if bad.has(key) else POINT_COLOR
		var radius := float(it.get("radius", 3.6576))
		_disc(p + Vector3.UP * 0.02, radius, c)
		_ring(p + Vector3.UP * 0.05, radius, c, line_width * 1.4)
		_post(p, post_height * 1.5, c, line_width * 2.0)
		if sel:
			_ring(p + Vector3.UP * 0.06, radius + 0.3, SELECT_COLOR, line_width * 1.2)
		_diamond(p + Vector3.UP * post_height * 1.5, 0.3, c)
		var top := post_height * 1.5 + 0.3
		_label(p + Vector3.UP * top, label_of("control_points", key, it, doc), bad.get(key), c, sel,
			AABB(p - Vector3(radius, 0.0, radius), Vector3(radius * 2.0, top, radius * 2.0)), p)
	for key in doc.keys("volumes"):
		var it := doc.item("volumes", key)
		var box := GSSpawnWorldDoc.bounds_of(it)
		if box.size == Vector3.ZERO:
			continue
		var sel := key == selected
		var c := BAD_COLOR if bad.has(key) else VOLUME_COLOR
		_box(box, c)
		if sel:
			_ring(Vector3(box.get_center().x, box.position.y + 0.05, box.get_center().z), box.size.length() * 0.5 + 0.3, SELECT_COLOR, line_width * 1.2)
		_label(box.get_center() + Vector3.UP * box.size.y * 0.5, label_of("volumes", key, it, doc), bad.get(key), c, sel)
	for key in doc.keys("entities"):
		var it := doc.item("entities", key)
		var p := GSSpawnWorldDoc.position_of("entities", it)
		var sel := key == selected
		var c := BAD_COLOR if bad.has(key) else ENTITY_COLOR
		_diamond(p, entity_size, c)
		if sel:
			_ring(p + Vector3.UP * 0.02, entity_size + 0.4, SELECT_COLOR, line_width * 1.2)
		_label(p + Vector3.UP * entity_size, label_of("entities", key, it, doc), bad.get(key), c, sel,
			AABB(p - Vector3.ONE * entity_size, Vector3.ONE * entity_size * 2.0), p)
	for f: Variant in check.get("findings", []) as Array:
		var finding := f as Dictionary
		if str(finding.get("rule", "")) != "enemy_sight":
			continue
		var other := str(finding.get("other", ""))
		if doc.index_of("spawns", other) >= 0:
			var to := GSSpawnWorldDoc.position_of("spawns", doc.item("spawns", other))
			# on the ground, disc to disc, so it joins the two spawns and nothing at post height
			var up := Vector3.UP * 0.08
			_stroke((finding["at"] as Vector3) + up, to + up, BAD_COLOR, line_width * 1.4)
	_commit(_fill_v, _fill_c, Mesh.PRIMITIVE_TRIANGLES, _fill_mat)
	_commit(_solid_v, _solid_c, Mesh.PRIMITIVE_TRIANGLES, _solid_mat)
	_commit(_line_v, _line_c, Mesh.PRIMITIVE_LINES, _line_mat)
	_spread_dirty = true
	_spread_wait = 0.0


## Adds one surface, only when it has vertices (an empty surface is an engine error).
func _commit(v: PackedVector3Array, c: PackedColorArray, primitive: Mesh.PrimitiveType, mat: Material) -> void:
	if v.is_empty():
		return
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = v
	arrays[Mesh.ARRAY_COLOR] = c
	_mesh.add_surface_from_arrays(primitive, arrays)
	_mesh.surface_set_material(_mesh.get_surface_count() - 1, mat)


## [param gizmo] is the item's drawn shape (other labels keep off it; empty for a see-through volume),
## [param foot] its ground point (where a label goes when the post top is behind a panel).
func _label(at: Vector3, text: String, rules: Variant, c: Color, sel: bool, gizmo := AABB(), foot := at) -> void:
	if not labels:
		return
	var l := Label3D.new()
	l.set_meta(&"gs_gizmo", gizmo)
	l.set_meta(&"gs_foot", foot)
	var bits := PackedStringArray()
	# the selected item's label lists its failed rules; the others stay one line so neighbours do not overlap
	if sel and (rules is Array or rules is PackedStringArray):
		for rule: Variant in rules:
			bits.append(rule_name(str(rule)))
	l.text = text if bits.is_empty() else "%s\n%s" % [text, ", ".join(bits)]
	l.position = at
	l.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	l.offset = Vector2(0.0, label_lift_px)
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.fixed_size = true
	l.pixel_size = 0.0012
	l.font_size = label_font_size + (4 if sel else 0)
	l.outline_size = label_outline
	l.outline_modulate = Color(0, 0, 0, 1.0)
	# the selected label keeps its team colour (the white ring marks the selection) and is larger
	l.modulate = c.lightened(0.25)
	l.no_depth_test = true
	l.render_priority = 12
	l.outline_render_priority = 11
	l.double_sided = true
	if label_range > 0.0:
		l.visibility_range_end = label_range
	_labels_root.add_child(l)


## A check rule's readable name for a panel or label ("enemy_sight" -> "enemy in sight"); an unknown id as is.
static func rule_name(rule: String) -> String:
	return str(RULE_NAMES.get(rule, rule.replace("_", " ")))


static func _team_color(team: String) -> Color:
	return RED_TEAM if team == "red" else (BLUE_TEAM if team == "blue" else ANY_TEAM)


func _line(a: Vector3, b: Vector3, c: Color) -> void:
	_line_v.append(a); _line_v.append(b)
	_line_c.append(c); _line_c.append(c)


func _tri(a: Vector3, b: Vector3, d: Vector3, c: Color, fill: bool) -> void:
	if fill:
		_fill_v.append(a); _fill_v.append(b); _fill_v.append(d)
		for _i in 3:
			_fill_c.append(c)
	else:
		_solid_v.append(a); _solid_v.append(b); _solid_v.append(d)
		for _i in 3:
			_solid_c.append(c)


func _quad(a: Vector3, b: Vector3, d: Vector3, e: Vector3, c: Color, fill: bool) -> void:
	_tri(a, b, d, c, fill)
	_tri(a, d, e, c, fill)


## A thick segment as two crossed ribbons (reads from any side), plus a thin line for range.
func _stroke(a: Vector3, b: Vector3, c: Color, width: float) -> void:
	var dir := b - a
	_line(a, b, c)
	if dir.length_squared() < 1e-8:
		return
	var n := dir.normalized()
	var s1 := n.cross(Vector3.UP if absf(n.y) < 0.95 else Vector3.RIGHT).normalized() * width * 0.5
	var s2 := n.cross(s1).normalized() * width * 0.5
	_quad(a - s1, a + s1, b + s1, b - s1, c, false)
	_quad(a - s2, a + s2, b + s2, b - s2, c, false)


func _post(p: Vector3, height: float, c: Color, width: float) -> void:
	_stroke(p, p + Vector3.UP * height, c, width)


func _disc(p: Vector3, radius: float, c: Color) -> void:
	var n := maxi(ring_segments, 3)
	var fc := Color(c, fill_alpha)
	for i in n:
		var a := TAU * float(i) / float(n)
		var b := TAU * float(i + 1) / float(n)
		_tri(p, p + Vector3(cos(a), 0, sin(a)) * radius, p + Vector3(cos(b), 0, sin(b)) * radius, fc, true)


## A flat band [param width] wide on the ground, plus the thin ring.
func _ring(p: Vector3, radius: float, c: Color, width: float) -> void:
	var n := maxi(ring_segments, 3)
	var inner := maxf(radius - width, 0.0)
	for i in n:
		var a := Vector3(cos(TAU * float(i) / float(n)), 0, sin(TAU * float(i) / float(n)))
		var b := Vector3(cos(TAU * float(i + 1) / float(n)), 0, sin(TAU * float(i + 1) / float(n)))
		_quad(p + a * inner, p + a * radius, p + b * radius, p + b * inner, c, false)
		_line(p + a * radius, p + b * radius, c)


## A flat arrow on the ground from [param p] along [param dir] (unit, horizontal).
func _arrow(p: Vector3, dir: Vector3, length: float, c: Color) -> void:
	var side := dir.cross(Vector3.UP).normalized()
	var w := line_width * 1.2
	var neck := p + dir * (length - 0.45)
	var tip := p + dir * length
	_quad(p - side * w, p + side * w, neck + side * w, neck - side * w, c, false)
	_tri(neck - side * 0.35, neck + side * 0.35, tip, c, false)
	_line(p, tip, c)


## An octahedron, the entity and point-top marker.
func _diamond(p: Vector3, s: float, c: Color) -> void:
	var top := p + Vector3.UP * s
	var bottom := p - Vector3.UP * s
	var ring: Array[Vector3] = [p + Vector3(s, 0, 0), p + Vector3(0, 0, s), p + Vector3(-s, 0, 0), p + Vector3(0, 0, -s)]
	for i in 4:
		var a := ring[i]
		var b := ring[(i + 1) % 4]
		_tri(top, a, b, c, false)
		_tri(bottom, b, a, c, false)
		_line(a, b, c)


func _box(box: AABB, c: Color) -> void:
	for i in 12:
		var e := _edge(i)
		_stroke(box.get_endpoint(e.x), box.get_endpoint(e.y), c, line_width)
	var fc := Color(c, fill_alpha * 0.6)
	for f in 6:
		var q := _face(f)
		_quad(box.get_endpoint(q.x), box.get_endpoint(q.y), box.get_endpoint(q.z), box.get_endpoint(q.w), fc, true)


static func _edge(i: int) -> Vector2i:
	const EDGES: Array[Vector2i] = [Vector2i(0, 1), Vector2i(1, 3), Vector2i(3, 2), Vector2i(2, 0),
		Vector2i(4, 5), Vector2i(5, 7), Vector2i(7, 6), Vector2i(6, 4),
		Vector2i(0, 4), Vector2i(1, 5), Vector2i(2, 6), Vector2i(3, 7)]
	return EDGES[i]


## Corner indices of one box face, in order around it (AABB endpoint bits: x=4, y=2, z=1).
static func _face(i: int) -> Vector4i:
	const FACES: Array[Vector4i] = [Vector4i(0, 1, 3, 2), Vector4i(4, 5, 7, 6), Vector4i(0, 1, 5, 4),
		Vector4i(2, 3, 7, 6), Vector4i(0, 2, 6, 4), Vector4i(1, 3, 7, 5)]
	return FACES[i]
