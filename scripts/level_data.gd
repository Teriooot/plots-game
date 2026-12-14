class_name LevelData
extends Resource

@export var level_name: String = "Уровень 1"
@export_multiline var task_text: String = "Проведите график к цели, не задев стены"
@export var start_x_range: Vector2 = Vector2(-10, 10) # Ограничения по X для отрисовки

# Стены лабиринта. Каждая стена - это массив точек (полигон)
@export var walls: Array[PackedVector2Array] = [] 

# Финишная зона (например, прямоугольник)
@export var target_zone: Rect2 = Rect2(5, 5, 2, 2)

# Доступные параметры для этого уровня (например, только "k")
@export var available_params: Array[String] = ["k", "b"]
