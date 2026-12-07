class_name AudioStarter
extends Node3D



@onready var audioPlayer: Node = $Audio
@onready var fileAudioStreamPlayer: AudioStreamPlayer = $Audio/MusicAudioStreamPlayer
@onready var micAudioStreamPlayer: AudioStreamPlayer = $Audio/MicAudioStreamPlayer
@onready var audioAnalyzer: AudioAnalyzer = $Audio/AudioAnalyzer

@onready var select_sound: Control = $UILayer/SelectSound
@onready var data_canvas: Control = $UILayer/DataPanel


func _ready() -> void:
	select_sound.connect("start_pressed", start_playing);


func start_playing(is_mic : bool, path : String):
	data_canvas.visible = true;
	print("Started playing")
	select_sound.visible = false;
	audioPlayer.process_mode = Node.PROCESS_MODE_INHERIT;
	if is_mic:
		
		audioAnalyzer.bus_name = "Record"
		audioAnalyzer.window_size = 1024
		audioAnalyzer.db_floor = -30
		micAudioStreamPlayer.play()
		return
	else:
		var extension = path.get_extension().to_lower()
		
		if extension == "mp3":
			fileAudioStreamPlayer.stream = AudioStreamMP3.load_from_file(path)
			fileAudioStreamPlayer.stream.loop = true;
		elif extension == "wav":
			fileAudioStreamPlayer.stream = AudioStreamWAV.load_from_file(path)
			fileAudioStreamPlayer.stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
			fileAudioStreamPlayer.stream.loop_begin = 0
			fileAudioStreamPlayer.stream.loop_end = fileAudioStreamPlayer.stream.get_length()*fileAudioStreamPlayer.stream.mix_rate
		elif extension == "ogg":
			fileAudioStreamPlayer.stream = AudioStreamOggVorbis.load_from_file(path)
			fileAudioStreamPlayer.stream.loop = true;		
			
		audioAnalyzer.bus_name = "Music"
		audioAnalyzer.window_size = 1024
		audioAnalyzer.db_floor = -60
		fileAudioStreamPlayer.play()
