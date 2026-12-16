@tool
class_name MEHidePictureCommand
extends MECommand
## Removes a picture shown by MEShowPictureCommand. Delegates to the
## `"hide_picture"` handler; the default implementation erases the slot
## (all slots with 0).

## Picture slot to remove (0 = all pictures).
@export_range(0, 100) var number: int = 0


func command_name() -> String:
	return "Hide Picture"


static func category() -> String:
	return "Scene"


func summary() -> String:
	return "Hide Picture %s" % ("(all)" if number == 0 else "#%d" % number)


func execute(_ctx: MEContext) -> void:
	if _ctx.runtime == null:
		return
	_ctx.runtime.call_handler("hide_picture", _ctx, self)
