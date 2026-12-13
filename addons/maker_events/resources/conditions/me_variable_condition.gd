@tool
class_name MEVariableCondition
extends MECondition
## Page condition on a global variable, comparable against a constant value
## or against another variable.

@export var variable_name: String = "":
	set(value):
		variable_name = value
		if Engine.is_editor_hint() and value != "":
			MEEditorUtil.ensure_global_variable(value)

enum Op { EQ, NE, GT, GE, LT, LE }

## Comparison operator.
@export var operator: Op = Op.EQ

## Comparison mode: against a constant or against another variable.
@export_enum("Value", "Other Variable") var compare_to: String = "Value"

## The constant value compared against (used when compare_to is "Value").
@export var value: int = 0

## The other variable's name (used when compare_to is "Other Variable").
@export var other_variable: String = ""


func condition_name() -> String:
	return "Variable"


func _compare(a: int, b: int) -> bool:
	match operator:
		Op.EQ: return a == b
		Op.NE: return a != b
		Op.GT: return a > b
		Op.GE: return a >= b
		Op.LT: return a < b
		Op.LE: return a <= b
	return false


func summary() -> String:
	var op_name: String = ["=", "!=", ">", ">=", "<", "<="][operator]
	var rhs := "[%s]" % other_variable if compare_to == "Other Variable" else str(value)
	return "Variable [%s] %s %s" % [variable_name if variable_name != "" else "?", op_name, rhs]


func matches(_ctx: MEContext) -> bool:
	if variable_name == "" or _ctx == null or _ctx.runtime == null:
		return false
	var left: int = int(_ctx.runtime.get_variable(variable_name))
	var right: int = value if compare_to == "Value" else int(_ctx.runtime.get_variable(other_variable))
	return _compare(left, right)
