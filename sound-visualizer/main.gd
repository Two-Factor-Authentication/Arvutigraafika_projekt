extends Node

@onready var analyzer = $AudioAnalyzer

func _ready():
	print("peak from C++: ", analyzer.get_peak())

func _process(_dt):
	print("Frames Waiting: ", analyzer.get_peak())	
