class_name MEDefaultHandlers
extends Node
## Ready-to-use, overridable implementations of every built-in world-facing
## action handler — so MakerEvents works out of the box while staying
## plug & play.
##
## Your own handlers always win: [method MakerEvents.register_handler]
## replaces the default for that action name, so games with their own audio
## manager, cutscene rig or scene router keep full control. Disable all of
## them at once with [code]MakerEvents.use_default_handlers(false)[/code].
##
## What each default does:
## - play_sound    — one-shot AudioStreamPlayer (auto-freed)
## - play_music    — dedicated music player with optional fade-in
## - stop_music    — stops the music player, fading out first
## - move_player / move_event — straight-line tween at `default_move_speed`
## - set_direction — sets Node2D rotation (Down=0, Right=+90°, Up=180°, Left=-90°)
## - transfer_player — scene change with fade, spawn marker and facing
## - screen_effect — full-screen CanvasLayer: fades, flash, shake

## Default walking speed in pixels/second for tweened movement.
var default_move_speed: float = 120.0

var _music_player: AudioStreamPlayer = null
var _effect_rect: ColorRect = null
var _shake_base_offset: Vector2 = Vector2.ZERO
var _picture_layer: CanvasLayer = null
var _pictures: Dictionary = {}  # slot number -> TextureRect
var _tint_rect: ColorRect = null

## All action names this module implements.
const HANDLED_ACTIONS := [
	"play_sound", "play_music", "stop_music",
	"move_player", "move_event", "set_direction",
	"transfer_player", "screen_effect",
	"show_choices", "input_number", "input_name",
	"show_picture", "hide_picture", "tint_screen", "wait_input",
]


## Installs every default handler through `MakerEvents.register_handler`
## (only those not already taken by the game). Pass the runtime explicitly so
## the module also works in headless tool contexts without the autoload.
func install(runtime: Node = null) -> void:
	var rt := runtime if runtime != null else _default_runtime()
	for action in HANDLED_ACTIONS:
		if not rt.has_handler(action):
			rt.register_handler(action, Callable(self, "_" + action))


## Removes only the handlers this module installed; a handler the game
## registered on top of a default is left untouched.
func uninstall(runtime: Node = null) -> void:
	var rt := runtime if runtime != null else _default_runtime()
	for action in HANDLED_ACTIONS:
		var current: Callable = rt.get_handler(action)
		if current.is_valid() and current.get_object() == self:
			rt.unregister_handler(action)


func get_handler(action: String) -> Callable:
	return Callable(self, "_" + action)


func _default_runtime() -> Node:
	var tree := get_tree()
	if tree != null and tree.root != null and tree.root.has_node("MakerEvents"):
		return tree.root.get_node("MakerEvents")
	return null


## Player via the runtime when present, else the `player` group directly.
func _resolve_player() -> Node:
	var rt := _default_runtime()
	if rt != null:
		return rt.get_player()
	var tree := get_tree()
	return tree.get_first_node_in_group("player") if tree != null else null


# === AUDIO ================================================================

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
	if cmd.wait_for_end:
		await player.finished
		player.queue_free()


func _play_music(_ctx: MEContext, cmd: MECommand) -> void:
	if cmd.stream == null:
		return
	var player := _ensure_music_player()
	var target_db: float = cmd.volume_db
	player.stream = cmd.stream
	player.volume_db = target_db - 24.0 if cmd.fade > 0.0 else target_db
	player.play()
	if cmd.fade > 0.0:
		var tween := create_tween()
		tween.tween_property(player, "volume_db", target_db, cmd.fade)
	if cmd.wait_for_end:
		await player.finished


func _stop_music(_ctx: MEContext, cmd: MECommand) -> void:
	var player := _ensure_music_player()
	if not player.playing:
		return
	if cmd.fade <= 0.0:
		player.stop()
		return
	var tween := create_tween()
	tween.tween_property(player, "volume_db", -60.0, cmd.fade)
	await tween.finished
	player.stop()


func _ensure_music_player() -> AudioStreamPlayer:
	if _music_player == null or not is_instance_valid(_music_player):
		_music_player = AudioStreamPlayer.new()
		_music_player.name = "MEMusicPlayer"
		_music_player.bus = "Master"
		add_child(_music_player)
	return _music_player


# === MOVEMENT ==============================================================

func _move_player(ctx: MEContext, cmd: MECommand) -> void:
	await _move_node(ctx.player, cmd.target_position, cmd.teleport, cmd.facing)


