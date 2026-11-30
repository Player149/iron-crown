extends Node

var checks := 0
var failures := 0
var game

func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(message)

func near(actual: float, expected: float, message: String) -> void:
	check(absf(actual - expected) < 0.02, message + " (%s / %s)" % [actual, expected])

func _ready() -> void:
	call_deferred("run")

func ready_actor(id: String, human: bool = true):
	var d = CrownCatalog.ROSTER.find(id)
	var actor = d.evolution_scene.instantiate()
	actor.arena = game
	actor.definition = d
	actor.is_player = human
	game.get_node("Actors").add_child(actor)
	actor.level = d.unlock_level
	actor.position = Vector2(1000, 1000)
	actor.facing = 0.0
	actor.crit = 0.0
	game.fighters.append(actor)
	return actor

func reset_action(actor) -> void:
	actor.clear_match_action()
	actor.interrupt_actions()
	actor.reset_hitstun()
	actor.reset_groggy()
	actor.stamina = actor.max_stamina
	actor.exhaustion_left = 0.0
	actor.invuln = 0.0
	actor.facing = 0.0
	for key in actor.cooldown: actor.cooldown[key] = 0.0

func advance(actor, seconds: float) -> void:
	actor.advance_combat_animations(seconds)

func run() -> void:
	get_tree().root.get_node("Meta").muted = true
	get_tree().root.get_node("Meta").equipped = []
	game = load("res://scenes/main.tscn").instantiate()
	get_tree().root.add_child(game)
	game.set_physics_process(false)
	game.start_game()
	check(CrownCatalog.ROSTER.characters.size() == 14, "One base plus 4/5/4 classes")
	check(CrownCatalog.EVOLUTIONS[13].size() == 5 and CrownCatalog.EVOLUTIONS[21].size() == 4, "Exactly five second and four third evolutions")
	var expected = {
		"swordsman": ["dual_blade", "greatsword"], "spearman": ["high_spearman", "horn_shield"],
		"hammerman": ["greatsword", "double_axe"], "shieldbearer": ["horn_shield"],
		"dual_blade": ["sky_knight", "four_arms"], "greatsword": ["ultimate_hammer", "energy_knight"],
		"high_spearman": ["sky_knight"], "double_axe": ["four_arms", "ultimate_hammer"], "horn_shield": ["energy_knight"]
	}
	# Traverse every edge, preserving earned stats, scores and arena references.
	for parent in expected:
		for child in expected[parent]:
			var actor = ready_actor(parent)
			actor.evolutions = [parent]
			actor.level = CrownCatalog.ROSTER.find(child).unlock_level
			actor.xp = 12.5
			actor.kills = 4
			actor.iron_score = 1234
			actor.stat_points = 7
			actor.stat_allocations.damage = 3
			actor.damage *= pow(1.04, 3)
			actor.stamina = 42.0
			game.player = actor
			var options = CrownCatalog.options_for(actor, actor.level).map(func(row): return row[0])
			check(options == expected[parent], parent + " exact branch candidates")
			var evolved = CrownCatalog.evolve(actor, [child])
			check(evolved != actor and game.player == evolved and game.fighters.has(evolved), child + " scene and references replaced")
			check(evolved.definition.id == child and evolved.archetype == child, child + " correct behavior")
			check(evolved.xp == 12.5 and evolved.stat_points == 7 and evolved.stat_allocations.damage == 3 and evolved.kills == 4 and evolved.iron_score == 1234, child + " progression preserved")
			near(evolved.stamina, 42.0, child + " stamina preserved")
			near(evolved.damage, 18.0 * pow(1.04, 3) * evolved.definition.multipliers.get("damage", 1.0), child + " class attack does not stack across parents")
			check(evolved.abilities.is_empty() and evolved.has_skill("e") and evolved.has_skill("r"), child + " dedicated skill set replaces inherited skills")
			check(evolved.has_skill("q") == (evolved.definition.unlock_level == 21), child + " Q tier gate")
			check(CrownCatalog.evolve(evolved, [child]) == evolved, "Repeated evolution rejected")
	game.start_game()
	var starter = game.player
	check(CrownCatalog.evolve(starter, ["swordsman"]) == starter, "Cannot evolve before required level")
	starter.level = 25
	check(CrownCatalog.evolve(starter, ["sky_knight"]) == starter, "Cannot skip parents")
	# A single XP award crosses all gates before any choice is made.
	game.start_game()
	game.add_xp(game.player, 100000.0)
	check(game.player.level == 25 and game.choice_open, "Bulk XP opens first evolution")
	game.ui.select_evolution(["swordsman"])
	check(game.ui.offered_evolutions.map(func(row): return row[0]) == ["dual_blade", "greatsword"], "Deferred Lv13 uses chosen parent")
	game.ui.select_evolution(["greatsword"])
	check(game.ui.offered_evolutions.map(func(row): return row[0]) == ["ultimate_hammer", "energy_knight"], "Deferred Lv21 uses chosen parent")
	game.player.alive = false
	game.ui.select_evolution(["energy_knight"])
	check(game.choice_open and game.player.definition.id == "greatsword", "Death cannot consume a pending evolution")
	game.player.alive = true
	game.ui.show_game()
	check(game.ui.evolution_panel.visible, "Returning to play restores pending evolution overlay")
	game.ui.select_evolution(["energy_knight"])
	check(game.player.evolutions == ["swordsman", "greatsword", "energy_knight"] and not game.choice_open, "Bulk XP completes all three choices")
	game.start_game()
	var bot = game.fighters[1]
	var slot = bot.match_slot
	game.add_xp(bot, 100000.0)
	bot = game.fighters.filter(func(f): return f.match_slot == slot)[0]
	check(bot.level == 25 and bot.evolutions.size() == 3 and bot.definition.unlock_level == 21, "AI follows same level-up evolution gates")
	# All authored class scenes can execute every slot and finish without stale locks.
	game.start_duel()
	game.mode = "duel"
	for fighter in game.fighters: fighter.position = Vector2(2000, 2000)
	for level in [13, 21]:
		for row in CrownCatalog.EVOLUTIONS[level]:
			var actor = ready_actor(row[0])
			for key in ["e", "r", "q"]:
				if not actor.has_skill(key): continue
				reset_action(actor)
				actor.skill(key)
				check(not actor.action.is_empty() or not actor.charge_key.is_empty(), row[0] + " starts " + key)
				if not actor.charge_key.is_empty():
					actor.charge_time = 3.0
					actor.release_charge()
				advance(actor, 3.0)
				check(actor.action.is_empty(), row[0] + " finishes " + key)
				for effect in game.get_node("Projectiles").get_children():
					if not effect.is_queued_for_deletion(): effect.tick(3.0)
			reset_action(actor)
			actor.attack()
			if not actor.charge_key.is_empty(): actor.release_charge()
			check(not actor.action.is_empty(), row[0] + " starts basic attack")
			actor.apply_hitstun(200.0, 0.3)
			check(actor.action.is_empty(), row[0] + " hitstun cancels pending hits")
			actor.alive = false
			actor.hide()
	# Controlled combat target, outside automatic simulation.
	var target = game.duel_enemy
	target.position = Vector2(1070, 1000)
	target.max_hp = 5000.0
	target.hp = 5000.0
	target.armor = 0.0
	target.invuln = 0.0
	target.reset_guard()
	target.set_effective_poise("test", 999)
	var dual = ready_actor("dual_blade")
	dual.attack()
	advance(dual, 0.22)
	near(target.hp, 5000.0 - dual.damage * 0.55, "Twin basic first hit")
	advance(dual, 0.22)
	near(target.hp, 5000.0 - dual.damage * 1.10, "Twin basic second hit")
	near(target.groggy, game.balance.groggy_hit, "Twin attack groggy equals one input")
	dual.action_event("basic", 1)
	near(target.hp, 5000.0 - dual.damage * 1.10, "Repeated animation event is consumed")
	reset_action(dual)
	dual.parry_stance = true
	dual.active_parry()
	target.reset_groggy()
	game.deal_damage(dual, 10.0, target)
	check(target.groggy_left > 0.0, "Active twin parry fully staggers attacker")
	check(dual.parry_cooldown > 0.0, "Active parry uses separate six second cooldown")
	reset_action(dual)
	dual.skill("r")
	advance(dual, 0.3)
	near(dual.temporary_shield, dual.max_hp * 0.1, "Instinct grants shield")
	near(dual.attack_speed, 1.3, "Instinct increases attack speed")
	var base_hp: float = dual.hp
	game.deal_damage(dual, 2.0, target)
	near(dual.hp, base_hp, "Temporary shield absorbs HP damage")
	dual.tick(3.1)
	near(dual.attack_speed, 1.0, "Instinct expires without permanent stats")
	near(dual.temporary_shield, 0.0, "Temporary shield expires")
	dual.alive = false
	var great = ready_actor("greatsword")
	great.attack()
	advance(great, 1.1)
	great.skill("e")
	check(great.action == "overhead" and great.cooldown.e == 0.0, "Greatsword chains normal into cooldown-free overhead")
	advance(great, 1.0)
	great.cooldown.attack = 0.0
	great.attack()
	check(great.chain == "rising", "Defined follow-up after overhead")
	reset_action(great)
	great.guard.phase = "hold"
	great.guard.blocking = true
	great.attack()
	check(great.chain == "thrust", "Guard plus attack produces thrust")
	advance(great, 1.1)
	great.skill("e")
	check(great.action == "reentry", "Guard thrust chains into backstep reentry")
	reset_action(great)
	great.skill("r")
	great.charge_time = 3.0
	great.release_charge()
	near(great.action_data.reach, 195.0, "Charged finisher expands range twice")
	great.alive = false
	var axe = ready_actor("double_axe")
	for i in 3:
		axe.cooldown.attack = 0.0
		axe.attack()
		check(axe.action_data.arc == (360.0 if i == 2 else 150.0), "Axe third basic becomes full circle")
		advance(axe, 1.0)
	reset_action(axe)
	axe.skill("e")
	advance(axe, 1.0)
	check(game.get_node("Projectiles").get_children().any(func(p): return p.get("kind") == "bleed" and not p.is_queued_for_deletion()), "Axe cut applies bleed")
	axe.alive = false
	var spear = ready_actor("high_spearman")
	spear.guard.phase = "hold"
	spear.guard.blocking = true
	game.deal_damage(spear, 10.0, target)
	check(spear.counter_left > 0.0, "Spear block opens counter window")
	spear.attack()
	check(spear.action_data.get("power", 0.0) == 1.25, "Spear counter swing uses higher damage")
	reset_action(spear)
	spear.skill("r")
	advance(spear, 0.19)
	check(target.slow_left == 1.5 and target.slow_multiplier == 0.5, "Spear tip contact slows target")
	var hp_after_contact: float = target.hp
	spear.contact_path(spear.position, spear.position)
	near(target.hp, hp_after_contact, "Charge damages each target once")
	spear.alive = false
	var monster = ready_actor("four_arms")
	monster.hp = 30.0
	target.hp = 5.0
	target.invuln = 0.0
	# Direct helper verifies overkill and non-character exclusion without KO healing.
	monster.heal_from_hit(5.0, target)
	near(monster.hp, 30.4, "Monster leech uses actual HP damage")
	monster.heal_from_hit(100.0, self)
	near(monster.hp, 30.4, "Monster leech excludes non-character targets")
	monster.skill("r")
	advance(monster, 0.4)
	monster.skill("q")
	advance(monster, 0.4)
	near(monster.damage, 21.6, "Might plus rampage has one attack buff")
	near(monster.attack_speed, 1.25, "Might and rampage coexist")
	near(monster.incoming_damage_multiplier(Vector2.RIGHT), 0.8, "Rampage reduces incoming damage")
	monster.clear_match_action()
	near(monster.damage, 18.0, "Death/round reset removes buffs")
	near(monster.attack_speed, 1.0, "Death/round reset restores attack speed")
	# Temporary buff cleanup on real evolution and cross-parent normalization.
	game.start_duel("shieldbearer", "spearman")
	var shield = game.player
	shield.skill("e")
	shield.level = 13
	shield = CrownCatalog.evolve(shield, ["horn_shield"])
	near(shield.damage, 18.0 * 0.8, "Evolution removes first-tier temporary attack buff")
	for row in CrownCatalog.EVOLUTIONS[21]:
		game.start_duel(row[0], "swordsman")
		check(game.player.definition.id == row[0] and game.player.level == 21 and game.duel_enemy.level == 21, row[0] + " is selectable in same-level duel")
	# Mobile R is a held action, not a one-frame tap-only skill.
	game.start_duel("greatsword", "swordsman")
	var mobile = game.player
	game.touch_mode = true
	game.touch_skills.r = true
	mobile.skill("r")
	mobile.tick(0.2)
	check(mobile.charge_key == "r" and mobile.charge_time > 0.0, "Mobile skill press maintains charge")
	game.touch_skills.r = false
	mobile.tick(0.1)
	check(mobile.charge_key.is_empty() and mobile.action == "finisher", "Mobile skill release fires charged attack")
	# Regression: every evolved basic shares movement/cancel rules.
	game.start_duel()
	game.touch_mode = true
	game.touch_move = Vector2.RIGHT
	for level in [13, 21]:
		for row in CrownCatalog.EVOLUTIONS[level]:
			game.start_duel()
			for fighter in game.fighters: fighter.invuln = 999.0
			var actor = ready_actor(row[0])
			actor.position = game.fighter_bounds(actor).get_center()
			actor.attack()
			if not actor.charge_key.is_empty(): actor.release_charge()
			check(actor.basic_swing, row[0] + " marks actual basic motion")
			var origin: Vector2 = actor.position
			actor.tick(0.01)
			near(actor.position.distance_to(origin), 0.0, row[0] + " stops during startup")
			advance(actor, actor.normal_seconds * 0.8 if row[0] != "ultimate_hammer" else 0.6)
			origin = actor.position
			actor.tick(0.01)
			near(actor.position.distance_to(origin), 0.0, row[0] + " stops during recovery")
			actor.dash(Vector2.RIGHT)
			check(actor.dash_left > 0.0 and actor.action.is_empty() and not actor.basic_swing, row[0] + " dash cancels basic")
			reset_action(actor)
			actor.attack()
			if not actor.charge_key.is_empty(): actor.release_charge()
			actor.skill("e")
			check(not actor.basic_swing and not actor.action.is_empty(), row[0] + " skill cancels basic")
			actor.queue_free()
	game.touch_move = Vector2.ZERO
	for id in ["hammerman", "ultimate_hammer", "greatsword"]:
		game.start_duel()
		var actor = ready_actor(id)
		if id == "greatsword": actor.skill("r")
		else: actor.attack()
		actor.charge_time = 1.0
		actor.dash(Vector2.RIGHT)
		near(actor.charge_time, 1.0, id + " dash preserves charge time")
		check(actor.charging if id == "hammerman" else not actor.charge_key.is_empty(), id + " dash preserves preparation")
		actor.release_charge()
		near(actor.charge_time, 1.0, id + " release waits for dash")
		actor.dash_left = 0.0
		actor.release_charge()
		check(actor.swing_active if id == "hammerman" else not actor.action.is_empty(), id + " releases after dash")
		actor.queue_free()
	# Deterministic fixed-clock smoke combat for all nine AI implementations.
	game.start_duel()
	game.simulation_batch = true
	for level in [13, 21]:
		for row in CrownCatalog.EVOLUTIONS[level]:
			var actor = ready_actor(row[0], false)
			actor.position = Vector2(1000 + checks % 4 * 90, 1000)
			actor.max_hp = 1500.0
			actor.hp = 1500.0
	for i in 600: game.step_simulation()
	check(game.fighters.all(func(f): return is_finite(f.hp) and is_finite(f.position.x)), "Nine-class AI smoke combat remains finite")
	game.queue_free()
	await get_tree().process_frame
	print("EVOLUTIONS: %d checks, %d failures" % [checks, failures])
	get_tree().quit(0 if failures == 0 else 1)
