extends RefCounted

var spatial_scale := Vector3.ONE
var onset_sensitivity := 2.5
var decorrelation := 0.0
var frequency_reference := 1000.0
var filtered_position := Vector3.ZERO
var amplitude_reference := 0.001
var flux_average := 0.0
var armed := true
var band_baseline := Vector3.ZERO
var bands_initialized := false

func reset() -> void:
	amplitude_reference = 0.001
	flux_average = 0.0
	armed = true
	bands_initialized = false
	filtered_position = Vector3.ZERO

func silence(dt: float, new_phrase: bool) -> void:
	flux_average *= exp(-3.0 * dt)
	if new_phrase:
		armed = true

func update(frame: Dictionary, dt: float, new_phrase: bool) -> Dictionary:
	var rms := float(frame.rms)
	var flux := float(frame.flux)
	var slope := float(frame.envelope_slope)
	amplitude_reference = maxf(rms, amplitude_reference * exp(-0.15 * dt))
	var confidence := clampf(rms / maxf(amplitude_reference, 0.001), 0.0, 1.0)
	var ratio := flux / maxf(flux_average, 0.001)
	var attack := armed and ratio >= onset_sensitivity and (slope > 0.0 or float(frame.normalized_flux) > 0.15)
	if ratio < 1.3:
		armed = true
	flux_average = lerpf(flux_average, flux, 1.0 - exp(-2.0 * dt))
	var pos := spectral_position(frame, dt, confidence, attack, slope < 0.0, new_phrase)
	return {"position": pos, "attack": attack, "confidence": confidence, "ratio": ratio}

# Maps spectral features to fixed coordinates and smooths movement between them
func spectral_position(frame: Dictionary, dt: float, confidence: float, attack: bool, decaying: bool, new_phrase: bool) -> Vector3:
	var reference := maxf(frequency_reference, 1.0)
	var raw := Vector3(float(frame.centroid), float(frame.spread), float(frame.normalized_flux))
	var x := log(1.0 + maxf(raw.x, 0.0) / reference) - log(2.0)
	var y := log(1.0 + maxf(raw.y, 0.0) / reference) - log(2.0)
	var z := sqrt(clampf(raw.z, 0.0, 1.0)) * 2.0 - 1.0
	# Optional fixed shear, doesn't learn a new coordinate system over time
	var target := Vector3(tanh(x), tanh(y - x * decorrelation), z) * spatial_scale
	var speed := 35.0
	if decaying and confidence < 0.25:
		speed = 15.0
	filtered_position = target if new_phrase or attack else filtered_position.lerp(target, 1.0 - exp(-speed * dt))
	return filtered_position

# Compares each band to its usual level
func color_factor(frame: Dictionary, dt: float) -> float:
	var bands := Vector3(float(frame.bass), float(frame.mid), float(frame.treble))
	if not bands_initialized:
		band_baseline = bands
		bands_initialized = true
	var change := bands - band_baseline
	band_baseline = band_baseline.lerp(bands, 1.0 - exp(-dt / 5.0))
	var weights := Vector3(exp(change.x * 12.0), exp(change.y * 12.0), exp(change.z * 12.0))
	return (weights.y * 0.5 + weights.z) / (weights.x + weights.y + weights.z)
