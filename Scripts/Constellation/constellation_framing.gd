extends RefCounted

var zoom := 1.0
var zoom_in_time := 0.0
var zooming_in := false
var zooming_out := false
const MAX_ZOOM := 8.0

func update(points: PackedVector3Array, constellation: Node3D, camera: Camera3D, area: Rect2, delta: float) -> void:
	if points.is_empty() or camera.projection != Camera3D.PROJECTION_ORTHOGONAL:
		hold()
		return
	var viewport_size := camera.get_viewport().get_visible_rect().size
	if viewport_size.x <= 0.0 or viewport_size.y <= 0.0:
		return
	var origin := camera.unproject_position(constellation.global_position) / viewport_size
	if not area.has_point(origin):
		hold()
		return
	var low := Vector2(INF, INF)
	var high := Vector2(-INF, -INF)
	var radius := 0.0
	for point in points:
		var projected := camera.unproject_position(constellation.to_global(point)) / viewport_size
		var offset := (projected - origin) / zoom
		low = low.min(offset)
		high = high.max(offset)
		var room_x := area.end.x - origin.x if offset.x >= 0.0 else origin.x - area.position.x
		var room_y := area.end.y - origin.y if offset.y >= 0.0 else origin.y - area.position.y
		radius = maxf(radius, absf(offset.x) / maxf(room_x, 0.001))
		radius = maxf(radius, absf(offset.y) / maxf(room_y, 0.001))

	# Uses the size of the cluster for zooming in, distance to the edges for zooming out
	var extent := (high - low) / area.size
	var fill := maxf(extent.x, extent.y)
	# Lets points stray a little outside the box before zooming out
	var safe_zoom := 0.95 / maxf(radius, 0.0001)
	if radius * zoom > 1.10:
		zooming_out = true
		zooming_in = false
		zoom_in_time = 0.0
	if zooming_out:
		if zoom <= safe_zoom * 1.02:
			zooming_out = false
		else:
			# Limits the zoom speed even if a new point is far away
			var target_out := maxf(safe_zoom, zoom * exp(-0.9 * delta))
			zoom = maxf(target_out, lerpf(zoom, safe_zoom, 1.0 - exp(-delta / 0.65)))
			return
	if points.size() < 3:
		hold()
		return
	var target := minf(MAX_ZOOM, minf(safe_zoom, 0.75 / maxf(fill, 0.0001)))
	if target <= zoom * 1.05:
		hold()
		return
	if not zooming_in:
		if fill * zoom >= 0.45:
			hold()
			return
		zoom_in_time += delta
		if zoom_in_time < 4.0:
			return
		zooming_in = true
	# Only zooms in if the points stay close for a while
	zoom = minf(zoom * exp(0.18 * delta), lerpf(zoom, target, 1.0 - exp(-delta / 6.0)))

func hold() -> void:
	zooming_out = false
	zoom_in_time = 0.0
	zooming_in = false

func reset() -> void:
	zoom = 1.0
	hold()