func _move_event(ctx: MEContext, cmd: MECommand) -> void:
	var target: Node = ctx.event if str(cmd.target_path) == "" else ctx.event.get_node_or_null(cmd.target_path)
	if target == null:
		push_warning("MakerEvents default handler: Move Event target '%s' not found — skipped." % str(cmd.target_path))
		return
	await _move_node(target, cmd.target_position, cmd.teleport, "Keep")


func _move_node(node: Node2D, destination: Vector2, teleport: bool, facing: String) -> void:
	if node == null:
		return
	if teleport:
		node.global_position = destination
		_apply_facing(node, facing)
		return
	var duration := destination.distance_to(node.global_position) / maxf(default_move_speed, 1.0)
	var tween := node.create_tween()
	tween.tween_property(node, "global_position", destination, duration)
	await tween.finished
	_apply_facing(node, facing)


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


# === TRANSFER ==============================================================

func _transfer_player(_ctx: MEContext, cmd: MECommand) -> void:
	var tree := get_tree()
	if cmd.use_fade and cmd.fade_time > 0.0:
		await _fade_to(Color.BLACK, cmd.fade_time, true)
	var target: String = cmd.scene_path
	if target == "":
		tree.reload_current_scene()
	else:
		tree.change_scene_to_file(target)
	# The new scene needs a moment before markers can be found.
	for i in 10:
		await tree.process_frame
	if cmd.spawn_point != "":
		_place_at_spawn(cmd.spawn_point, cmd.facing)
	if cmd.use_fade and cmd.fade_time > 0.0:
		await _fade_to(Color.BLACK, cmd.fade_time, false)


func _place_at_spawn(spawn_name: String, facing: String) -> void:
	var tree := get_tree()
	var marker := tree.current_scene.get_node_or_null(NodePath(spawn_name))
	for i in 20:
		if marker != null:
			break
		await tree.process_frame
		if tree.current_scene != null:
			marker = tree.current_scene.get_node_or_null(NodePath(spawn_name))
	if marker == null:
		push_warning("MakerEvents default handler: spawn marker '%s' not found." % spawn_name)
		return
	var player := _resolve_player()
	if player is Node2D:
		(player as Node2D).global_position = (marker as Node2D).global_position
		_apply_facing(player, facing)


# === SCREEN EFFECTS ========================================================

func _screen_effect(_ctx: MEContext, cmd: MECommand) -> void:
	match cmd.effect:
		MEScreenCommand.Effect.FADE_OUT:
			await _fade_to(cmd.color, cmd.duration, true)
		MEScreenCommand.Effect.FADE_IN:
			await _fade_to(cmd.color, cmd.duration, false)
		MEScreenCommand.Effect.FLASH:
			await _flash(cmd.color, cmd.duration)
		MEScreenCommand.Effect.SHAKE:
			await _shake(cmd.strength, cmd.duration)
		_:
			pass


func _ensure_effect_layer() -> ColorRect:
	# A full-screen ColorRect on a high-layer CanvasLayer. Lives under this
	# node (an autoload child), so it survives scene changes.
	if _effect_rect != null and is_instance_valid(_effect_rect):
		return _effect_rect
	var layer := CanvasLayer.new()
	layer.layer = 100
	add_child(layer)
	_effect_rect = ColorRect.new()
	_effect_rect.color = Color(0, 0, 0, 0)
	_effect_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(_effect_rect)
	_resize_effect_rect()
	get_viewport().size_changed.connect(_resize_effect_rect)
	return _effect_rect


func _resize_effect_rect() -> void:
	if _effect_rect == null or not is_instance_valid(_effect_rect):
		return
	var size: Vector2 = get_viewport().get_visible_rect().size
	_effect_rect.size = size * 4.0  # generous: covers any camera drift


func _fade_to(color: Color, duration: float, to_dark: bool) -> void:
	var rect := _ensure_effect_layer()
	rect.color = Color(color.r, color.g, color.b, 1.0 if to_dark else 0.0)
	if duration <= 0.0:
		rect.color.a = 1.0 if to_dark else 0.0
		return
	var tween := create_tween()
	tween.tween_property(rect, "color:a", 1.0 if to_dark else 0.0, duration)
	await tween.finished


func _flash(color: Color, duration: float) -> void:
	var rect := _ensure_effect_layer()
	rect.color = Color(color.r, color.g, color.b, 0.0)
	var tween := create_tween()
	tween.tween_property(rect, "color:a", 0.85, duration * 0.5)
	tween.tween_property(rect, "color:a", 0.0, duration * 0.5)
	await tween.finished


