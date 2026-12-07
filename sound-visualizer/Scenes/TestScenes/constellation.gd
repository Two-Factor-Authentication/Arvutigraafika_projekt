extends Node3D

@export var analyzer: AudioAnalyzer
@export_group("Mapping")
@export var spatial_scale := Vector3(4.5, 1.65, 2.5)
@export_range(0.0, 1.0) var decorrelation := 0.0
@export var frequency_reference := 1000.0
@export_group("Stars")
@export var max_stars := 150
@export var min_star_scale := 0.25
@export var max_star_scale := 2.0
@export_group("Emission")
@export var min_spawn_interval := 0.12
@export var attack_interval := 0.05
@export_group("Lifetime")
@export var star_lifetime := 10.0
@export var fade_duration := 8.5
@export var connection_lifetime := 7.0
@export var connection_opacity := 0.18
@export var flash_decay := 6.0
@export_group("Beam")
@export var beam_duration := 0.075
@export var onset_sensitivity := 2.5
@export_group("Presentation")
@export var rotation_speed := 0.0 # Degrees per second
@export var depth_strength := 0.15
@export var adaptive_framing := true
@export var framing_area := Rect2(0.03, 0.03, 0.94, 0.39)
var framing := preload("res://Scripts/Constellation/constellation_framing.gd").new()
var mapper = preload("res://Scripts/Constellation/spectral_mapper.gd").new()
var beams := preload("res://Scripts/Constellation/constellation_beams.gd").new()
var original_scale := Vector3.ONE
var star_scales := PackedFloat32Array()

@onready var stars: MultiMesh = $Stars.multimesh
@onready var connections: MeshInstance3D = $Connections
var star_material: ShaderMaterial
var line_material: ShaderMaterial
var line_mesh := ImmediateMesh.new()
var positions := PackedVector3Array()
var birth_times := PackedFloat32Array()
var segments := PackedInt32Array()
var write_head := 0
var star_count := 0
var current_segment := 0
var elapsed_time := 0.0
var silence_time := 1.0
var new_phrase := true
var last_star_position := Vector3.ZERO
var last_audio_time := -1.0
var last_spawn_audio := -100.0
var last_scale := 1.0
var last_color := 0.5
var beam_durations := PackedFloat32Array()
var paths: Array[PackedVector3Array] = []
var pending_path := PackedVector3Array()


func _ready() -> void:
	if analyzer == null or stars == null:
		push_error("Constellation needs AudioAnalyzer and Stars MultiMesh")
		set_process(false)
		return
	max_stars = maxi(2, max_stars)
	original_scale = scale
	initialize_mapper()
	initialize_stars()
	initialize_connections()


func initialize_mapper() -> void:
	mapper.decorrelation = decorrelation
	mapper.frequency_reference = frequency_reference
	mapper.spatial_scale = spatial_scale
	mapper.onset_sensitivity = onset_sensitivity


func initialize_stars() -> void:
	stars.instance_count = 0
	stars.transform_format = MultiMesh.TRANSFORM_3D
	stars.use_custom_data = true
	stars.use_colors = true
	var quad := QuadMesh.new()
	quad.size = Vector2(0.22, 0.22)
	star_material = ShaderMaterial.new()
	star_material.shader = preload("res://Shaders/constellation_star.gdshader")
	quad.material = star_material
	stars.mesh = quad
	$Stars.material_override = null
	stars.instance_count = max_stars
	stars.visible_instance_count = -1
	positions.resize(max_stars)
	star_scales.resize(max_stars)
	birth_times.resize(max_stars)
	segments.resize(max_stars)
	beam_durations.resize(max_stars)
	paths.resize(max_stars)
	for i in max_stars:
		hide_star(i)


