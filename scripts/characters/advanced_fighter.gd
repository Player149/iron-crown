extends "res://scripts/fighter.gd"
## Playtest implementation of the 2026-11-28/29 Notion concepts.
## Each hit is an AnimationPlayer method event; no real-time timers are used.
const CombatEffect = preload("res://scripts/components/advanced_effect.gd")
@export var archetype: String = "dual_blade"
@export var normal_power: float = 1.0
@export var normal_seconds: float = 0.65
@export var skill_cooldowns: Vector3 = Vector3(5, 14, 24)
@export var skill_costs: Vector3 = Vector3(12, 20, 28)
var action: String = ""
var action_data: Dictionary = {}
var action_hits: Dictionary = {}
var fired_events: Dictionary = {}
var action_facing: float = 0.0
var aim_point: Vector2
var combo: int = 0
var combo_left: float = 0.0
var chain: String = ""
var charge_key: String = ""
var charge_time: float = 0.0
var parry_stance: bool = false
var block_was_held: bool = false
var attack_was_held: bool = false
var parry_left: float = 0.0
var parry_cooldown: float = 0.0
var wing_cooldown: float = 0.0
var counter_left: float = 0.0
var buffs: Dictionary = {}
var hammer_in_flight: bool = false
var slam_charge: float = 0.0

func _ready() -> void:
	super._ready()
	class_name_text = definition.title
	if archetype == "dual_blade": block_reduction = 0.35
	if archetype == "four_arms": block_reduction = 0.40
	if archetype == "energy_knight": block_reduction = 0.64

func has_skill(key: String) -> bool:
	return key in ["e", "r"] or (key == "q" and definition.unlock_level == 21)

func can_start_cancel_action() -> bool:
	return (action.is_empty() or basic_swing) and super.can_start_cancel_action()

func can_guard() -> bool:
	return guard != null or archetype in ["sky_knight", "ultimate_hammer"]

func skill_name(key: String) -> String:
	var index := ["e", "r", "q"].find(key)
	return definition.skill_names[index] if index >= 0 and index < definition.skill_names.size() else ""

func held(key: String) -> bool:
	if key == "attack": return arena.touch_attack or (not arena.touch_mode and Input.is_action_pressed("attack"))
	return bool(arena.touch_skills.get(key, false)) or (not arena.touch_mode and Input.is_action_pressed(key))

func player_control() -> void:
	# Right click changes stance once; left click in that stance actively parries.
	var block_held: bool = arena.touch_block or Input.is_action_pressed("block")
	if archetype == "dual_blade" and block_held and not block_was_held and can_act():
		parry_stance = not parry_stance
		if not parry_stance and guard != null: guard.reset()
	block_was_held = block_held
	super.player_control()
	if guard != null and archetype == "dual_blade": guard.requested = parry_stance and action.is_empty() and charge_key.is_empty()
	if guard != null and (not action.is_empty() or not charge_key.is_empty()): guard.requested = false
	if archetype == "sky_knight" and block_held: wing_evade()
	if archetype == "ultimate_hammer": brace(block_held)
	apply_action_movement()
	attack_was_held = held("attack")

func ai_control(dt: float) -> void:
	if archetype == "dual_blade":
		parry_stance = parry_left > 0.0
		if guard != null and parry_stance: guard.requested = true
	super.ai_control(dt)
	apply_action_movement()

func apply_action_movement() -> void:
	if not charge_key.is_empty(): velocity *= 0.30
	if not action.is_empty():
		if basic_swing:
			action_facing = facing
		else:
			facing = action_facing
			velocity *= float(action_data.get("movement", 0.25))

