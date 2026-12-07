extends RefCounted

var active_beams: Array[Dictionary] = []

# Each connection gets its own animation so attacks don't have to wait
func start_beam(owner: Node3D, elapsed_time: float, start: Vector3, end: Vector3, start_scale: float, end_scale: float, start_color: float, end_color: float, duration: float) -> void:
	var node := MeshInstance3D.new()
	var mesh := ImmediateMesh.new()
	var material := ShaderMaterial.new()
	material.shader = preload("res://Shaders/constellation_beam.gdshader")
	material.set_shader_parameter("start_color_factor", start_color)
	material.set_shader_parameter("end_color_factor", end_color)
	node.mesh = mesh
	node.material_override = material
	owner.add_child(node)
	active_beams.append({"node": node, "mesh": mesh, "material": material, "start": start, "end": end, "start_scale": start_scale, "end_scale": end_scale, "birth": elapsed_time, "duration": duration})


func update_beams(owner: Node3D, elapsed_time: float, zoom: float) -> bool:
	var changed := false
	for i in range(active_beams.size() - 1, -1, -1):
		var beam := active_beams[i]
		var progress := (elapsed_time - float(beam.birth)) / float(beam.duration)
		if progress >= 1.0:
			beam.node.queue_free()
			active_beams.remove_at(i)
			changed = true
		else:
			draw_beam(owner, beam, progress, zoom)
	return changed


func draw_beam(owner: Node3D, beam: Dictionary, progress: float, zoom: float) -> void:
	var mesh: ImmediateMesh = beam.mesh
	mesh.clear_surfaces()
	var camera := owner.get_viewport().get_camera_3d()
	if camera == null:
		return
	var start: Vector3 = beam.start
	var end: Vector3 = beam.end
	var direction := end - start
	if direction.length_squared() < 0.000000000001:
		return
	var view := owner.global_transform.basis.inverse() * camera.global_transform.basis.z
	var side := direction.normalized().cross(view).normalized()
	beam.material.set_shader_parameter("progress", progress)

	# Matches the width of both stars
	var start_offset := side * 0.11 * float(beam.start_scale) / zoom
	var end_offset := side * 0.11 * float(beam.end_scale) / zoom
	mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
	for uv in [Vector2(0, 0), Vector2(0, 1), Vector2(1, 1), Vector2(0, 0), Vector2(1, 1), Vector2(1, 0)]:
		var point := start.lerp(end, uv.x)
		var offset := start_offset.lerp(end_offset, uv.x)
		mesh.surface_set_uv(uv)
		mesh.surface_add_vertex(point + offset * (2.0 * uv.y - 1.0))
	mesh.surface_end()


func clear() -> void:
	for beam in active_beams:
		beam.node.queue_free()
	active_beams.clear()