func _shake(strength: float, duration: float) -> void:
	# Shakes the 2D viewport camera; falls back to a plain wait when there is none.
	var camera := get_viewport().get_camera_2d()
	if camera == null:
		await get_tree().create_timer(maxf(duration, 0.01)).timeout
		return
	var base: Vector2 = camera.offset
	var tween := create_tween()
	var steps := maxi(int(duration / 0.05), 2)
	for i in steps:
		var falloff := 1.0 - float(i) / float(steps)
		var offset := Vector2(randf_range(-strength, strength), randf_range(-strength, strength)) * falloff
		tween.tween_property(camera, "offset", base + offset, 0.05)
	tween.tween_property(camera, "offset", base, 0.02)
	await tween.finished


# === CHOICES / INPUT / PICTURES / TINT (v2.0.0) ===========================

## Button-row choice box. Stores the picked index in the command's variable
## (cancel branch stores `cancel_value`), emits choice_made, waits for the
## pick before returning (so events stay blocking, MV style).
func _show_choices(_ctx: MEContext, cmd: MECommand) -> void:
	var options: PackedStringArray = cmd.choices.split("\n", false)
	if options.is_empty():
		return
	var layer := CanvasLayer.new()
	layer.layer = 95
	var panel := PanelContainer.new()
	panel.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	panel.offset_bottom = -16.0
	panel.offset_top = -16.0 - 40.0 - options.size() * 34.0
	add_child(layer)
	layer.add_child(panel)
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 14)
	margin.add_theme_constant_override("margin_right", 14)
	margin.add_theme_constant_override("margin_top", 10)
	margin.add_theme_constant_override("margin_bottom", 10)
	panel.add_child(margin)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 4)
	margin.add_child(v)
	if cmd.prompt != "":
		var label := Label.new()
		label.text = cmd.prompt
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		v.add_child(label)
	var picked := [-2]
	for idx in options.size():
		var is_cancel: bool = cmd.has_cancel and idx == options.size() - 1
		var btn := Button.new()
		btn.text = options[idx]
		btn.pressed.connect(func() -> void:
			picked[0] = cmd.cancel_value if is_cancel else idx
		)
		v.add_child(btn)
	while picked[0] == -2 and is_inside_tree():
		await get_tree().process_frame
	var rt := _default_runtime()
	var value: int = picked[0]
	if cmd.variable_name != "" and rt != null:
		rt.set_variable(cmd.variable_name, value)
	if rt != null:
		rt.choice_made.emit(cmd.variable_name, value)
	layer.queue_free()


## Digit-by-digit number entry with the keyboard (0-9, backspace, enter).
func _input_number(_ctx: MEContext, cmd: MECommand) -> void:
	var layer := CanvasLayer.new()
	layer.layer = 95
	var panel := PanelContainer.new()
	panel.set_anchors_preset(Control.PRESET_CENTER)
	add_child(layer)
	layer.add_child(panel)
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 16)
	margin.add_theme_constant_override("margin_right", 16)
	margin.add_theme_constant_override("margin_top", 12)
	margin.add_theme_constant_override("margin_bottom", 12)
	panel.add_child(margin)
	var v := VBoxContainer.new()
	margin.add_child(v)
	var label := Label.new()
	label.text = "0"
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(label)
	var hint := Label.new()
	hint.text = "Type 0-9 · Backspace · Enter"
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.modulate = Color(1, 1, 1, 0.45)
	v.add_child(hint)
	var typed := ""
	label.text = ""
	while is_inside_tree():
		await get_tree().process_frame
		if Input.is_key_pressed(KEY_ENTER) or Input.is_key_pressed(KEY_KP_ENTER):
			break
		if Input.is_key_pressed(KEY_BACKSPACE):
			typed = typed.substr(0, max(typed.length() - 1, 0))
			label.text = typed
			await get_tree().create_timer(0.15).timeout
		for key in range(KEY_0, KEY_9 + 1):
			if Input.is_key_pressed(key) and typed.length() < cmd.digits:
				typed += char(key)
				label.text = typed
				await get_tree().create_timer(0.15).timeout
	var rt := _default_runtime()
	if cmd.variable_name != "" and rt != null:
		rt.set_variable(cmd.variable_name, int(typed) if typed != "" else 0)
	layer.queue_free()