func tick(dt: float) -> void:
	if not alive: return
	parry_left = maxf(0.0, parry_left - dt)
	parry_cooldown = maxf(0.0, parry_cooldown - dt)
	wing_cooldown = maxf(0.0, wing_cooldown - dt)
	counter_left = maxf(0.0, counter_left - dt)
	combo_left = maxf(0.0, combo_left - dt)
	if combo_left <= 0.0:
		combo = 0
		chain = ""
	for key in buffs.keys():
		buffs[key].left -= dt
		if buffs[key].left <= 0.0: remove_buff(key)
	if buffs.has("authority") and exhaustion_left <= 0.0 and not guard_busy() and attack_lock <= 0.0:
		stamina = minf(max_stamina, stamina + arena.balance.stamina_regen * 0.25 * dt)
	var before := position
	super.tick(dt)
	if is_queued_for_deletion(): return
	if not action.is_empty() and action_data.get("contact", false) and dash_left > 0.0:
		contact_path(before, position)
		if position.is_equal_approx(before): dash_left = 0.0
	if not charge_key.is_empty():
		if not can_act(): clear_basic_preparation()
		else:
			charge_time = minf(3.0, charge_time + dt)
			if (is_player and not held(charge_key)) or (not is_player and charge_time >= 1.2): release_charge()
	if parry_left <= 0.0 and archetype == "dual_blade" and guard != null: guard.perfect_left = 0.0
	queue_redraw()

func attack() -> void:
	if not can_act() or not arena.active(): return
	if archetype == "dual_blade" and parry_stance:
		if (not is_player or not attack_was_held): active_parry()
		return
	if archetype == "ultimate_hammer":
		if hammer_in_flight: return
		if charge_key.is_empty() and can_start_cancel_action() and cooldown.attack <= 0.0:
			charge_key = "attack"
			charge_time = 0.0
		return
	if not action.is_empty() or not charge_key.is_empty() or cooldown.attack > 0.0: return
	var power := normal_power
	var arc := rad_to_deg(attack_arc_radians())
	var reach := attack_reach()
	var count := 2 if archetype in ["dual_blade", "four_arms"] else 1
	if archetype == "greatsword" and blocking:
		guard.reset()
		chain = "thrust"
		power = 1.15
		arc = 35.0
		reach += 30.0
	elif archetype == "greatsword" and chain == "link":
		arc = 360.0
		power = 1.5
		chain = "spin"
	elif archetype == "greatsword" and chain == "overhead":
		power = 1.6
		chain = "rising"
	elif archetype == "greatsword": chain = "normal"
	if archetype == "double_axe" and combo == 2: arc = 360.0
	if archetype == "high_spearman" and counter_left > 0.0:
		if guard != null: guard.reset()
		power = 1.25
		arc = 150.0
		counter_left = 0.0
	var seconds := normal_seconds / attack_speed
	if not begin_action("basic", seconds, [seconds * 0.32, seconds * 0.66] if count == 2 else [seconds * 0.46], {"power": power, "arc": arc, "reach": reach, "stagger": definition.attack_stagger_power / count, "groggy": 1.0 / count}, arena.balance.attack_stamina_cost): return
	cooldown.attack = maxf(seconds, definition.attack_cooldown / attack_speed)
	combo = (combo + 1) % 3
	combo_left = 2.0

func active_parry() -> void:
	if parry_cooldown > 0.0 or not action.is_empty() or guard == null or not can_act(): return
	if not spend_stamina(10.0): return
	guard.reset()
	guard.phase = "hold"
	guard.requested = true
	guard.blocking = true
	guard.perfect_left = arena.balance.perfect_guard_window
	parry_left = arena.balance.perfect_guard_window
	parry_cooldown = 6.0
	attack_lock = 0.4
	arena.fx_ring(position, 48.0, Color("b6eeff"), 0.12)

func on_guarded_hit(source, perfect: bool) -> void:
	if archetype == "high_spearman": counter_left = 1.0
	if archetype == "dual_blade" and perfect and source is CrownFighter:
		source.add_groggy(arena.balance.groggy_threshold)

func wing_evade() -> void:
	if wing_cooldown > 0.0 or not can_start_cancel_action() or not charge_key.is_empty(): return
	if not spend_stamina(12.0): return
	wing_cooldown = 4.0
	dash_left = 0.16
	dash_velocity = -Vector2.from_angle(facing) * 620.0
	# Wing retreat has no attack or invulnerability.

func brace(enabled: bool) -> void:
	if enabled and action.is_empty() and charge_key.is_empty() and can_act():
		set_poise_modifier("brace", 25.0)
		velocity *= 0.30
		stamina = maxf(0.0, stamina - arena.balance.guard_drain_per_second * arena.SIMULATION_DT)
		if stamina <= 0.0: trigger_exhaustion()
	else: remove_poise_modifier("brace")

