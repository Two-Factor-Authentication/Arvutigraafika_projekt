extends Control


@onready var choose_button: Button = $VBoxContainer/ChooseButton
@onready var file_label: Label = $VBoxContainer/FileLabel
@onready var mic_toggle: CheckButton = $VBoxContainer/MicToggle
@onready var default_toggle: CheckButton = $VBoxContainer/DefaultToggle
@onready var start_button: Button = $VBoxContainer/Button
@onready var file_dialog: FileDialog = $FileDialog

const DEFAULT_SONG = "res://Audio/fixed.ogg";


var can_start : bool = false;
var file_chosen : bool = false;
var file_path : String;
var use_mic : bool = false;
var use_default : bool = false;
signal start_pressed(use_mic: bool, path: String)

func _ready() -> void:
	default_toggle.button_pressed = true;
	default_toggle.emit_signal("pressed");

# Called every frame. 'delta' is the elapsed time since the previous frame.
func _process(delta: float) -> void:
	if file_chosen or use_mic or use_default:
		can_start = true
	else:
		can_start = false
	start_button.disabled = !can_start;
	


func _on_mic_toggle_toggled(toggled_on: bool) -> void:
	use_mic = toggled_on;

func _on_file_dialog_file_selected(path: String) -> void:

	var extension = path.get_extension().to_lower()
	if extension not in ["mp3", "wav", "ogg"]:
		file_chosen = false;
		file_path = "";
		file_label.text = "Please select an MP3, WAV, or OGG file."
		return
	file_chosen = true;
	file_path = path;
	file_label.text = "File name: " + path


func _on_choose_button_pressed() -> void:
	file_dialog.popup_centered()


func _on_button_pressed() -> void:
	print("Start button pressed")
	if (use_default):
		file_path = DEFAULT_SONG
	start_pressed.emit(use_mic, file_path)


func _on_default_toggle_toggled(toggled_on: bool) -> void:
	use_default = toggled_on;
