@tool
class_name MEVariableCommand
extends MECommand
## Changes a global variable: set / arithmetic against a constant value,
## another variable or a random number in a range (MV style).

enum Op { SET, ADD, SUB, MUL, DIV, MOD }

enum Source { VALUE, VARIABLE, RANDOM }

@export var variable_name: String = "":
	set(value):
		variable_name = value
		if Engine.is_editor_hint() and value != "":
			MEEditorUtil.ensure_global_variable(value)

## Operation applied to the variable.
@export var op: Op = Op.SET

## Where the operand comes from.
@export_enum("Value", "Variable", "Random") var source: String = "Value"

## Constant operand (used when source is Value).
@export var value: int = 0

## Variable operand name (used when source is Variable).
@export var operand_variable: String = ""

## Random operand range, inclusive on both ends (used when source is Random).
@export var random_min: int = 0
@export var random_max: int = 10


func command_name() -> String:
	return "Variable"


static func category() -> String:
	return "State"


func _resolve_operand(_ctx: MEContext) -> int:
	match source:
		Source.VARIABLE:
			return int(_ctx.runtime.get_variable(operand_variable))
		Source.RANDOM:
			return randi_range(random_min, random_max)
		_:
			return value


func summary() -> String:
	var op_name: String = ["=", "+=", "-=", "*=", "/=", "%="][op]
	var operand := "Random(%d..%d)" % [random_min, random_max] if source == "Random" \
			else ("[%s]" % operand_variable if source == "Variable" else str(value))
	return "Variable [%s] %s %s" % [variable_name if variable_name != "" else "?", op_name, operand]


func execute(_ctx: MEContext) -> void:
	if variable_name == "" or _ctx.runtime == null:
		return
	var current: int = int(_ctx.runtime.get_variable(variable_name))
	var operand := _resolve_operand(_ctx)
	var result: int = current
	match op:
		Op.SET: result = operand
		Op.ADD: result = current + operand
		Op.SUB: result = current - operand
		Op.MUL: result = current * operand
		Op.DIV: result = int(current / operand) if operand != 0 else 0
		Op.MOD: result = current % operand if operand != 0 else 0
	_ctx.runtime.set_variable(variable_name, result)
