class_name GSSpawnBubble3D
extends Node3D

## A faint rim-lit shell hugging a spawn-protected body. Presentation only, it reads nothing from the ledger: a game calls [method sync]
## each frame with "is this body protected", and the bubble shows, hides and follows. Attach it as a child of the body (it then follows
## for free) or give it a [member target]. Gated by [code]GSSpawnRules.protection_bubble[/code] on the caller's side.

const SHADER_CODE := """
shader_type spatial;
render_mode blend_mix, unshaded, cull_back, depth_draw_never;
uniform vec4 tint : source_color = vec4(0.35, 0.75, 1.0, 1.0);
uniform float pulse = 0.0;
uniform float opacity = 0.45;
void fragment() {
	float f = pow(1.0 - clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0), 3.0);
	ALBEDO = tint.rgb;
	// Rim only: the middle stays clear so the body reads through, and a shell next to the camera fades out.
	ALPHA = clamp(f * (0.8 + 0.1 * sin(pulse)), 0.0, 0.9) * opacity * smoothstep(0.5, 2.0, length(VERTEX));
}
"""

## Metres. Just outside a standing player's body (about 0.3 m to 0.4 m wide at the shoulders).
@export var radius: float = 0.5:
	set(value):
		radius = maxf(value, 0.01)
		_size_mesh()
## Metres from the bottom of the shell to its top; never less than [code]radius * 2[/code] (a sphere).
@export var height: float = 2.0:
	set(value):
		height = value
		_size_mesh()
@export var tint: Color = Color(0.35, 0.75, 1.0)
## How solid the bubble is, 0 (invisible) to 1 (the old look). Low by default: at 64 players a crowd of respawned bots in
## opaque glass hid the bots and the shots at them. Above 1 is allowed.
@export var opacity: float = 0.45:
	set(value):
		opacity = maxf(value, 0.0)
		if _mat != null:
			_mat.set_shader_parameter("opacity", opacity)
## Local offset of the bubble's centre from this node's origin (body centre height).
@export var center_offset: Vector3 = Vector3(0, 0.9, 0)

var target: Node3D = null

## One compiled Shader for every bubble (a Shader per instance compiled about 26 ms each); tint and pulse stay per instance on the material.
static var _shader: Shader = null


static func _shared_shader() -> Shader:
	if _shader == null:
		_shader = Shader.new()
		_shader.code = SHADER_CODE
	return _shader

var _mesh: MeshInstance3D = null
var _mat: ShaderMaterial = null
var _time: float = 0.0


func _init() -> void:
	visible = false
	_mesh = MeshInstance3D.new()
	_mesh.name = "Bubble"
	_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var capsule := CapsuleMesh.new()
	capsule.radial_segments = 32
	capsule.rings = 8
	_mesh.mesh = capsule
	_size_mesh()
	_mat = ShaderMaterial.new()
	_mat.shader = _shared_shader()
	_mat.set_shader_parameter("tint", tint)
	_mat.set_shader_parameter("opacity", opacity)
	_mesh.material_override = _mat
	add_child(_mesh)


func _size_mesh() -> void:
	var capsule := (_mesh.mesh as CapsuleMesh) if _mesh != null else null
	if capsule != null:
		capsule.radius = radius
		capsule.height = maxf(height, radius * 2.0)


func _ready() -> void:
	_mesh.position = center_offset
	# READY turns processing on for an overridden _process; a hidden bubble (most of them) has nothing to animate.
	set_process(visible)


func _notification(what: int) -> void:
	# Node3D sends no visibility notification outside the tree, so re-check on every entry.
	if what == NOTIFICATION_VISIBILITY_CHANGED or what == NOTIFICATION_ENTER_TREE:
		set_process(visible)


## Shows or hides the bubble. When [member target] is set the bubble also moves to it.
func sync(is_protected: bool) -> void:
	visible = is_protected

	if is_protected and target != null and is_inside_tree() and target.is_inside_tree():
		global_position = target.global_position


func _process(delta: float) -> void:
	if not visible:
		return

	_time += delta
	_mat.set_shader_parameter("pulse", _time * 6.0)