func dash(direction: Vector2 = Vector2.ZERO) -> void:
	if not action.is_empty() and not basic_swing: return
	super.dash(direction)
	if dash_left > 0.0:
		match archetype:
			"sky_knight": dash_velocity *= 1.3
			"four_arms", "ultimate_hammer": dash_velocity *= 0.8
			"energy_knight": dash_velocity *= 1.15

func skill(key: String) -> void:
	if not has_skill(key) or not can_act() or not arena.active() or cooldown[key] > 0.0 or dash_left > 0.0 or (not action.is_empty() and not basic_swing) or not charge_key.is_empty(): return
	var guarded := blocking
	if guard_busy():
		if archetype != "greatsword" or key != "e": return
		guard.reset()
	var slot := ["e", "r", "q"].find(key)
	var cost: float = skill_costs[slot]
	if stamina <= cost: return
	aim_point = target_point(360.0)
	var started := false
	match archetype:
		"dual_blade":
			if key == "e": started = begin_action("cross", 0.48, [0.20], {"power": 1.8, "reach": 125.0, "arc": 90.0, "cross": true}, cost)
			elif key == "r": started = begin_action("instinct", 0.25, [0.08], {}, cost)
		"greatsword":
			if key == "r":
				if not spend_stamina(cost): return
				cancel_basic_attack()
				charge_key = "r"
				charge_time = 0.0
				started = true
			elif key == "e":
				var follow := chain
				if guarded or follow == "thrust":
					started = begin_action("reentry", 0.95, [0.02, 0.32, 0.62], {"power": 1.8, "reach": 135.0, "arc": 70.0}, cost)
					chain = "link"
				elif follow in ["normal", "spin", "rising"]:
					started = begin_action("overhead", 0.85, [0.5], {"power": 1.9, "reach": 135.0, "arc": 65.0, "stagger": 55.0}, cost)
					chain = "overhead"
				else:
					started = begin_action("link", 1.0, [0.6], {"power": 1.7, "reach": 125.0, "arc": 160.0}, cost)
					chain = "link"
				combo_left = 2.5
		"high_spearman":
			if key == "e": started = begin_action("lunge", 0.55, [0.12], {"contact": true, "power": 1.0, "travel": 0.32, "speed": 760.0}, cost)
			elif key == "r": started = begin_action("pursuit", 0.9, [0.18, 0.68], {"contact": true, "power": 1.5, "travel": minf(0.45, position.distance_to(aim_point) / 800.0), "speed": 800.0, "slow": true}, cost)
		"double_axe":
			if key == "e": started = begin_action("bleeding_cut", 0.9, [0.42], {"power": 1.5, "reach": 125.0, "arc": 190.0, "bleed": true}, cost)
			elif key == "r": started = begin_action("battle_entry", 2.4, [0.02, 0.4, 1.05, 1.7, 2.35], {"power": 0.65, "reach": 120.0, "arc": 360.0, "movement": 0.6, "stagger": 15.0, "groggy": 0.25}, cost)
		"horn_shield":
			if key == "e": started = begin_action("horn_bash", 0.5, [0.12], {"contact": true, "power": 1.25, "travel": 0.20, "speed": 620.0, "push": 38.0, "limit": 1}, cost)
			elif key == "r": started = begin_action("iron_charge", 1.4, [0.35], {"contact": true, "power": 1.6, "travel": 1.0, "speed": 420.0, "push": 60.0, "poise": 25.0}, cost)
		"sky_knight":
			if key == "e": started = begin_action("flash", 0.4, [0.06], {"contact": true, "power": 1.4, "travel": 0.25, "speed": 1050.0}, cost)
			elif key == "r": started = begin_action("rain", 0.25, [0.15], {}, cost)
			elif key == "q": started = begin_action("judgment", 1.1, [0.8], {"power": 3.0, "reach": 145.0, "arc": 360.0, "stagger": 50.0, "movement": 0.0}, cost)
		"four_arms":
			if key == "e": started = begin_action("devour", 0.55, [0.26], {"power": 1.6, "reach": 100.0, "arc": 90.0, "leech": 0.35}, cost)
			elif key == "r": started = begin_action("might", 0.3, [0.1], {}, cost)
			elif key == "q": started = begin_action("rampage", 0.3, [0.1], {}, cost)
		"ultimate_hammer":
			if key == "e": started = begin_action("thunder_strike", 0.8, [0.4], {"power": 1.8, "reach": 140.0, "arc": 110.0, "stagger": 75.0}, cost)
			elif key == "r" and not hammer_in_flight: started = begin_action("hammer_throw", 0.5, [0.25], {}, cost)
			elif key == "q": started = begin_action("thunder_fall", 1.35, [1.0], {"power": 3.2, "reach": 180.0, "arc": 360.0, "stagger": 85.0, "movement": 0.0, "falloff": true}, cost)
		"energy_knight":
			if key == "e": started = begin_action("royal_slash", 0.35, [0.14], {"power": 1.5, "reach": 125.0, "arc": 110.0}, cost)
			elif key == "r": started = begin_action("protection", 0.3, [0.1], {}, cost)
			elif key == "q": started = begin_action("authority", 0.3, [0.1], {}, cost)
	if started:
		cooldown[key] = skill_cooldowns[slot]
		arena.float_text(position, skill_name(key), Color("c6eaff"))

