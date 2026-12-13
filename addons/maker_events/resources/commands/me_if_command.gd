@tool
class_name MEIfCommand
extends MECommand
## Conditional branch (MV "If…Else"): runs one of two nested command lists
## depending on a condition resource. Any `MECondition` (including your own
## `MEMethodCondition` or custom subclasses) can drive the branch.

## The condition evaluated when the interpreter reaches this command.
@export var condition: MECondition = null

## Commands run when the condition matches (rendered indented, after `If…`).
@export var then_commands: Array[MECommand] = []

## Commands run when it does not (rendered indented, after `Else`).
@export var else_commands: Array[MECommand] = []


func command_name() -> String:
	return "If"


static func category() -> String:
	return "Logic"


func summary() -> String:
	if condition == null:
		return "If (no condition)… Else… End"
	return "If %s… %sEnd" % [condition.summary(), "Else… " if else_commands.size() > 0 else ""]


func execute(_ctx: MEContext) -> void:
	var matches := false
	if condition != null and _ctx != null:
		matches = condition.matches(_ctx)
	var branch: Array[MECommand] = then_commands if matches else else_commands
	if not branch.is_empty():
		await _ctx.runtime.run_command_list(branch, _ctx)