## LineEdit overlay for name entry; waits for Enter (or focus loss).
func _input_name(_ctx: MEContext, cmd: MECommand) -> void:
	var layer := CanvasLayer.new()
	layer.layer = 95
	var panel := PanelContainer.new()
	panel.set_anchors_preset(Control.PRESET_CENTER)
	add_child(layer)
	layer.add_child(panel)
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 16)
	margin.add_theme_constant_override("margin_right", 16)
	margin.add_theme_constant_override("margin_top", 12)
	margin.add_theme_constant_override("margin_bottom", 12)
	panel.add_child(margin)
	var v := VBoxContainer.new()
	margin.add_child(v)
	var title := Label.new()
	title.text = "Enter name"
	v.add_child(title)
	var edit := LineEdit.new()
	edit.max_length = cmd.max_length
	edit.text = cmd.initial_text
	edit.custom_minimum_size = Vector2(220, 0)
	v.add_child(edit)
	edit.grab_focus()
	var done := [false]
	edit.text_submitted.connect(func(_t: String) -> void: done[0] = true)
	while not done[0] and is_inside_tree():
		await get_tree().process_frame
	var rt := _default_runtime()
	if cmd.variable_name != "" and rt != null:
		rt.set_variable(cmd.variable_name, edit.text)
	layer.queue_free()


# --- Pictures ----------------------------------------------------------------

func _ensure_picture_layer() -> CanvasLayer:
	if _picture_layer != null and is_instance_valid(_picture_layer):
		return _picture_layer
	_picture_layer = CanvasLayer.new()
	_picture_layer.layer = 80
	add_child(_picture_layer)
	return _picture_layer


func _show_picture(_ctx: MEContext, cmd: MECommand) -> void:
	if cmd.texture == null:
		return
	_hide_picture_slot(cmd.number)
	var rect := TextureRect.new()
	rect.texture = cmd.texture
	rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	rect.pivot_offset = rect.size * 0.5
	rect.position = cmd.position - rect.size * cmd.scale * 0.5
	rect.scale = Vector2(cmd.scale, cmd.scale)
	rect.modulate = Color(1, 1, 1, cmd.opacity)
	_ensure_picture_layer().add_child(rect)
	_pictures[cmd.number] = rect


func _hide_picture_slot(slot: int) -> void:
	if _pictures.has(slot):
		var rect: TextureRect = _pictures[slot]
		if is_instance_valid(rect):
			rect.queue_free()
		_pictures.erase(slot)


func _hide_picture(_ctx: MEContext, cmd: MECommand) -> void:
	if cmd.number == 0:
		for slot in _pictures.keys():
			_hide_picture_slot(slot)
	else:
		_hide_picture_slot(cmd.number)


# --- Tint --------------------------------------------------------------------

func _tint_screen(_ctx: MEContext, cmd: MECommand) -> void:
	var rect := _ensure_tint_rect()
	var target := _tint_target(cmd)
	if cmd.duration <= 0.0:
		rect.color = target
		return
	var tween := create_tween()
	tween.tween_property(rect, "color", target, cmd.duration)
	await tween.finished


## The steady-state tint color. CLEAR fades back to transparent; a tint uses
## the command's color with a soft multiply-style alpha.
func _tint_target(cmd: MECommand) -> Color:
	var clear_mode := 1
	if cmd.get("mode") != null:
		clear_mode = int(cmd.get("mode"))  # METintScreenCommand.Mode.CLEAR == 1
	if clear_mode == 1:
		return Color(1, 1, 1, 0)
	var color: Color = cmd.get("color")
	return Color(color.r, color.g, color.b, 0.28)


func _ensure_tint_rect() -> ColorRect:
	if _tint_rect != null and is_instance_valid(_tint_rect):
		return _tint_rect
	var layer := CanvasLayer.new()
	layer.layer = 70
	add_child(layer)
	_tint_rect = ColorRect.new()
	_tint_rect.color = Color(1, 1, 1, 0)
	_tint_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(_tint_rect)
	_resize_tint_rect()
	get_viewport().size_changed.connect(_resize_tint_rect)
	return _tint_rect


func _resize_tint_rect() -> void:
	if _tint_rect == null or not is_instance_valid(_tint_rect):
		return
	var size: Vector2 = get_viewport().get_visible_rect().size
	_tint_rect.size = size * 4.0


# --- Wait for input ----------------------------------------------------------

func _wait_input(_ctx: MEContext, cmd: MECommand) -> void:
	var was_down := false
	while is_inside_tree():
		await get_tree().process_frame
		var down: bool = Input.is_action_pressed("ui_accept") \
				or Input.is_key_pressed(KEY_ENTER) or Input.is_key_pressed(KEY_SPACE)
		if cmd.also_cancel:
			down = down or Input.is_action_pressed("ui_cancel")
		if was_down and not down:
			break
		was_down = down
