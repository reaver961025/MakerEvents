@tool
extends EditorPlugin
## MakerEvents editor plugin.
## Registers the RPG Maker MV-style event editor and the MakerEvents autoload.

const ADDON_DIR := "res://addons/maker_events"


func _enable_plugin() -> void:
	if not ProjectSettings.has_setting("autoload/MakerEvents"):
		add_autoload_singleton("MakerEvents", ADDON_DIR + "/runtime/maker_runtime.gd")


func _disable_plugin() -> void:
	if ProjectSettings.has_setting("autoload/MakerEvents"):
		remove_autoload_singleton("MakerEvents")


func _enter_tree() -> void:
	# TODO: register editor inspector plugin / dock (built in later commits).
	pass


func _exit_tree() -> void:
	pass
