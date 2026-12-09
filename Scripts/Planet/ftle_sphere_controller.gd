extends MeshInstance3D

enum Field { LORENZ, AIZAWA, THOMAS, DADRAS, HALVORSEN }
enum ViewMode { CUTAWAY_SPHERE, SLICE_PLANE, ONION_SHELL, TRI_PLANAR }

@export_group("View & Slice")
@export var view_mode: ViewMode = ViewMode.CUTAWAY_SPHERE
@export var camera_aligned_slice: bool = true
@export_range(-0.95, 0.95) var slice_offset: float = 0.0
@export_range(0.08, 0.98) var shell_radius: float = 0.96
@export var auto_sweep_slice: bool = false
@export_range(0.05, 1.5) var sweep_speed: float = 0.25

@export_group("Field Switching")
@export var active_field: Field = Field.LORENZ:
	set(value):
		active_field = value
		if is_node_ready():
			transition_to(value)
		else:
			_field_a = value
			_field_b = value
@export var auto_cycle: bool = true
@export_range(1.0, 30.0) var hold_duration: float = 8.0
@export_range(0.5, 15.0) var transition_duration: float = 3.5
@export_range(0.25, 3.0) var scale_multiplier: float = 1.0

var _mat: ShaderMaterial
var _field_a: int = Field.LORENZ
var _field_b: int = Field.LORENZ
var _blend: float = 0.0
var _is_transitioning: bool = false
var _hold_timer: float = 0.0
var _flow_dir: int = 0
var _sweep_phase: float = 0.0

#checks for the shadermaterial
func _ready() -> void:
	_mat = get_active_material(0) as ShaderMaterial
	if _mat == null:
		push_warning("Attach a ShaderMaterial with ftle_sphere.gdshader to this MeshInstance3D.")

#cancels transitions if not neccessary or if you were already  blending then sets the new blend as the starting point
func transition_to(target: Field) -> void:
	var target_id := int(target)
	if not _is_transitioning and target_id == _field_a:
		return
	if _is_transitioning and target_id == _field_b:
		return

	if _is_transitioning and _blend > 0.5:
		_field_a = _field_b
	_field_b = target_id
	_blend = 0.0
	_is_transitioning = true
	_hold_timer = 0.0

#increments active field by plus one modulo 5
func next_field() -> void:
	var base := _field_b if _is_transitioning else _field_a
	active_field = ((base + 1) % Field.size()) as Field

#does litteraly what it says it does. handles unhandled keyboard presses.
func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_SPACE: next_field()
			KEY_1: active_field = Field.LORENZ
			KEY_2: active_field = Field.AIZAWA
			KEY_3: active_field = Field.THOMAS
			KEY_4: active_field = Field.DADRAS
			KEY_5: active_field = Field.HALVORSEN
			KEY_M: view_mode = ((view_mode + 1) % ViewMode.size()) as ViewMode
			KEY_F: _flow_dir = 1 - _flow_dir


func _process(delta: float) -> void:
	if _mat == null:
		return


	# Advance field transition
	var smooth_blend := 0.0
	if _is_transitioning:
		_blend += delta / maxf(transition_duration, 0.05)
		if _blend >= 1.0:
			_field_a = _field_b
			_blend = 0.0
			_is_transitioning = false
		else:
			smooth_blend = _blend * _blend * (3.0 - 2.0 * _blend)
	elif auto_cycle:
		_hold_timer += delta
		if _hold_timer >= hold_duration:
			next_field()

	# Align slice plane to face the camera smoothly (even when flying inside the sphere)
	if camera_aligned_slice:
		var cam := get_viewport().get_camera_3d()
		if cam:
			var p0 := to_local(cam.global_position)
			var p1 := to_local(cam.global_position - cam.global_transform.basis.z)
			var normal := -(p1 - p0).normalized()
			if normal.length_squared() > 0.5:
				_mat.set_shader_parameter("slice_normal", normal)

	_mat.set_shader_parameter("view_mode", int(view_mode))
	_mat.set_shader_parameter("flow_direction", _flow_dir)
	_mat.set_shader_parameter("field_a", _field_a)
	_mat.set_shader_parameter("field_b", _field_b)
	_mat.set_shader_parameter("blend", smooth_blend)
	_mat.set_shader_parameter("scale_multiplier", scale_multiplier)
	_mat.set_shader_parameter("slice_offset", slice_offset)
	_mat.set_shader_parameter("shell_radius", shell_radius)
