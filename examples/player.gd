extends CharacterBody2D
## Minimal 4-direction player for the MakerEvents demo.
## Input is locked while an event is running (RPG Maker MV behaviour):
## `MakerEvents.is_busy()` is all the integration your controller needs.

const SPEED := 90.0


func _physics_process(_delta: float) -> void:
	if not MakerEvents.is_busy():
		velocity = Input.get_vector("ui_left", "ui_right", "ui_up", "ui_down") * SPEED
	move_and_slide()
