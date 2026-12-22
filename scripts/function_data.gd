class_name FunctionData
extends Resource

## Область определения по умолчанию: [-10; 10].
const DEFAULT_DOMAIN := Vector2(-10.0, 10.0)

## Формула функции, например "k * x + b".
@export var formula: String = ""

## Цвет графика функции.
@export var color: Color = Color.WHITE

## Левая граница области определения по x (включительно).
## [br] В режиме цепочки (LevelData.chain_domains) не используется:
## левая граница вычисляется как правая граница предыдущей функции.
@export var domain_left: float = 0.0

## Правая граница области определения по x (включительно).
@export var domain_right: float = 0.0
