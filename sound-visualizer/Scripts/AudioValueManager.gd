extends Node

var loudness: float = 0.0
var peak: float = 0.0
var bass: float = 0.0
var mid: float = 0.0
var treble: float = 0.0
var centroid: int = 0

func update_audio_values(new_loudness: float, new_peak: float, new_bass: float,
new_mid: float, new_treble: float, new_centroid: int) -> void:
	loudness = new_loudness
	peak = new_peak
	bass = new_bass
	mid = new_mid
	treble = new_treble
	centroid = new_centroid

	update_shader_parameters()


func update_shader_parameters() -> void:
	RenderingServer.global_shader_parameter_set("current_loudness", loudness)
	RenderingServer.global_shader_parameter_set("current_peak", peak)
	RenderingServer.global_shader_parameter_set("current_bass", bass)
	RenderingServer.global_shader_parameter_set("current_mid", mid)
	RenderingServer.global_shader_parameter_set("current_treble", treble)
	RenderingServer.global_shader_parameter_set("current_centroid", centroid)
