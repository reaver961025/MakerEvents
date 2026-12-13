extends Node
## MakerEvents runtime smoke test (headless).
## Run: godot --headless --path . res://tests/runtime_test.tscn
## Prints PASS/FAIL per test and exits 1 on any failure.

var _failures := 0
var _checks := 0
var _method_calls: Array = []
var _custom_signals: Array = []


func _ready() -> void:
	await _test_state()
	await _test_active_page_rule()
	await _test_command_run_and_on_finish()
	await _test_handlers()
	await _test_jump_and_if()
	await _test_common_events()
	await _test_timeline_graceful_skip()
	print("runtime_test: %d checks, %d failures" % [_checks, _failures])
	get_tree().quit(1 if _failures > 0 else 0)


func _check(condition: bool, label: String) -> void:
	_checks += 1
	if condition:
		print("  PASS: ", label)
	else:
		_failures += 1
		print("  FAIL: ", label)


# --- 1. State ----------------------------------------------------------

func _test_state() -> void:
	print("[state]")
	var rt: Node = MakerEvents
	rt.reset()
	rt.set_switch("gate_open", true)
	_check(rt.get_switch("gate_open") == true, "switch set/get")
	rt.set_switch("gate_open", false)
	_check(rt.get_switch("gate_open") == false, "switch overwrite")
	_check(rt.get_switch("never_set") == false, "unset switch defaults false")
	rt.set_variable("gold", 50)
	_check(int(rt.get_variable("gold")) == 50, "variable set/get")
	_check(rt.get_variable("missing") == 0, "unset variable defaults 0")
	var key := "scene::event1"
	rt.set_self_switch(key, "A", true)
	_check(rt.get_self_switch(key, "A") == true, "self switch set/get")
	_check(rt.get_self_switch(key, "B") == false, "other self switch default")
	var data: Dictionary = rt.save_data()
	rt.reset()
	_check(rt.get_switch("gate_open") == false, "reset clears state")
	_check(rt.load_data(data), "load_data accepts own save")
	_check(rt.get_switch("gate_open") == false and int(rt.get_variable("gold")) == 50 \
			and rt.get_self_switch(key, "A") == true, "state restored from save")
	var bad := {"schema": 99}
	_check(not rt.load_data(bad), "load_data rejects invalid schema")


# --- 2. Active page rule (MV: later page wins when its conditions match) --

func _test_active_page_rule() -> void:
	print("[active page]")
	var rt: Node = MakerEvents
	rt.reset()
	var event := MEEvent.new()
	add_child(event)
	var p1 := MEEventPage.new()
	var p2 := MEEventPage.new()
	event.pages = [p1, p2]
	var res: Dictionary = rt.resolve_active_page(event.pages, event)
	_check(res.get("page") == p2, "no conditions -> last page wins")
	var cond := MESwitchCondition.new()
	cond.switch_name = "spoke_to_elder"
	cond.expected = true
	p2.conditions = [cond]
	res = rt.resolve_active_page(event.pages, event)
	_check(res.get("page") == p1, "condition unmet blocks page 2 -> page 1 active")
	rt.set_switch("spoke_to_elder", true)
	res = rt.resolve_active_page(event.pages, event)
	_check(res.get("page") == p2, "condition met -> page 2 active")
	event.queue_free()


# --- 3. Command run + on finish -----------------------------------------

func _on_test_method(ctx: MEContext, extra: String = "") -> void:
	_method_calls.append([ctx.event.name if ctx.event != null else "?", extra])


func _on_custom_signal(sig_name: String, args: Array) -> void:
	_custom_signals.append([sig_name, args])


func _test_command_run_and_on_finish() -> void:
	print("[commands + on finish]")
	var rt: Node = MakerEvents
	rt.reset()
	var event := MEEvent.new()
	event.name = "TestChest"
	add_child(event)

	var cmd_switch := MESwitchCommand.new()
	cmd_switch.switch_name = "chest_opened"
	cmd_switch.mode = "ON"
	var cmd_self := MESelfSwitchCommand.new()
	cmd_self.self_switch = "A"
	cmd_self.mode = "ON"
	var cmd_var := MEVariableCommand.new()
	cmd_var.variable_name = "gold"
	cmd_var.op = MEVariableCommand.Op.ADD
	cmd_var.value = 25
	var cmd_signal := MEEmitSignalCommand.new()
	cmd_signal.signal_name = "chest_looted"
	var cmd_method := MECallMethodCommand.new()
	cmd_method.target = MECallMethodCommand.Target.CUSTOM
	cmd_method.target_path = NodePath("../.")
	cmd_method.method = "_on_test_method"
	cmd_method.arguments = ["hello"]

	var page := MEEventPage.new()
	page.commands = [cmd_switch, cmd_self, cmd_var, cmd_signal, cmd_method]
	page.on_finish_self_switch = "B"
	page.on_finish_switch = "chest_lid"
	page.on_finish_switch_mode = "Toggle"
	event.pages = [page]

	MakerEvents.custom_signal.connect(_on_custom_signal)
	await rt.run_page_once(event, page)
	MakerEvents.custom_signal.disconnect(_on_custom_signal)

	_check(rt.get_switch("chest_opened") == true, "switch command ran")
	_check(rt.get_self_switch(rt.event_key(event), "A") == true, "self switch command ran")
	_check(int(rt.get_variable("gold")) == 25, "variable command ran")
	_check(rt.get_self_switch(rt.event_key(event), "B") == true, "on finish self switch applied")
	_check(rt.get_switch("chest_lid") == true, "on finish switch toggle applied")
	_check(_custom_signals.size() == 1 and _custom_signals[0][0] == "chest_looted", "emit signal fired")
	_check(_method_calls.size() == 1 and _method_calls[0][1] == "hello", "call method with args ran")

	# Active page flips because self switch A is now ON (used by next test).
	event.queue_free()


