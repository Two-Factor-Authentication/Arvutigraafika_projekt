extends Control

@export_group("Audio")
@export var bus_name: String = "spotify_kent"
@export var effect_index: int = 0
@export var min_freq: float = 20.0
@export var max_freq: float = 16000.0
@export var min_db: float = -60.0
@export var max_db: float = 0.0

@export_group("Visuals")
@export var bar_count: int = 64
@export_range(0.0, 0.95) var smoothing: float = 0.35
@export var peak_fall_speed: float = 0.6
@export var draw_dark_background: bool = true

var _analyzer: AudioEffectSpectrumAnalyzerInstance
var _bars: PackedFloat32Array
var _peaks: PackedFloat32Array
var _freq_edges: PackedFloat32Array
var _frame_peak_db: float = -120.0


func _ready() -> void:
	
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	size = get_viewport_rect().size
	# Auto-fill the viewport if anchors weren't set in the Inspector
	if size == Vector2.ZERO:
		set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var bus_idx := AudioServer.get_bus_index(bus_name)
	assert(bus_idx != -1, "Audio bus '%s' not found." % bus_name)
	_analyzer = AudioServer.get_bus_effect_instance(bus_idx, effect_index) as AudioEffectSpectrumAnalyzerInstance
	assert(_analyzer != null, "No AudioEffectSpectrumAnalyzer on bus '%s' at index %d." % [bus_name, effect_index])

	_bars.resize(bar_count)
	_peaks.resize(bar_count)
	_bars.fill(0.0)
	_peaks.fill(0.0)

	# Logarithmic frequency bins (bass on left, treble on right)
	_freq_edges.resize(bar_count + 1)
	var ratio := max_freq / min_freq
	for i in bar_count + 1:
		_freq_edges[i] = min_freq * pow(ratio, float(i) / float(bar_count))


func _process(delta: float) -> void:
	if _analyzer == null:
		return

	_frame_peak_db = -120.0

	for i in bar_count:
		var mag_vec := _analyzer.get_magnitude_for_frequency_range(
			_freq_edges[i],
			_freq_edges[i + 1],
			AudioEffectSpectrumAnalyzerInstance.MAGNITUDE_MAX
		)
		var mag := (mag_vec.x + mag_vec.y) * 0.5
		var db := linear_to_db(maxf(mag, 1e-6))
		_frame_peak_db = maxf(_frame_peak_db, db)

		var target := clampf((db - min_db) / (max_db - min_db), 0.0, 1.0)
		_bars[i] = lerpf(target, _bars[i], smoothing)
		_peaks[i] = maxf(_bars[i], _peaks[i] - peak_fall_speed * delta)

	queue_redraw()


func _draw() -> void:
	if draw_dark_background:
		draw_rect(Rect2(Vector2.ZERO, size), Color(0.02, 0.02, 0.09, 0.92))

	var pad_x := 32.0
	var usable_w := maxf(size.x - pad_x * 2.0, 1.0)
	var step := usable_w / float(bar_count)
	var bar_w := maxf(step * 0.55, 2.0)
	var mid_y := size.y * 0.5
	var max_half_h := size.y * 0.40

	# Center baseline
	draw_line(
		Vector2(pad_x, mid_y),
		Vector2(size.x - pad_x, mid_y),
		Color(1.0, 1.0, 1.0, 0.2),
		1.5
	)

	# Mirrored bars + translucent peak-hold trails
	for i in bar_count:
		var t := float(i) / float(max(bar_count - 1, 1))
		var col := _bar_color(t)
		var x := pad_x + i * step + (step - bar_w) * 0.5

		var peak_h := _peaks[i] * max_half_h
		if peak_h > 1.0:
			var ghost_col := Color(col.r, col.g, col.b, 0.28)
			draw_rect(Rect2(x, mid_y - peak_h, bar_w, peak_h * 2.0), ghost_col)

		var h := maxf(_bars[i] * max_half_h, 1.5)
		draw_rect(Rect2(x, mid_y - h, bar_w, h * 2.0), col)

	# Frequency ticks + live diagnostic readout
	var font := ThemeDB.fallback_font
	var ratio := max_freq / min_freq
	for freq in [20.0, 63.0, 250.0, 1000.0, 4000.0, 16000.0]:
		var frac := log(freq / min_freq) / log(ratio)
		var lx := pad_x + frac * usable_w
		var label := "%d Hz" % int(freq) if freq < 1000.0 else "%d kHz" % int(freq / 1000.0)
		draw_string(font, Vector2(lx - 18.0, size.y - 14.0), label, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color(0.75, 0.8, 0.9, 0.8))

	var status := "Bus: %s | Input: %s | Peak: %.1f dBFS" % [bus_name, AudioServer.input_device, _frame_peak_db]
	draw_string(font, Vector2(16.0, 26.0), status, HORIZONTAL_ALIGNMENT_LEFT, -1, 15, Color.WHITE)


func _bar_color(t: float) -> Color:
	var c_low := Color(1.0, 0.85, 0.1)   # Yellow/orange (bass)
	var c_mid := Color(1.0, 0.15, 0.75)  # Magenta (mids)
	var c_high := Color(0.1, 0.9, 1.0)   # Cyan (treble)
	if t < 0.5:
		return c_low.lerp(c_mid, t * 2.0)
	return c_mid.lerp(c_high, (t - 0.5) * 2.0)
