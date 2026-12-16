@tool
class_name MEGlobals
extends Resource
## Project-wide, typed database of global switches and variables.
##
## v1.2.x stored two flat name lists — RPG Maker style. v2.0.0 layers typed
## metadata on top: switches are booleans; variables declare a type
## (`int` / `float` / `string` / `bool` / `Vector2` / `any`), a default
## value and an optional category (folders in the editor).
##
## Storage keeps the v1.2.x shape (the name arrays) so old `.tres` files
## load unchanged and stay git-friendly: `switches` / `variables` hold the
## names (list order = display order) and `switch_meta` / `variable_meta`
## hold the per-name metadata dictionaries. Everything undeclared behaves
## exactly like v1.2.x (`any` type, runtime default).

## Named global switches (booleans) shared by every scene.
@export var switches: PackedStringArray = []

## Named global variables shared by every scene.
@export var variables: PackedStringArray = []

## Switch metadata: name -> {"category": String}.
@export var switch_meta: Dictionary = {}

## Variable metadata: name -> {"type": String, "default": Variant,
## "category": String}.
@export var variable_meta: Dictionary = {}

## Supported variable types. `any` keeps full Variant freedom — declared.
const VARIABLE_TYPES := ["int", "float", "string", "bool", "Vector2", "any"]


# --- Lookup ------------------------------------------------------------------

func has_switch(switch_name: String) -> bool:
	return switches.has(switch_name)


func has_variable(variable_name: String) -> bool:
	return variables.has(variable_name)


## Name lists for dropdowns and autocomplete (copies — safe to mutate).
func switch_names() -> PackedStringArray:
	return switches.duplicate()


func variable_names() -> PackedStringArray:
	return variables.duplicate()


func get_switch_category(switch_name: String) -> String:
	var meta: Dictionary = switch_meta.get(switch_name, {})
	return str(meta.get("category", ""))


func get_variable_category(variable_name: String) -> String:
	var meta: Dictionary = variable_meta.get(variable_name, {})
	return str(meta.get("category", ""))


## Declared type of a variable: "int", "float", "string", "bool", "Vector2",
## "any" — or "" when the name is not in the database.
func get_variable_type(variable_name: String) -> String:
	if not variables.has(variable_name):
		return ""
	var meta: Dictionary = variable_meta.get(variable_name, {})
	return MEGlobals.valid_type_or_any(str(meta.get("type", "any")))


## Declared default of a variable (null when none was set).
func get_variable_default(variable_name: String) -> Variant:
	var meta: Dictionary = variable_meta.get(variable_name, {})
	if not meta.has("default"):
		return null
	return meta["default"]


## Effective default: the declared one, else the type's zero value.
## This is what `MakerEvents.reset()` and fresh reads fall back to. `any`
## variables default to 0 (v1.2.x semantics) so arithmetic commands keep working.
func get_variable_effective_default(variable_name: String) -> Variant:
	var declared := get_variable_default(variable_name)
	if declared != null:
		return declared
	var type := get_variable_type(variable_name)
	if type == "" or type == "any":
		return 0
	return MEGlobals.type_zero(type)


## Effective switch default (declared, else false).
func get_switch_effective_default(switch_name: String) -> bool:
	var meta: Dictionary = switch_meta.get(switch_name, {})
	if meta.has("default"):
		return MEGlobals.coerce_default("bool", meta["default"])
	return false


## Unique, sorted category list (for the editor's folder rows).
func switch_categories() -> PackedStringArray:
	return _categories(switch_meta)


func variable_categories() -> PackedStringArray:
	return _categories(variable_meta)


func _categories(meta: Dictionary) -> PackedStringArray:
	var out := PackedStringArray()
	for name_key in meta:
		var category := str(meta[name_key].get("category", ""))
		if category != "" and not out.has(category):
			out.append(category)
	out.sort()
	return out


# --- Registration ------------------------------------------------------------

## Registers (or updates) a switch. Idempotent; callers save the resource.
func ensure_switch(switch_name: String, category: String = "") -> void:
	if switch_name == "":
		return
	if not switches.has(switch_name):
		var arr := switches
		arr.append(switch_name)
		switches = arr
	if not switch_meta.has(switch_name):
		switch_meta[switch_name] = {"category": category}
	elif category != "" and str(switch_meta[switch_name].get("category", "")) == "":
		switch_meta[switch_name]["category"] = category


## Registers (or updates) a variable with a declared type and default.
## Unknown types fall back to "any" (never an error — typos degrade safely).
func ensure_variable(variable_name: String, type: String = "any", default_value: Variant = null, category: String = "") -> void:
	if variable_name == "":
		return
	if not variables.has(variable_name):
		var arr := variables
		arr.append(variable_name)
		variables = arr
	var meta: Dictionary = variable_meta.get(variable_name, {})
	if meta.is_empty():
		meta = {"type": MEGlobals.valid_type_or_any(type), "category": category}
	else:
		if type != "any" and str(meta.get("type", "any")) == "any":
			meta["type"] = MEGlobals.valid_type_or_any(type)
		if category != "" and str(meta.get("category", "")) == "":
			meta["category"] = category
	if default_value != null:
		meta["type"] = MEGlobals.valid_type_or_any(str(meta.get("type", "any")))
		meta["default"] = MEGlobals.coerce_default(str(meta["type"]), default_value)
	variable_meta[variable_name] = meta


