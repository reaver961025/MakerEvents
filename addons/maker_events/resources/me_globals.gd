@tool
class_name MEGlobals
extends Resource
## Project-wide database of global switch and variable names.
##
## This is the equivalent of RPG Maker MV's switch/variable list: it only
## stores *names* for the editor dropdowns. The actual values live in the
## `MakerEvents` autoload at runtime. Your game may create switches and
## variables that are not listed here — the list is purely for convenience.

@export_group("Switches")
## Named global switches (booleans) shared by every scene.
@export var switches: PackedStringArray = []

@export_group("Variables")
## Named global variables shared by every scene.
@export var variables: PackedStringArray = []


func ensure_switch(switch_name: String) -> void:
	if switch_name != "" and not switches.has(switch_name):
		switches.append(switch_name)


func ensure_variable(variable_name: String) -> void:
	if variable_name != "" and not variables.has(variable_name):
		variables.append(variable_name)


func remove_switch(switch_name: String) -> void:
	switches.remove_at(switches.find(switch_name)) if switches.has(switch_name) else null


func remove_variable(variable_name: String) -> void:
	variables.remove_at(variables.find(variable_name)) if variables.has(variable_name) else null
