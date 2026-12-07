extends MeshInstance3D

@export_group("Audio")
@export var bus_name: String = "spotify_kent"
@export var effect_index: int = 0
@export var min_freq: float = 20.0
@export var max_freq: float = 16000.0
## Maps 0 dBFS to an assumed acoustic SPL for ISO 226 evaluation (typically 85–110 dB).
@export var spl_reference_db: float = 95.0
@export var min_phon: float = 20.0
@export var max_phon: float = 85.0

@export_group("Cochleagram Texture")
@export var num_bands: int = 64
@export var history_len: int = 256
## Temporal smoothing (0 = raw, 0.8 = heavy smoothing).
@export_range(0.0, 0.95) var smoothing: float = 0.25
## Toggle on to feed fake sine ridges into the shader and verify displacement without audio.
@export var test_signal: bool = false	

# ISO 226:2003 standard reference points: [freq_hz, af, L_U, T_f]
const ISO226_TABLE := [
	[20.0,    0.532, -31.6, 78.5],
	[31.5,    0.480, -23.0, 59.5],
	[63.0,    0.405, -13.7, 37.5],
	[125.0,   0.330,  -7.1, 22.1],
	[250.0,   0.280,  -2.9, 11.4],
	[500.0,   0.256,  -0.6,  4.4],
	[1000.0,  0.250,   0.0,  2.4],
	[2000.0,  0.246,   1.3, -1.3],
	[3150.0,  0.243,   4.6, -4.0],
	[4000.0,  0.243,   3.9, -5.4],
	[6300.0,  0.250,  -2.0,  6.0],
	[8000.0,  0.259,  -6.9, 12.6],
	[12500.0, 0.301, -12.3, 15.0],
	[16000.0, 0.340, -18.0, 26.0],
]

var _analyzer: AudioEffectSpectrumAnalyzerInstance
var _img: Image
var _tex: ImageTexture
var _mat: ShaderMaterial

var _band_edges: PackedFloat32Array
var _band_params: Array[Vector3] = [] # Precomputed (af, L_U, T_f) per band
var _prev_vals: PackedFloat32Array
var _write_head: int = 0
var _time: float = 0.0


func _ready() -> void:
	for device in AudioServer.get_input_device_list():
		if "CABLE Output" in device or "Stereo Mix" in device:
			AudioServer.input_device = device
			break

	var bus_idx := AudioServer.get_bus_index(bus_name)
	assert(bus_idx != -1, "Audio bus '%s' not found." % bus_name)
	_analyzer = AudioServer.get_bus_effect_instance(bus_idx, effect_index) as AudioEffectSpectrumAnalyzerInstance
	assert(_analyzer != null, "Add AudioEffectSpectrumAnalyzer to bus '%s' at index %d." % [bus_name, effect_index])

	_build_erb_bands()

	_img = Image.create_empty(history_len, num_bands, false, Image.FORMAT_RH)
	_tex = ImageTexture.create_from_image(_img)

	_mat = get_active_material(0) as ShaderMaterial
	assert(_mat != null, "Assign a ShaderMaterial with cochleagram_sphere.gdshader.")
	_mat.set_shader_parameter("height_map", _tex)
	_mat.set_shader_parameter("tex_size", Vector2(history_len, num_bands))


func _process(delta: float) -> void:
	if _analyzer == null or _mat == null:
		return

	_time += delta

	for b in num_bands:
		var norm_h: float
		if test_signal:
			norm_h = 0.5 + 0.5 * sin(_time * 4.0 + float(b) * 0.25)
		else:
			var f_low := _band_edges[b]
			var f_high := _band_edges[b + 1]
			var mag_vec := _analyzer.get_magnitude_for_frequency_range(
				f_low, f_high, AudioEffectSpectrumAnalyzerInstance.MAGNITUDE_MAX
			)
			var mag := (mag_vec.x + mag_vec.y) * 0.5
			var db_fs := linear_to_db(maxf(mag, 1e-6))
			var db_spl := db_fs + spl_reference_db

			var p := _band_params[b]
			var phon := _spl_to_phon(db_spl, p.x, p.y, p.z)
			norm_h = clampf((phon - min_phon) / (max_phon - min_phon), 0.0, 1.0)

		norm_h = lerpf(norm_h, _prev_vals[b], smoothing)
		_prev_vals[b] = norm_h
		_img.set_pixel(_write_head, b, Color(norm_h, 0.0, 0.0, 1.0))

	_tex.update(_img)
	_mat.set_shader_parameter("head_uv", float(_write_head) / float(history_len))
	_write_head = (_write_head + 1) % history_len


# --- ERB-rate scale (Glasberg & Moore, 1990) ---

func _hz_to_erb(f: float) -> float:
	return 21.4 * log(0.00437 * f + 1.0) / log(10.0)


func _erb_to_hz(erb: float) -> float:
	return (pow(10.0, erb / 21.4) - 1.0) / 0.00437


func _build_erb_bands() -> void:
	_band_edges.resize(num_bands + 1)
	_prev_vals.resize(num_bands)
	_prev_vals.fill(0.0)
	_band_params.clear()

	var erb_min := _hz_to_erb(min_freq)
	var erb_max := _hz_to_erb(max_freq)

	for i in num_bands + 1:
		var t := float(i) / float(num_bands)
		_band_edges[i] = _erb_to_hz(lerpf(erb_min, erb_max, t))

	for b in num_bands:
		var f_center := sqrt(_band_edges[b] * _band_edges[b + 1])
		_band_params.append(_interpolate_iso226(f_center))


# --- ISO 226:2003 Fletcher-Munson ---

func _interpolate_iso226(freq: float) -> Vector3:
	if freq <= ISO226_TABLE[0][0]:
		return Vector3(ISO226_TABLE[0][1], ISO226_TABLE[0][2], ISO226_TABLE[0][3])
	var last := ISO226_TABLE.size() - 1
	if freq >= ISO226_TABLE[last][0]:
		return Vector3(ISO226_TABLE[last][1], ISO226_TABLE[last][2], ISO226_TABLE[last][3])

	var log_f := log(freq)
	for i in last:
		var f0: float = ISO226_TABLE[i][0]
		var f1: float = ISO226_TABLE[i + 1][0]
		if freq >= f0 and freq <= f1:
			var t := (log_f - log(f0)) / (log(f1) - log(f0))
			return Vector3(
				lerpf(ISO226_TABLE[i][1], ISO226_TABLE[i + 1][1], t),
				lerpf(ISO226_TABLE[i][2], ISO226_TABLE[i + 1][2], t),
				lerpf(ISO226_TABLE[i][3], ISO226_TABLE[i + 1][3], t)
			)
	return Vector3(0.25, 0.0, 2.4)


func _spl_to_phon(lp: float, af: float, lu: float, tf: float) -> float:
	var a_f := pow(10.0, af * (lp + lu - 94.0) / 10.0)
	var t_term := pow(0.4 * pow(10.0, (tf + lu) / 10.0 - 9.0), af)
	var b_f := a_f - t_term
	var inner := (b_f / 4.47e-3) + 1.15
	if inner <= 1.0:
		return 0.0
	return 40.0 * (log(inner) / log(10.0))
