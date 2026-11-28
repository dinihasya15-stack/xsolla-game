extends Node2D


func _ready() -> void:
	print("Game started")


func _process(_delta: float) -> void:
	if Input.is_action_just_pressed("ui_cancel"):
		get_tree().quit()
