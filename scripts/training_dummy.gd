extends "res://scripts/fighter.gd"
## Stationary target: damage, stagger and groggy use the real combat pipeline.
var home: Vector2

func _ready() -> void:
	super._ready()
	home = position
	display_name = "연습 더미"
	armor = 0.0
	$Visual/Body.hide()
	$Visual/WeaponPivot1.hide()
	update_visual()

func ai_control(_dt: float) -> void:
	pass

func tick(dt: float) -> void:
	super.tick(dt)
	position = home

func update_visual() -> void:
	super.update_visual()
	$NameLabel.text = "연습 더미 · HP ∞"
	$Health.value = 100

func _draw() -> void:
	draw_circle(Vector2(0, 20), 31, Color(0, 0, 0, 0.25))
	draw_line(Vector2(0, -25), Vector2(0, 27), Color("886344"), 12)
	draw_line(Vector2(-32, 0), Vector2(32, 0), Color("b78b55"), 12)
	draw_circle(Vector2.ZERO, 25, Color("d7bb86"))
	draw_arc(Vector2.ZERO, 18, 0, TAU, 40, Color("a84c40"), 5)
	draw_circle(Vector2.ZERO, 7, Color("a84c40"))