func target_point(maximum: float) -> Vector2:
	var target = arena.nearest_target(self, maximum) if is_player else ai_target
	var point := position + Vector2.from_angle(facing) * maximum
	if is_player and not arena.touch_mode: point = get_global_mouse_position()
	elif is_instance_valid(target) and target.alive: point = target.position
	point = position + (point - position).limit_length(maximum)
	var bounds: Rect2 = arena.fighter_bounds(self).grow(-31.0)
	return point.clamp(bounds.position, bounds.end)

func begin_action(name_: String, seconds: float, times: Array, data: Dictionary, cost: float = 0.0) -> bool:
	if (not action.is_empty() and not basic_swing) or not can_start_cancel_action() or not arena.active(): return false
	if cost > 0.0 and not spend_stamina(cost): return false
	cancel_basic_attack()
	action = name_
	action_data = data.duplicate(true)
	action_hits.clear()
	fired_events.clear()
	action_facing = facing
	attack_lock = seconds
	basic_swing = name_ in ["basic", "charged_slam"]
	swing_active = basic_swing
	swing_hit_committed = false
	if basic_swing: velocity = Vector2.ZERO
	if guard != null: guard.reset()
	set_poise_modifier("advanced_action", float(data.get("poise", 0.0)), seconds)
	var animation := Animation.new()
	animation.length = seconds
	var track := animation.add_track(Animation.TYPE_METHOD)
	animation.track_set_path(track, NodePath("."))
	for index in times.size(): animation.track_insert_key(track, times[index], {"method": &"action_event", "args": [name_, index]})
	animation.track_insert_key(track, seconds - 0.001, {"method": &"finish_action", "args": [name_]})
	var motion := animation.add_track(Animation.TYPE_VALUE)
	animation.track_set_path(motion, NodePath("Visual/WeaponPivot1:rotation"))
	animation.track_insert_key(motion, 0.0, -0.6)
	animation.track_insert_key(motion, seconds * 0.55, TAU if data.get("arc", 0.0) >= 360.0 else 1.5)
	animation.track_insert_key(motion, seconds, 0.0)
	var library = $AnimationPlayer.get_animation_library("")
	$AnimationPlayer.stop()
	if library.has_animation("advanced_action"): library.remove_animation("advanced_action")
	library.add_animation("advanced_action", animation)
	$AnimationPlayer.play("advanced_action")
	arena.sound("swing" if name_ == "basic" else "skill", self)
	if name_ in ["judgment", "thunder_fall"]: arena.fx_ring(aim_point, float(data.reach), Color("ffab65"), times[0])
	return true

