class_name LevelData
extends Resource

@export var level_name: String = "Уровень 1"
@export_multiline var task_text: String = "Проведите график к цели, не задев стены"

# Стены лабиринта. Каждая стена - это массив точек (полигон)
@export var walls: Array[PackedVector2Array] = [] 

# Финишная зона (например, прямоугольник)
@export var target_zone: Rect2 = Rect2(5, 5, 2, 2)

# Диапазон значений для ползунков параметров
@export var param_range: Vector2 = Vector2(-10, 10)
