class_name AudioStarter
extends Node3D


@onready var micAudioPlayer: Node = $AudioDude2
@onready var fileAudioPlayer: Node = $AudioDude
@onready var fileAudioStreamPlayer: AudioStreamPlayer = $AudioDude/AudioStreamPlayer
@onready var micAudioStreamPlayer: AudioStreamPlayer = $AudioDude2/AudioStreamPlayer

@onready var select_sound: Control = $UILayer/SelectSound
@onready var data_canvas: Control = $UILayer/DataCanvas


func _ready() -> void:
	select_sound.connect("start_pressed", start_playing);


func start_playing(is_mic : bool, path : String):
	data_canvas.visible = true;
	print("Started playing")
	select_sound.visible = false;
	if is_mic:
		micAudioPlayer.process_mode = Node.PROCESS_MODE_INHERIT;
		fileAudioPlayer.process_mode = Node.PROCESS_MODE_DISABLED;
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
			
		fileAudioPlayer.process_mode = Node.PROCESS_MODE_INHERIT;
		fileAudioStreamPlayer.play();
		micAudioPlayer.process_mode = Node.PROCESS_MODE_DISABLED;