func action_event(expected: String, index: int) -> void:
	if arena.queue_combat_event(action_event.bind(expected, index)): return
	if action != expected or fired_events.has(index) or not can_act() or not arena.active() or is_queued_for_deletion(): return
	fired_events[index] = true
	if basic_swing and (action != "charged_slam" or index == 1): swing_hit_committed = true
	match action:
		"instinct":
			gain_shield(0.10, 3.0)
			add_buff("instinct", 3.0, {"speed": 1.2, "attack_speed": 1.3})
		"might": add_buff("might", 5.0, {"damage": 1.2}, 20.0)
		"rampage":
			add_buff("rampage", 6.0, {"speed": 1.15, "attack_speed": 1.25})
			hp = minf(max_hp, hp + max_hp * 0.10)
		"protection":
			gain_shield(0.15, 5.0)
			add_buff("protection", 5.0, {"speed": 1.15})
		"authority": add_buff("authority", 6.0, {"damage": 1.2, "attack_speed": 1.2})
		"rain": spawn_effect("rain", aim_point)
		"hammer_throw":
			hammer_in_flight = true
			spawn_effect("hammer", position)
		"judgment", "thunder_fall":
			position = aim_point
			hit_sector(action_data)
		"lunge", "pursuit", "horn_bash", "iron_charge", "flash":
			if index == 0:
				dash_left = action_data.travel
				dash_velocity = Vector2.from_angle(action_facing) * action_data.speed
				contact_path(position, position)
			elif action == "pursuit":
				dash_left = 0.12
				dash_velocity = -Vector2.from_angle(action_facing) * 420.0
				action_data.contact = false
		"reentry":
			if index < 2:
				dash_left = 0.18
				dash_velocity = Vector2.from_angle(action_facing) * (-350.0 if index == 0 else 650.0)
			else: hit_sector(action_data)
		"battle_entry":
			if index == 0:
				dash_left = 0.30
				dash_velocity = Vector2.from_angle(action_facing) * 750.0
			else: hit_sector(action_data)
		"charged_slam":
			if index == 0 and slam_charge >= 0.15:
				dash_left = 0.25
				dash_velocity = Vector2.from_angle(action_facing) * lerpf(200.0, 850.0, slam_charge)
			elif index == 1: hit_sector(action_data)
		_: hit_sector(action_data)

func finish_action(expected: String) -> void:
	if arena.queue_combat_event(finish_action.bind(expected)): return
	if action != expected: return
	action = ""
	action_data.clear()
	action_hits.clear()
	attack_lock = 0.0
	basic_swing = false
	swing_active = false
	dash_left = 0.0
	remove_poise_modifier("advanced_action")
	reset_weapon_pose()

func hit_sector(data: Dictionary) -> void:
	var reach: float = data.get("reach", attack_reach())
	var arc: float = deg_to_rad(data.get("arc", 90.0))
	var count := 0
	arena.fx_ring(position + Vector2.from_angle(action_facing) * (0.0 if arc >= TAU else reach * 0.45), reach * 0.6, attack_color(), 0.2)
	for target in arena.targets(self):
		var offset: Vector2 = target.position - position
		if offset.length() > reach + target.radius: continue
		if arc < TAU and absf(angle_difference(action_facing, offset.angle())) > arc * 0.5: continue
		if data.get("cross", false):
			var local := offset.rotated(-action_facing)
			if minf(absf(local.y - (local.x - 60.0)), absf(local.y + (local.x - 60.0))) > target.radius + 16.0: continue
		hit_target(target, data)
		count += 1
		if not can_act() or is_queued_for_deletion() or (data.get("limit", 0) > 0 and count >= data.limit): break

