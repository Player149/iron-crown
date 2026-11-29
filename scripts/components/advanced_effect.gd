extends Node2D
## Detached casts share the fixed combat clock and are cleared with projectiles.
var source
var arena
var kind: String = "rain"
var victim
var direction := Vector2.RIGHT
var power: float = 0.0
var age: float = 0.0
var pulses: int = 0
var hit: Dictionary = {}
var returning: bool = false

func tick(dt: float) -> void:
	if not is_instance_valid(source) or not source.alive:
		finish()
		return
	age += dt
	match kind:
		"rain":
			while pulses < 4 and age >= 0.3 * (pulses + 1):
				pulses += 1
				arena.fx_ring(position, 110.0, Color("f6e9ad"), 0.25)
				for target in arena.targets(source):
					if position.distance_to(target.position) <= 110.0 + target.radius: arena.deal_damage(target, power * 0.45, source, position - target.position, 12.0, 0.12, 0.25)
			if pulses >= 4: finish()
		"bleed":
			if not is_instance_valid(victim) or not victim.alive or not arena.valid_target(source, victim):
				finish()
				return
			position = victim.position
			while pulses < 3 and age >= pulses + 1.0:
				pulses += 1
				arena.deal_damage(victim, power * 0.15, source, Vector2.ZERO, 0.0, 0.0, 0.0)
			if pulses >= 3: finish()
		"hammer":
			var before := position
			if not returning and (age >= 0.55 or not arena.fighter_bounds(source).grow(-32.0).has_point(position)):
				returning = true
				hit.clear()
			if returning: direction = position.direction_to(source.position)
			position += direction * 560.0 * dt
			var step := position - before
			for target in arena.targets(source):
				if hit.has(target.get_instance_id()): continue
				var t := clampf((target.position - before).dot(step) / maxf(1.0, step.length_squared()), 0.0, 1.0)
				if target.position.distance_to(before + step * t) > target.radius + 22.0: continue
				hit[target.get_instance_id()] = true
				arena.deal_damage(target, power * (0.7 if returning else 1.0), source, -direction, 30.0, 0.2, 0.5)
			if (returning and position.distance_to(source.position) < 35.0) or age > 2.5: finish()
	queue_redraw()

func finish() -> void:
	if kind == "hammer" and is_instance_valid(source) and source.has_method("has_skill"): source.hammer_in_flight = false
	queue_free()

func _exit_tree() -> void:
	if kind == "hammer" and is_instance_valid(source) and source.has_method("has_skill"): source.hammer_in_flight = false

func _draw() -> void:
	if kind == "rain":
		draw_arc(Vector2.ZERO, 110.0, 0.0, TAU, 36, Color(1.0, 0.9, 0.6, 0.5), 2.0)
		for i in 4:
			var point := Vector2.from_angle(i * PI / 2.0) * 48.0
			draw_line(point + Vector2(0, -42), point + Vector2(0, 14), Color("fff3b0"), 4.0)
	elif kind == "hammer":
		draw_line(-direction * 24.0, direction * 10.0, Color("c0a383"), 7.0)
		draw_circle(direction * 10.0, 19.0, Color("93c5ee"))
