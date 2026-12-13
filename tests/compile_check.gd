extends SceneTree
## Compile check: loads every MakerEvents script and instantiates every
## command/condition resource class. Run headless:
##   godot --headless --path . --script res://tests/compile_check.gd
## Exits with code 1 on failure.

func _init() -> void:
	var failures := 0
	var checked := 0
	var files := _collect("res://addons/maker_events")
	for path in files:
		if not path.ends_with(".gd"):
			continue
		checked += 1
		var script = load(path)
		if script == null or not (script as Script).can_instantiate():
			print("LOAD FAIL: ", path)
			failures += 1
	# Instantiate all resource classes that ship with the addon.
	var instantiate_paths := _collect("res://addons/maker_events/resources")
	for path in instantiate_paths:
		if not path.ends_with(".gd"):
			continue
		var script = load(path)
		if script == null:
			continue
		var base = script.get_base_script()
		var extends_resource := false
		var walk = script
		while walk != null:
			var bn: String = str(walk.get_instance_base_type())
			if bn == "Resource":
				extends_resource = true
				break
			walk = walk.get_base_script()
		if not extends_resource:
			continue
		checked += 1
		var inst = script.new()
		if inst == null:
			print("NEW FAIL: ", path)
			failures += 1
		elif inst is MECommand and str(inst).find("<") >= 0:
			pass
	print("compile_check: %d checks, %d failures" % [checked, failures])
	quit(1 if failures > 0 else 0)


func _collect(dir_path: String) -> PackedStringArray:
	var out := PackedStringArray()
	var dir := DirAccess.open(dir_path)
	if dir == null:
		return out
	dir.list_dir_begin()
	var entry := dir.get_next()
	while entry != "":
		var full := dir_path.path_join(entry)
		if dir.current_is_dir():
			if not entry.begins_with("."):
				out.append_array(_collect(full))
		else:
			out.append(full)
		entry = dir.get_next()
	dir.list_dir_end()
	return out
