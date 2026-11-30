extends Node

@onready var analyzer = $AudioAnalyzer

func round_to_dec(num, digit):
	return round(num * pow(10.0, digit)) / pow(10.0, digit)

func _ready():
	print("Starting...")

func _process(_dt):
	print("Peak: ", round_to_dec(analyzer.get_peak(), 3), "	Loudness: ", round_to_dec(analyzer.get_loudness(), 3))
	