func initialize_connections() -> void:
	line_material = ShaderMaterial.new()
	line_material.shader = preload("res://Shaders/constellation_line.gdshader")
	connections.mesh = line_mesh
	connections.material_override = line_material
	star_material.set_shader_parameter("star_lifetime", star_lifetime)
	star_material.set_shader_parameter("fade_duration", fade_duration)
	star_material.set_shader_parameter("flash_decay", flash_decay)
	line_material.set_shader_parameter("star_lifetime", connection_lifetime)
	line_material.set_shader_parameter("fade_duration", connection_lifetime * 0.8)
	line_material.set_shader_parameter("line_opacity", connection_opacity)


func _process(delta: float) -> void:
	elapsed_time += delta
	if rotation_speed != 0.0:
		rotate_y(deg_to_rad(rotation_speed) * delta)
	star_material.set_shader_parameter("elapsed_time", elapsed_time)
	star_material.set_shader_parameter("depth_strength", depth_strength)
	line_material.set_shader_parameter("elapsed_time", elapsed_time)
	var changed := remove_expired_stars()
	var frames: Array = analyzer.consume_feature_frames()
	for frame in frames:
		if process_audio_frame(frame):
			changed = true
	update_framing(delta)
	if beams.update_beams(self, elapsed_time, framing.zoom):
		changed = true
	if changed:
		update_connections()


# Uses audio time instead of render delta for feature smoothing and emission
func process_audio_frame(frame: Dictionary) -> bool:
	var timestamp := float(frame.timestamp)
	if timestamp == last_audio_time:
		return false
	if timestamp < last_audio_time:
		clear_history()
		last_audio_time = -1.0
		new_phrase = true
		pending_path.clear()
		last_spawn_audio = -100.0
		mapper.reset()
	var dt := clampf(timestamp - last_audio_time, 0.001, 0.1) if last_audio_time >= 0.0 else 0.010667
	last_audio_time = timestamp
	if frame.silent:
		silence_time += dt
		if silence_time >= 0.15:
			new_phrase = true
		mapper.silence(dt, new_phrase)
		return false
	silence_time = 0.0
	mapper.spatial_scale = spatial_scale
	mapper.onset_sensitivity = onset_sensitivity
	var result: Dictionary = mapper.update(frame, dt, new_phrase)
	var pos: Vector3 = result.position
	var attack: bool = result.attack
	var confidence: float = result.confidence
	var ratio: float = result.ratio
	var tint: float = mapper.color_factor(frame, dt)
	if new_phrase or attack:
		pending_path.clear()
	if not new_phrase:
		pending_path.append(pos)
		if pending_path.size() > 64:
			pending_path.remove_at(0)
	var spawn := should_spawn(timestamp, attack)
	var attack_strength := clampf((ratio - 1.0) / 5.0, 0.0, 1.0) if attack else 0.0
	var strength := clampf(pow(confidence, 1.5) + attack_strength * 0.35, 0.0, 1.0)
	if not spawn:
		return false
	add_star(pos, strength, attack_strength, tint, timestamp, attack)
	if attack:
		mapper.armed = false
	return true


# Lets similar sounds build up in the same place
func should_spawn(timestamp: float, attack: bool) -> bool:
	if new_phrase or star_count == 0:
		return true
	var gap := timestamp - last_spawn_audio
	return gap >= (attack_interval if attack else min_spawn_interval)


func add_star(pos: Vector3, strength: float, attack: float, tint: float, timestamp: float, sharp: bool) -> void:
	var connect_to_previous := star_count > 0 and not new_phrase
	if new_phrase:
		current_segment += 1
	new_phrase = false
	var i := write_head
	positions[i] = pos
	segments[i] = current_segment
	birth_times[i] = elapsed_time
	var star_scale := lerpf(min_star_scale, max_star_scale, strength)
	star_scales[i] = star_scale
	stars.set_instance_transform(i, Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * (star_scale / framing.zoom)), pos))
	stars.set_instance_custom_data(i, Color(elapsed_time, tint, 1.0, attack))
	beam_durations[i] = 0.0
	paths[i] = PackedVector3Array()
	if connect_to_previous and last_star_position.distance_to(pos) >= 0.001:
		var duration := maxf(0.01, beam_duration * lerpf(1.5, 0.65, attack))
		beam_durations[i] = duration
		paths[i] = make_path(last_star_position, pos, sharp)
		beams.start_beam(self, elapsed_time, paths[i], last_scale, star_scale, last_color, tint, duration)
	write_head = (write_head + 1) % max_stars
	star_count = mini(star_count + 1, max_stars)
	last_scale = star_scale
	last_color = tint
	last_star_position = pos
	last_spawn_audio = timestamp
	pending_path.clear()


