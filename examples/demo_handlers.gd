extends Node
## Demo action handlers — OPTIONAL since MakerEvents 1.2.0.
##
## The runtime now ships default handlers (MEDefaultHandlers) so sounds,
## music, movement, transfers and screen effects work out of the box.
## This autoload still exists to show the plug & play layer in action:
## every handler registered here REPLACES the corresponding default.
## Delete this file (and its autoload entry in project.godot) to run the
## demo on pure defaults — or keep it as a reference for your own handlers.

const FADE_LAYER_SCENE := preload("res://examples/fade_layer.gd")


func _ready() -> void:
	MakerEvents.register_handler("play_sound", _play_sound)
	MakerEvents.register_handler("screen_effect", _screen_effect)
	MakerEvents.register_handler("move_player", _move_player)
	MakerEvents.register_handler("set_direction", _set_direction)
	MakerEvents.register_handler("transfer_player", _transfer_player)


# --- Sounds ---------------------------------------------------------------

## Simple one-shot pool; a real game would route through its audio manager.
func _play_sound(_ctx: MEContext, cmd: MECommand) -> void:
	if cmd.stream == null:
		return
	var player := AudioStreamPlayer.new()
	player.stream = cmd.stream
	player.volume_db = cmd.volume_db
	player.pitch_scale = cmd.pitch
	player.bus = cmd.bus
	add_child(player)
	player.play()
	player.finished.connect(player.queue_free)


# --- Screen effects -------------------------------------------------------

func _screen_effect(_ctx: MEContext, cmd: MECommand) -> void:
	var layer := FADE_LAYER_SCENE.new()
	add_child(layer)
	await layer.play_effect(cmd)
	layer.queue_free()


# --- Movement -------------------------------------------------------------

## Demo movement = a straight tween. A real game would pathfind or use its
## own controller so animations play properly.
func _move_player(ctx: MEContext, cmd: MECommand) -> void:
	var player := ctx.player
	if player == null:
		return
	if cmd.teleport:
		player.global_position = cmd.target_position
	else:
		var tween := create_tween()
		tween.tween_property(player, "global_position", cmd.target_position,
				player.global_position.distance_to(cmd.target_position) / 120.0)
		await tween.finished
	_apply_facing(player, cmd.facing)


func _set_direction(ctx: MEContext, cmd: MECommand) -> void:
	var node: Node2D = null
	match cmd.target:
		MESetDirectionCommand.Target.PLAYER:
			node = ctx.player
		MESetDirectionCommand.Target.EVENT:
			node = ctx.event
		MESetDirectionCommand.Target.CUSTOM:
			if ctx.event != null and str(cmd.target_path) != "":
				node = ctx.event.get_node_or_null(cmd.target_path)
	_apply_facing(node, cmd.direction)


func _apply_facing(node: Node2D, direction: String) -> void:
	if node == null or direction == "Keep":
		return
	match direction:
		"Down":
			node.rotation = 0.0
		"Left":
			node.rotation = -PI / 2
		"Right":
			node.rotation = PI / 2
		"Up":
			node.rotation = PI


# --- Scene transfer -------------------------------------------------------

func _transfer_player(_ctx: MEContext, cmd: MECommand) -> void:
	var tree := get_tree()
	if cmd.use_fade and cmd.fade_time > 0.0:
		var layer := FADE_LAYER_SCENE.new()
		add_child(layer)
		await layer.fade_out(cmd.color, cmd.fade_time)
	var target: String = cmd.scene_path
	if target == "":
		# Same scene: try to land on the spawn marker.
		tree.reload_current_scene()
		return
	tree.change_scene_to_file(target)
	if cmd.spawn_point != "":
		var spawn := await _find_spawn(cmd.spawn_point)
		var player := MakerEvents.get_player()
		if spawn != null and player != null:
			player.global_position = spawn.global_position
	if cmd.use_fade and cmd.fade_time > 0.0:
		var layer := FADE_LAYER_SCENE.new()
		add_child(layer)
		await layer.fade_in(cmd.fade_time)


func _find_spawn(spawn_name: String) -> Node2D:
	# Wait a moment for the new scene to enter the tree.
	for i in 30:
		await get_tree().process_frame
		var current := get_tree().current_scene
		if current != null:
			var found := current.find_child(spawn_name, true, false)
			if found is Node2D:
				return found
	return null
