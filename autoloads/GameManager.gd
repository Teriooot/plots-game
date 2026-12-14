extends Node

var current_level: LevelData = null
var unlocked_levels: int = 1

func start_level(path: String) -> void:
	current_level = load(path)
	get_tree().change_scene_to_file("res://scenes/Level.tscn")
