extends CanvasLayer
## Demo screen-effect layer used by the demo "screen_effect" handler.
## One instance per effect: draws a fullscreen ColorRect (fades/flash) and
## shakes itself (shake). await play_effect(cmd) resolves when it's done.

var _rect: ColorRect


func _ready() -> void:
	layer = 100
	_rect = ColorRect.new()
	_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	_rect.modulate.a = 0.0
	_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_rect)


func play_effect(cmd: MECommand) -> void:
	var tree := _rect.get_tree()
	match cmd.effect:
		MEScreenCommand.Effect.FADE_OUT:
			_rect.color = cmd.color
			var tween := create_tween()
			tween.tween_property(_rect, "modulate:a", 1.0, cmd.duration)
			await tween.finished
		MEScreenCommand.Effect.FADE_IN:
			_rect.color = cmd.color
			_rect.modulate.a = 1.0
			var tween := create_tween()
			tween.tween_property(_rect, "modulate:a", 0.0, cmd.duration)
			await tween.finished
		MEScreenCommand.Effect.FLASH:
			_rect.color = cmd.color
			var tween := create_tween()
			tween.tween_property(_rect, "modulate:a", 0.85, cmd.duration * 0.25)
			tween.tween_property(_rect, "modulate:a", 0.0, cmd.duration * 0.75)
			await tween.finished
		MEScreenCommand.Effect.SHAKE:
			var origin := _rect.position
			var tween := create_tween()
			var steps := int(cmd.duration / 0.05)
			for i in steps:
				var offset := Vector2(randf_range(-cmd.strength, cmd.strength), randf_range(-cmd.strength, cmd.strength))
				tween.tween_property(_rect, "position", origin + offset, 0.05)
			tween.tween_property(_rect, "position", origin, 0.05)
			await tween.finished
	# Small settle frame so zero-duration effects still flip a frame.
	await tree.process_frame