func hit_target(target, data: Dictionary) -> void:
	var factor: float = data.get("power", 1.0)
	if action in ["basic", "charged_slam"] and randf() < crit: factor *= arena.balance.crit_damage_multiplier
	if data.get("falloff", false) and position.distance_to(target.position) > float(data.reach) * 0.5: factor *= 0.6
	var hit_power: float = data.get("stagger", definition.attack_stagger_power)
	if data.get("falloff", false) and position.distance_to(target.position) > float(data.reach) * 0.5: hit_power *= 0.6
	# Per-hit groggy scales down for multi-hit attacks, without changing global balance.
	var actual: float = arena.deal_damage(target, damage * factor * (1.0 if action == "basic" or action == "charged_slam" else skill_power), self, Vector2.ZERO, hit_power, definition.attack_stagger_duration, float(data.get("groggy", 1.0)))
	if actual <= 0.0 or not is_instance_valid(target): return
	if target is CrownFighter:
		if data.get("slow", false): target.apply_slow(1.5, 0.5)
		if data.has("leech"): hp = minf(max_hp, hp + actual * float(data.leech))
	if data.get("bleed", false) and target.alive:
		var effect = spawn_effect("bleed", target.position)
		effect.victim = target
		# Refresh a single wound from this attacker instead of stacking it.
		for other in arena.get_node("Projectiles").get_children():
			if other != effect and other.get_script() == CombatEffect and other.kind == "bleed" and other.source == self and other.victim == target: other.queue_free()
	if target.alive and data.get("push", 0.0) > 0.0:
		target.position += Vector2.from_angle(action_facing) * float(data.push)
		var bounds: Rect2 = arena.fighter_bounds(target).grow(-31.0)
		target.position = target.position.clamp(bounds.position, bounds.end)

func contact_path(start: Vector2, finish: Vector2) -> void:
	var tip := Vector2.from_angle(action_facing) * (80.0 if archetype == "high_spearman" else 18.0)
	var step := finish - start
	for target in arena.targets(self):
		if action_hits.has(target.get_instance_id()): continue
		var t := clampf((target.position - start - tip).dot(step) / maxf(1.0, step.length_squared()), 0.0, 1.0)
		if target.position.distance_to(start + tip + step * t) > target.radius + 22.0: continue
		action_hits[target.get_instance_id()] = true
		hit_target(target, action_data)
		if not can_act() or is_queued_for_deletion(): break
		if action_data.get("limit", 0) > 0 and action_hits.size() >= action_data.limit:
			dash_left = 0.0
			break

func release_charge() -> void:
	if charge_key.is_empty() or dash_left > 0.0: return
	var key := charge_key
	var ratio := clampf(charge_time / 3.0, 0.0, 1.0)
	clear_basic_preparation()
	if key == "r":
		var stage := mini(2, int(ratio * 3.0))
		begin_action("finisher", 0.85, [0.35], {"power": lerpf(1.8, 3.2, ratio), "reach": 115.0 + stage * 40.0, "arc": 140.0 + stage * 30.0, "stagger": 65.0})
	else:
		slam_charge = ratio
		if begin_action("charged_slam", 0.85, [0.05, 0.36], {"power": lerpf(1.3, 2.8, ratio), "reach": lerpf(85.0, 165.0, ratio), "arc": 360.0 if ratio >= 0.15 else 110.0, "stagger": lerpf(40.0, 75.0, ratio)}, arena.balance.attack_stamina_cost): cooldown.attack = 0.95 / attack_speed

func cancel_basic_attack(preserve_preparation: bool = false) -> void:
	if basic_swing:
		action = ""
		action_data.clear()
		action_hits.clear()
		fired_events.clear()
		remove_poise_modifier("advanced_action")
	super.cancel_basic_attack(preserve_preparation)

func clear_basic_preparation() -> void:
	charge_key = ""
	charge_time = 0.0
	remove_poise_modifier("brace")

func cancel_special_action() -> void:
	action = ""
	action_data.clear()
	action_hits.clear()
	fired_events.clear()
	combo = 0
	combo_left = 0.0
	chain = ""
	parry_stance = false
	parry_left = 0.0
	remove_poise_modifier("advanced_action")

func clear_match_action() -> void:
	clear_basic_preparation()
	cancel_special_action()
	for key in buffs.keys(): remove_buff(key)
	hammer_in_flight = false
	temporary_shield = 0.0
	shield_left = 0.0
	slow_left = 0.0
	slow_multiplier = 1.0

func add_buff(key: String, seconds: float, multipliers: Dictionary, poise: float = 0.0) -> void:
	remove_buff(key)
	for stat in multipliers: set(stat, get(stat) * multipliers[stat])
	buffs[key] = {"left": seconds, "multipliers": multipliers}
	set_poise_modifier(key, poise, seconds)

func remove_buff(key: String) -> void:
	if not buffs.has(key): return
	for stat in buffs[key].multipliers: set(stat, get(stat) / buffs[key].multipliers[stat])
	buffs.erase(key)
	remove_poise_modifier(key)

