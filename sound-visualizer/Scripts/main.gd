extends Node

@onready var analyzer = $AudioAnalyzer

func round_to_dec(num, digit):
	return round(num * pow(10.0, digit)) / pow(10.0, digit)

func _ready():
	print("Starting...")

func _process(_dt):

	print("Peak: ", round_to_dec(analyzer.get_peak(), 3), "	Loudness: ", round_to_dec(analyzer.get_loudness(), 3))
	print("Bass: ", round_to_dec(analyzer.get_bass(), 3), "	Mid: ", round_to_dec(analyzer.get_mid(), 3), "	Treble: ", round_to_dec(analyzer.get_treble(), 3))
	print("Centroid: ", int(analyzer.get_centroid()), "Hz")
	RenderingServer.global_shader_parameter_set("current_peak", analyzer.get_peak())
	RenderingServer.global_shader_parameter_set("current_loudness", round_to_dec(analyzer.get_loudness(), 3))
