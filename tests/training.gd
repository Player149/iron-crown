extends Node
var failures := 0
var checks := 0
func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(message)
func _ready() -> void:
	call_deferred("run")
func run() -> void:
	Meta.muted = true
	var game = load("res://scenes/main.tscn").instantiate()
	add_child(game)
	game.set_physics_process(false)
	check(game.ui.box.has_node("CharacterTraining"), "Menu offers character training")
	game.ui.box.get_node("CharacterTraining").pressed.emit()
	check(game.ui.modal.visible, "Menu button opens selection")
	for definition in CrownCatalog.ROSTER.characters:
		game.start_training(definition.id)
		check(game.mode == "training" and game.active(), definition.id + " starts training")
		check(game.player.definition.id == definition.id, "Selected actual character scene")
		check(game.fighters.size() == 2 and game.monsters.is_empty() and not game.get_node("Zones").visible, "Only player and dummy")
		var dummy = game.duel_enemy
		var home: Vector2 = dummy.position
		var hp: float = dummy.hp
		var player_hp: float = game.player.hp
		var dealt: float = game.deal_damage(dummy, 1000000, game.player, Vector2.ZERO, 100, 0.4)
		check(dealt > hp and dummy.hp == hp and dummy.alive, "Lethal damage cannot kill dummy")
		check(dummy.hitstun_left > 0 and dummy.groggy > 0, "Dummy retains combat feedback")
		for i in 120: game.step_simulation()
		check(dummy.position.is_equal_approx(home) and game.player.hp == player_hp, "Dummy stationary and non-hostile")
		check(game.mode == "training" and game.training_hits == 1, "No duel result; damage counted")
		game.ui.update_hud()
		check("∞" in game.ui.hud.get_node("Boss").text, "Training HUD")
	game.start_training("greatsword")
	check(game.training_hits == 0 and game.training_damage == 0, "Reset clears results")
	game.return_menu()
	check(game.mode == "menu" and not game.active(), "Return to menu")
	game.start_duel()
	check(game.mode == "duel", "Normal duel remains available")
	game.queue_free()
	await get_tree().process_frame
	print("TRAINING: %d checks, %d failures" % [checks, failures])
	get_tree().quit(0 if failures == 0 else 1)
