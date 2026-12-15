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
	await _test_default_handlers()
	await _test_builtin_dialogue()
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


# --- 7. Dialogue provider layer -------------------------------------------

func _test_timeline_graceful_skip() -> void:
	print("[timeline without Dialogic]")
	var rt: Node = MakerEvents
	rt.reset()
	var event := MEEvent.new()
	add_child(event)
	var cmd := MEShowTimelineCommand.new()
	cmd.timeline_path = "res://dialogic/timelines/missing.dtl"
	var page := MEEventPage.new()
	page.commands = [cmd]
	event.pages = [page]
	await rt.run_page_once(event, page)
	_check(true, "show timeline completed without crash (provider=%s)" % rt.resolve_dialogue_provider())
	event.queue_free()


# --- 8. Default handlers (overridable, opt-out) ---------------------------

func _test_default_handlers() -> void:
	print("[default handlers]")
	var rt: Node = MakerEvents
	rt.reset()
	# Self-contained: earlier tests left their own handlers behind; restore
	# a pristine default installation first.
	rt.remove_default_handlers()
	for action in ["play_sound", "play_music", "stop_music", "move_player",
			"move_event", "set_direction", "transfer_player", "screen_effect"]:
		if rt.has_handler(action):
			rt.unregister_handler(action)
	rt.install_default_handlers()
	_check(rt.use_default_handlers(), "defaults enabled by project setting")
	for action in ["play_sound", "play_music", "stop_music", "move_player",
			"move_event", "set_direction", "transfer_player", "screen_effect"]:
		_check(rt.has_handler(action), "default handler registered: %s" % action)

	# A game handler replaces the default; unregistering restores it.
	var seen := []
	rt.register_handler("play_sound", func(ctx, cmd) -> void: seen.append(cmd))
	var replaced: Callable = rt.get_handler("play_sound")
	_check(replaced.is_valid() and not str(replaced.get_object()).contains("MEDefaultHandlers"),
			"game handler wins over default")
	rt.unregister_handler("play_sound")
	_check(not rt.has_handler("play_sound"), "unregister leaves the slot empty (defaults do not respawn mid-run)")

	# set_default_handler(null) reinstalls the default implementation.
	rt.set_default_handler("play_sound", Callable())
	_check(rt.has_handler("play_sound"), "set_default_handler restores the default")
	rt.set_default_handler("play_sound", func(ctx, cmd) -> void: seen.append(cmd))
	_check(not str(rt.get_handler("play_sound").get_object()).contains("MEDefaultHandlers"),
			"set_default_handler installs a custom one again")

	# The default screen_effect handler actually runs (headless: fades are
	# instant, but the command must not warn/crash).
	var fade_cmd := MEScreenCommand.new()
	fade_cmd.effect = MEScreenCommand.Effect.FADE_OUT
	fade_cmd.duration = 0.01
	var page := MEEventPage.new()
	page.commands = [fade_cmd]
	var event := MEEvent.new()
	add_child(event)
	event.pages = [page]
	await rt.run_page_once(event, page)
	_check(true, "screen_effect through default handler ran")
	event.queue_free()

	# Opt-out: removing defaults leaves no handlers at all. Drop the custom
	# play_sound handler this test installed first — remove_default_handlers
	# deliberately keeps game-registered handlers.
	rt.unregister_handler("play_sound")
	rt.remove_default_handlers()
	for action in ["play_sound", "play_music", "move_player", "screen_effect"]:
		_check(not rt.has_handler(action), "opt-out removes default: %s" % action)
	rt.install_default_handlers()
	_check(rt.has_handler("play_sound"), "re-install works")


# --- 9. Built-in dialogue box ----------------------------------------------

func _test_builtin_dialogue() -> void:
	print("[built-in dialogue]")
	var rt: Node = MakerEvents
	rt.reset()
	_check(rt.resolve_dialogue_provider() == "builtin", "resolves to built-in without dialogue addons")

	var path := "res://tests/tmp_builtin_dialogue.txt"
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string("Elder: Hello, traveler.\n[Open the chest?]\n( Yes ) ( No )\n")
	file.close()

	var texts := []
	rt.text_started.connect(func(text, speaker): texts.append([text, speaker]))
	var choice_seen := []
	rt.choice_made.connect(func(variable, index): choice_seen.append([variable, index]))

	# Choice flow: the box stores the picked index into the choice variable
	# and emits choice_made. Input is simulated on the next frame.
	call_deferred("_simulate_builtin_input")
	await rt.run_timeline(path)
	_check(texts.size() >= 1 and texts[0][0] == "Hello, traveler." and texts[0][1] == "Elder",
			"built-in line parsed (speaker + text)")
	_check(texts.size() >= 2 and texts[1][0] == "Open the chest?",
			"choice prompt shown as second line")
	_check(choice_seen.size() == 1 and choice_seen[0][0] == "choice",
			"choice_made emitted with default variable")
	_check(int(rt.get_variable("choice")) == choice_seen[0][1],
			"choice index stored in the variable")

	# The lambdas below stay connected for the rest of the session (they are
	# plain Array appends); disconnecting a *different* lambda instance would
	# warn, so no disconnect happens here.
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))


## Presses the accept action and then clicks the first choice button while
## the built-in box is open (headless-safe: drives the UI directly).
func _simulate_builtin_input() -> void:
	await get_tree().create_timer(0.05).timeout
	Input.action_press("ui_accept")
	await get_tree().process_frame
	Input.action_release("ui_accept")
	# Find the runtime's built-in box layer and press its first Button.
	for i in 40:
		await get_tree().process_frame
		var rt: Node = MakerEvents
		var box := _find_first_button(rt)
		if box != null:
			box.pressed.emit()
			return


func _find_first_button(root_node: Node) -> Button:
	if root_node == null:
		return null
	for child in root_node.get_children():
		if child is Button:
			return child
		var found := _find_first_button(child)
		if found != null:
			return found
	return null
