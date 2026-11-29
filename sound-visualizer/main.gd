extends Node

@onready var analyzer = $AudioAnalyzer

func _ready():
	print("peak from C++: ", analyzer.get_peak())

func _process(_dt):
	RenderingServer.global_shader_parameter_set("current_peak", analyzer.get_peak())
	print("Frames Waiting: ", analyzer.get_peak())	
