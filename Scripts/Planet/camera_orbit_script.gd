extends Camera3D

@export var distance: float = 3.2
@export var yaw: float = 0.6
@export var pitch: float = 0.35
@export var auto_orbit_speed: float = 0.0

var dragging := false


func _process(delta: float) -> void:
	if not dragging:
		yaw += auto_orbit_speed * delta
	_update_transform()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_LEFT:
			dragging = event.pressed
		elif event.button_index == MOUSE_BUTTON_WHEEL_UP:
			distance = max(0.3, distance * 0.9)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			distance = min(10.0, distance * 1.1)
	elif event is InputEventMouseMotion and dragging:
		yaw -= event.relative.x * 0.006
		pitch = clamp(pitch + event.relative.y * 0.006, -1.5, 1.5)


func _update_transform() -> void:
	var pos := Vector3(
		cos(pitch) * sin(yaw),
		sin(pitch),
		cos(pitch) * cos(yaw)
	) * distance
	look_at_from_position(pos, Vector3.ZERO, Vector3.UP)
