extends Node2D

func _ready() -> void:
	call_deferred("render_gallery")

func render_gallery() -> void:
	Meta.muted = true
	Meta.equipped = []
	var game = load("res://scenes/main.tscn").instantiate()
	add_child(game)
	game.set_physics_process(false)
	game.start_duel()
	game.ui.hide()
	game.ui.set_process(false)
	game.camera.enabled = false
	game.hide()
	# The actual scenes are drawn independently of gameplay for authoring review.
	var heading := Label.new()
	heading.text = "IRON CROWN  /  EVOLUTIONS"
	heading.position = Vector2(35, 15)
	heading.add_theme_font_size_override("font_size", 26)
	add_child(heading)
	var index := 0
	for level in [13, 21]:
		for choice in CrownCatalog.EVOLUTIONS[level]:
			var definition = CrownCatalog.ROSTER.find(choice[0])
			var actor = definition.evolution_scene.instantiate()
			actor.arena = game
			actor.definition = definition
			actor.is_player = false
			add_child(actor)
			actor.position = Vector2(192 + (index % 3) * 384, 170 + (index / 3) * 230)
			actor.facing = -PI / 2.0
			actor.scale = Vector2.ONE * 1.55
			actor.update_visual()
			actor.get_node("NameLabel").hide()
			actor.get_node("Health").hide()
			var label := Label.new()
			label.text = "Lv.%d  %s" % [level, definition.title]
			label.add_theme_font_override("font", load("res://assets/NotoSansKR.ttf"))
			label.add_theme_font_size_override("font_size", 19)
			label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			label.position = actor.position + Vector2(-180, 83)
			label.size = Vector2(360, 30)
			add_child(label)
			index += 1
	for i in 5: await get_tree().process_frame
	get_window().content_scale_size = Vector2i(1152, 768)
	for i in 2: await get_tree().process_frame
	await RenderingServer.frame_post_draw
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--gallery-output="):
			var result := get_viewport().get_texture().get_image().save_png(arg.trim_prefix("--gallery-output="))
			print("EVOLUTION_GALLERY ", result)
			get_tree().quit(result)