# --- 4. Handlers --------------------------------------------------------

func _test_handlers() -> void:
	print("[handlers]")
	var rt: Node = MakerEvents
	rt.reset()
	var event := MEEvent.new()
	add_child(event)
	var cmd := MEPlaySoundCommand.new()
	var page := MEEventPage.new()
	page.commands = [cmd]
	event.pages = [page]

	var played := []
	rt.register_handler("play_sound", func(ctx, c) -> void:
		played.append(c.stream))
	await rt.run_page_once(event, page)
	_check(played.is_empty(), "null stream skipped silently")

	cmd.stream = AudioStreamWAV.new()
	await rt.run_page_once(event, page)
	_check(played.size() == 1, "play_sound handler called")

	rt.unregister_handler("play_sound")
	await rt.run_page_once(event, page)
	_check(played.size() == 1, "missing handler skips without crash")
	event.queue_free()


# --- 5. Jump + If -------------------------------------------------------

func _test_jump_and_if() -> void:
	print("[jump + if]")
	var rt: Node = MakerEvents
	rt.reset()
	var event := MEEvent.new()
	add_child(event)

	var label := MELabelCommand.new()
	label.label_name = "top"
	var inc := MEVariableCommand.new()
	inc.variable_name = "loops"
	inc.op = MEVariableCommand.Op.ADD
	inc.value = 1
	var if_cmd := MEIfCommand.new()
	var cond := MEVariableCondition.new()
	cond.variable_name = "loops"
	cond.operator = MEVariableCondition.Op.LT
	cond.value = 3
	if_cmd.condition = cond
	var jump := MEJumpLabelCommand.new()
	jump.label_name = "top"
	if_cmd.then_commands = [jump]
	var end_marker := MECommentCommand.new()
	end_marker.text = "after loop"

	var page := MEEventPage.new()
	page.commands = [label, inc, if_cmd, end_marker]
	event.pages = [page]
	await rt.run_page_once(event, page)
	_check(int(rt.get_variable("loops")) == 3, "label+jump+if loop ran 3 times")
	event.queue_free()


# --- 6. Common events ---------------------------------------------------

func _test_common_events() -> void:
	print("[common events]")
	var rt: Node = MakerEvents
	rt.reset()
	var common := MECommonEvents.new()
	var ce_page := MEEventPage.new()
	ce_page.page_name = "reward"
	var give := MEVariableCommand.new()
	give.variable_name = "gems"
	give.op = MEVariableCommand.Op.SET
	give.value = 7
	ce_page.commands = [give]
	common.events = [ce_page]
	var path: String = ProjectSettings.get_setting("maker_events/common_events_path", "res://maker_events_common_events.tres")
	ResourceSaver.save(common, path)

	var event := MEEvent.new()
	add_child(event)
	var call := MECallCommonEventCommand.new()
	call.common_event_name = "reward"
	var page := MEEventPage.new()
	page.commands = [call]
	event.pages = [page]
	await rt.run_page_once(event, page)
	_check(int(rt.get_variable("gems")) == 7, "common event executed")
	event.queue_free()


# --- 7. Dialogic graceful skip ------------------------------------------

func _test_timeline_graceful_skip() -> void:
	print("[timeline without Dialogic]")
	var rt: Node = MakerEvents
	rt.reset()
	var dialogic_exists := get_tree().root.has_node("Dialogic")
	var event := MEEvent.new()
	add_child(event)
	var cmd := MEShowTimelineCommand.new()
	cmd.timeline_path = "res://dialogic/timelines/missing.dtl"
	var page := MEEventPage.new()
	page.commands = [cmd]
	event.pages = [page]
	await rt.run_page_once(event, page)
	_check(true, "show timeline completed without crash (dialogic=%s)" % dialogic_exists)
	event.queue_free()
