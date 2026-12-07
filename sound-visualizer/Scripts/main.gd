extends Node

@onready var analyzer = $AudioAnalyzer

func round_to_dec(num, digit):
	return round(num * pow(10.0, digit)) / pow(10.0, digit)

func _ready():
	print("Starting...")

var frames_passed := 0

func print_benchmark():
	frames_passed += 1
	if frames_passed >= 60:
		frames_passed = 0
		print("avg %.0f us, max %.0f us" % [analyzer.get_process_time_us(), analyzer.get_process_time_max_us()])
		print("Windowing: %.2f us | FFT: %.2f us | Magnitudes: %.2f us" % [
			analyzer.get_windowing_time_us(),
			analyzer.get_fft_time_us(),
			analyzer.get_magnitude_time_us()
		])

func print_levels():
	print("\nPeak: ", round_to_dec(analyzer.get_peak(), 3), "	Loudness: ", round_to_dec(analyzer.get_loudness(), 3))
	print("Bass: ", round_to_dec(analyzer.get_bass(), 3), "	Mid: ", round_to_dec(analyzer.get_mid(), 3), "	Treble: ", round_to_dec(analyzer.get_treble(), 3))
	print("Centroid: %5d Hz    Spread: %5d Hz    Flux: %7.4f" % [
	int(analyzer.get_centroid()),
	int(analyzer.get_spread()),
	analyzer.get_flux()
])

func _process(_dt):
	print_benchmark()
	#print_levels()
	AudioValueManager.update_audio_values(round_to_dec(analyzer.get_loudness(), 3),
	round_to_dec(analyzer.get_peak(), 3), round_to_dec(analyzer.get_treble(), 3), round_to_dec(analyzer.get_mid(), 3),
	round_to_dec(analyzer.get_bass(), 3), int(analyzer.get_centroid()), int(analyzer.get_spread()),
	round_to_dec(analyzer.get_flux(), 3), round_to_dec(analyzer.get_normalized_flux(), 3),
	round_to_dec(analyzer.get_flatness(), 3), round_to_dec(analyzer.get_rms(), 3),
	round_to_dec(analyzer.get_envelope(), 3), round_to_dec(analyzer.get_envelope_slope(), 3),
	analyzer.is_silent())
	
	