func hide_star(i: int) -> void:
	stars.set_instance_transform(i, Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * 0.00001), Vector3.ZERO))
	stars.set_instance_custom_data(i, Color(0.0, 0.0, 0.0, 0.0))

func remove_expired_stars() -> bool:
	var before := star_count
	while star_count > 0:
		var i := oldest_index()
		if elapsed_time - birth_times[i] < star_lifetime:
			break
		hide_star(i)
		star_count -= 1
	return before != star_count

func update_connections() -> void:
	line_mesh.clear_surfaces()
	var oldest := oldest_index()
	var started := false
	for j in range(star_count - 1):
		var a := (oldest + j) % max_stars
		var b := (oldest + j + 1) % max_stars
		if paths[b].size() < 2 or elapsed_time - birth_times[b] < beam_durations[b] or segments[a] != segments[b]:
			continue
		if not started:
			line_mesh.surface_begin(Mesh.PRIMITIVE_LINES)
			started = true
		var path := paths[b]
		for k in range(path.size() - 1):
			for n in [k, k + 1]:
				var weight := float(n) / float(path.size() - 1)
				line_mesh.surface_set_uv(Vector2(lerpf(birth_times[a], birth_times[b], weight), 0.0))
				line_mesh.surface_add_vertex(path[n])
	if started:
		line_mesh.surface_end()

# Changes the framing without changing the stored star positions
func update_framing(delta: float) -> void:
	var camera := get_viewport().get_camera_3d()
	if camera == null:
		return

	var oldest := oldest_index()
	var previous_zoom := framing.zoom

	if not adaptive_framing:
		framing.reset()
	elif silence_time < 0.15:
		var visible_points := PackedVector3Array()
		for j in star_count:
			visible_points.append(positions[(oldest + j) % max_stars])
		framing.update(visible_points, self, camera, framing_area, delta)
	else:
		framing.hold()

	if framing.zoom != previous_zoom:
		scale = original_scale * framing.zoom

		# Zoom the distances between stars, not the stars themselves
		for j in star_count:
			var i := (oldest + j) % max_stars
			var star_scale := star_scales[i] / framing.zoom
			stars.set_instance_transform(i, Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * star_scale), positions[i]))

# Uses the positions between stars, rounds off the corners a little
func make_path(start: Vector3, end: Vector3, sharp: bool) -> PackedVector3Array:
	var straight := PackedVector3Array([start, end])
	if sharp or pending_path.size() < 8:
		return straight

	var distance := start.distance_to(end)
	if distance < 0.001:
		return straight

	var middle_index := floori(pending_path.size() * 0.5)
	var middle := pending_path[middle_index]
	var offset := middle - start.lerp(end, 0.5)

	# Skips curves if the points stray too far from the line
	if offset.length() > distance * 0.15:
		return straight

	offset = offset.limit_length(distance * 0.05)

	var path := PackedVector3Array()
	for i in range(7):
		var t := float(i) / 6.0
		path.append(start.lerp(end, t) + offset * 4.0 * t * (1.0 - t))

	return path

# Clears the old song if the analyzer starts over
func clear_history() -> void:
	for i in max_stars:
		hide_star(i)
	star_count = 0
	write_head = 0
	line_mesh.clear_surfaces()
	beams.clear()


func oldest_index() -> int:
	return (write_head - star_count + max_stars) % max_stars
