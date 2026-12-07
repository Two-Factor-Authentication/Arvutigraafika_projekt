extends RefCounted

var active_beams: Array[Dictionary] = []

# Each connection gets its own animation so attacks don't have to wait
func start_beam(owner: Node3D, elapsed_time: float, path: PackedVector3Array, start_scale: float, end_scale: float, start_color: float, end_color: float, duration: float) -> void:
	var node := MeshInstance3D.new()
	var mesh := ImmediateMesh.new()
	var material := ShaderMaterial.new()
	material.shader = preload("res://Shaders/constellation_beam.gdshader")
	material.set_shader_parameter("start_color_factor", start_color)
	material.set_shader_parameter("end_color_factor", end_color)
	node.mesh = mesh
	node.material_override = material
	owner.add_child(node)
	active_beams.append({"node": node, "mesh": mesh, "material": material, "path": path, "start_scale": start_scale, "end_scale": end_scale, "birth": elapsed_time, "duration": duration})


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
	var path: PackedVector3Array = beam.path
	var distances := PackedFloat32Array([0.0])
	for i in range(1, path.size()):
		distances.append(distances[-1] + path[i].distance_to(path[i - 1]))
	var total := distances[-1]
	if total < 0.000001:
		return
	var view := owner.global_transform.basis.inverse() * camera.global_transform.basis.z
	beam.material.set_shader_parameter("progress", progress)
	var offsets := PackedVector3Array()
	# Shares the edges between segments so the beam doesn't have gaps
	for i in path.size():
		var direction := path[mini(i + 1, path.size() - 1)] - path[maxi(i - 1, 0)]
		var side := direction.normalized().cross(view).normalized()
		var width := lerpf(float(beam.start_scale), float(beam.end_scale), distances[i] / total)
		offsets.append(side * 0.11 * width / zoom)
	mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in range(path.size() - 1):
		for corner in [Vector2i(i, 0), Vector2i(i, 1), Vector2i(i + 1, 1), Vector2i(i, 0), Vector2i(i + 1, 1), Vector2i(i + 1, 0)]:
			mesh.surface_set_uv(Vector2(distances[corner.x] / total, corner.y))
			mesh.surface_add_vertex(path[corner.x] + offsets[corner.x] * (2.0 * corner.y - 1.0))
	mesh.surface_end()


func clear() -> void:
	for beam in active_beams:
		beam.node.queue_free()
	active_beams.clear()
