@tool
class_name MESetLocalVarCommand
extends MECommand
## Sets an event-scoped variable (v2.0.0). Local variables belong to one
## event identity (its event_key) and never pollute the global database —
## perfect for per-NPC state without declaring a global per NPC. They are
## saved with the runtime state and readable from any page of the event via
## `ctx.get_local_var("name")` or the Local Var condition pattern.

## Name of the local variable.
@export var local_name: String = ""

## Operation applied to the local variable.
enum Op { SET, ADD, SUB, MUL, DIV, MOD }
@export var op: Op = Op.SET

## Operand: a constant value, or the current value of a global variable.
@export_enum("Value", "Global Variable") var source: String = "Value"

## Constant operand (source = Value).
@export var value: float = 0.0

## Global variable operand (source = Global Variable).
@export var operand_variable: String = ""


func command_name() -> String:
	return "Set Local Var"


static func category() -> String:
	return "State"


func summary() -> String:
	var op_name: String = ["=", "+=", "-=", "*=", "/=", "%="][op]
	var operand: String = ("[%s]" % operand_variable) if source == "Global Variable" else str(value)
	return "Local [%s] %s %s" % [local_name if local_name != "" else "?", op_name, operand]


func execute(_ctx: MEContext) -> void:
	if local_name == "" or _ctx.runtime == null:
		return
	var operand: float = value
	if source == "Global Variable" and operand_variable != "":
		operand = float(_ctx.runtime.get_variable(operand_variable))
	var current: float = float(_ctx.runtime.get_local_var(_ctx.event_key(), local_name, 0.0))
	var result: float = current
	match op:
		Op.SET:
			result = operand
		Op.ADD:
			result = current + operand
		Op.SUB:
			result = current - operand
		Op.MUL:
			result = current * operand
		Op.DIV:
			result = current / operand if operand != 0.0 else current
		Op.MOD:
			result = fmod(current, operand) if operand != 0.0 else current
	_ctx.runtime.set_local_var(_ctx.event_key(), local_name, result)