## Declares/changes a variable's type (and optionally its default).
## Returns false when the variable is not registered.
func set_variable_type(variable_name: String, type: String, default_value: Variant = null) -> bool:
	if not variables.has(variable_name):
		return false
	var meta: Dictionary = variable_meta.get(variable_name, {})
	meta["type"] = MEGlobals.valid_type_or_any(type)
	if default_value != null:
		meta["default"] = MEGlobals.coerce_default(str(meta["type"]), default_value)
	variable_meta[variable_name] = meta
	return true


func set_variable_category(variable_name: String, category: String) -> bool:
	return _set_category(variable_meta, variable_name, category)


func set_switch_category(switch_name: String, category: String) -> bool:
	return _set_category(switch_meta, switch_name, category)


func _set_category(meta: Dictionary, name_key: String, category: String) -> bool:
	if not meta.has(name_key):
		return false
	meta[name_key]["category"] = category
	return true


# --- Removal / rename (declarations only — MEProjectIndex refactors refs) ---

func remove_switch(switch_name: String) -> bool:
	if not switches.has(switch_name):
		return false
	var arr := switches
	arr.remove_at(arr.find(switch_name))
	switches = arr
	switch_meta.erase(switch_name)
	return true


func remove_variable(variable_name: String) -> bool:
	if not variables.has(variable_name):
		return false
	var arr := variables
	arr.remove_at(arr.find(variable_name))
	variables = arr
	variable_meta.erase(variable_name)
	return true


## Renames a switch declaration in place (index-preserving). Does NOT touch
## references — use MEProjectIndex.rename("switch", …) for the full refactor.
func rename_switch(old_name: String, new_name: String) -> bool:
	if new_name == "" or old_name == new_name:
		return false
	if not switches.has(old_name) or switches.has(new_name):
		return false
	var arr := switches
	arr[arr.find(old_name)] = new_name
	switches = arr
	if switch_meta.has(old_name):
		switch_meta[new_name] = switch_meta[old_name]
		switch_meta.erase(old_name)
	return true


func rename_variable(old_name: String, new_name: String) -> bool:
	if new_name == "" or old_name == new_name:
		return false
	if not variables.has(old_name) or variables.has(new_name):
		return false
	var arr := variables
	arr[arr.find(old_name)] = new_name
	variables = arr
	if variable_meta.has(old_name):
		variable_meta[new_name] = variable_meta[old_name]
		variable_meta.erase(old_name)
	return true


# --- Defaults snapshot (for the runtime) -------------------------------------

## {name: effective default} for every declared switch / variable.
func defaults_snapshot() -> Dictionary:
	var out := {}
	for name_key in switches:
		out[name_key] = get_switch_effective_default(name_key)
	return out


func variable_defaults_snapshot() -> Dictionary:
	var out := {}
	for name_key in variables:
		out[name_key] = get_variable_effective_default(name_key)
	return out


# --- Type helpers ------------------------------------------------------------

## True when `type` is one of the supported variable types.
static func is_valid_type(type: String) -> bool:
	return VARIABLE_TYPES.has(type)


## Maps unknown / legacy type names to "any" (forward compatibility).
static func valid_type_or_any(type: String) -> String:
	return type if VARIABLE_TYPES.has(type) else "any"


## Coerces a JSON/.tres-shaped default value to the declared type.
static func coerce_default(type: String, value: Variant) -> Variant:
	if value == null:
		return MEGlobals.type_zero(type)
	match type:
		"int":
			if value is int or value is float:
				return int(value)
			if value is String and value.is_valid_int():
				return int(value)
			return 0
		"float":
			if value is int or value is float:
				return float(value)
			if value is String and value.is_valid_float():
				return float(value)
			return 0.0
		"string":
			return str(value)
		"bool":
			return value if value is bool else str(value).to_lower() in ["true", "1", "yes", "on"]
		"Vector2":
			if value is Vector2:
				return value
			if value is Dictionary:
				return Vector2(float(value.get("x", 0.0)), float(value.get("y", 0.0)))
			if value is Array and value.size() == 2:
				return Vector2(float(value[0]), float(value[1]))
			return Vector2.ZERO
		_:
			return value


## The zero value for a type (used when no default is declared).
static func type_zero(type: String) -> Variant:
	match type:
		"int":
			return 0
		"float":
			return 0.0
		"string":
			return ""
		"bool":
			return false
		"Vector2":
			return Vector2.ZERO
		_:
			return null