func incoming_damage_multiplier(direction_to_hit: Vector2) -> float:
	var multiplier := 0.8 if buffs.has("rampage") else 1.0
	if archetype == "horn_shield" and not direction_to_hit.is_zero_approx() and absf(angle_difference(facing, direction_to_hit.angle())) <= PI / 3.0: multiplier *= 0.75
	return multiplier

func heal_from_hit(actual_damage: float, target) -> void:
	if target is CrownFighter:
		var extra := 0.10 if buffs.has("might") else 0.0
		hp = minf(max_hp, hp + actual_damage * (lifesteal + extra))

func spawn_effect(kind: String, point: Vector2):
	var effect = CombatEffect.new()
	effect.source = self
	effect.arena = arena
	effect.kind = kind
	effect.position = point
	effect.direction = Vector2.from_angle(action_facing)
	effect.power = damage * skill_power
	arena.get_node("Projectiles").add_child(effect)
	return effect

func ai_preferred_distance(reach: float) -> float:
	return reach - 28.0 if archetype == "high_spearman" else reach * 0.65

func ai_use_class_skill(distance: float, reach: float, retreating: bool, target_ready: bool) -> bool:
	if not action.is_empty() or not charge_key.is_empty(): return true
	if retreating:
		if archetype in ["dual_blade", "energy_knight"] and cooldown.r <= 0.0: skill("r")
		elif archetype == "sky_knight": wing_evade()
		return not action.is_empty()
	if not target_ready and archetype != "horn_shield": return false
	for key in ["q", "r", "e"]:
		if not has_skill(key) or cooldown[key] > 0.0: continue
		var range_ := 300.0 if key != "e" or archetype in ["high_spearman", "horn_shield", "sky_knight"] else reach + 10.0
		if distance > range_: continue
		if archetype == "greatsword" and key == "e" and chain.is_empty() and cooldown.attack <= 0.0: continue
		skill(key)
		if not action.is_empty() or not charge_key.is_empty(): return true
	return false

func ai_defend(threat: float, escape: Vector2, dt: float) -> bool:
	if (not action.is_empty() and not basic_swing) or not charge_key.is_empty(): return false
	if archetype == "dual_blade" and threat <= arena.balance.perfect_guard_window and action.is_empty() and parry_cooldown <= 0.0:
		parry_stance = true
		active_parry()
		return parry_left > 0.0
	return super.ai_defend(threat, escape, dt)

func ai_threat_time(target: CrownFighter) -> float:
	if not action.is_empty() and action_data.has("power") and position.distance_to(target.position) < float(action_data.get("reach", 130.0)) + target.radius:
		return minf(0.2, attack_lock)
	return super.ai_threat_time(target)

func update_visual() -> void:
	super.update_visual()
	if not charge_key.is_empty() and archetype == "ultimate_hammer":
		$Visual/WeaponPivot1.rotation = charge_time * TAU * 1.5
	if not action.is_empty() and action == "basic" and archetype in ["dual_blade", "four_arms"]:
		$Visual/WeaponPivot1.scale.x = -1.0 if fired_events.has(0) else 1.0
	else: $Visual/WeaponPivot1.scale.x = 1.0
	if archetype == "ultimate_hammer": $Visual/WeaponPivot1.visible = not hammer_in_flight

func _draw() -> void:
	super._draw()
	if not alive: return
	if temporary_shield > 0.0: draw_arc(Vector2.ZERO, 43.0, 0.0, TAU, 32, Color("85e7ff"), 3.0)
	if not charge_key.is_empty():
		draw_arc(Vector2.ZERO, 48.0 + mini(2, int(charge_time)) * 12.0, 0.0, TAU * charge_time / 3.0, 40, Color("ffd479"), 4.0)
	if parry_stance: draw_arc(Vector2.ZERO, 47.0, facing - 0.7, facing + 0.7, 16, Color("a7f3ff"), 3.0)
	if action == "cross":
		var front := Vector2.from_angle(action_facing)
		var side := front.orthogonal()
		for sign_ in [-1.0, 1.0]: draw_line(front * 20.0 + side * 40.0 * sign_, front * 100.0 - side * 40.0 * sign_, Color("b4f4ff"), 5.0)
