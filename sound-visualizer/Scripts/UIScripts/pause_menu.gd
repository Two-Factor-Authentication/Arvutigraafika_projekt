extends Control

@onready var menu_button: Button = $Panel/VBoxContainer/MenuButton
@onready var resume_button: Button = $Panel/VBoxContainer/ResumeButton
@onready var panel: Panel = $Panel

var is_paused: bool = false

func _input(event: InputEvent) -> void:
	if event.is_action_pressed("menu"):
		pause_unpause()
	

func _on_resume_button_pressed() -> void:
	pause_unpause()


func _on_menu_button_pressed() -> void:
	pause_unpause()
	get_tree().reload_current_scene()

func pause_unpause():
	if is_paused:
		panel.hide()
		get_tree().paused = false
	else:
		panel.show()
		get_tree().paused = true

	is_paused = !is_paused
