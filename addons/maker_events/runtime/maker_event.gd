class_name MEEvent
extends Area2D
## An RPG Maker MV style event: a sensor area holding pages.
##
## Drop it in a level, give it a `CollisionShape2D`, add pages in the
## MakerEvents editor and the runtime handles the rest:
##
## - The **active page** is re-evaluated whenever any event state changes;
##   the first page from the end of the list whose conditions all match wins
##   (MV priority rule).
## - `Action Button` pages run when the player is inside the area and presses
##   the interact action (Project Settings > maker_events/input/interact_action).
## - `Player Touch` pages run when the player enters the area.
## - `Autorun` pages run immediately when they become active and repeat until
##   a condition takes them out (block with a self switch, as in MV).
## - `Parallel Process` pages loop in the background without blocking the
##   player and without locking `MakerEvents.is_busy()`.
##
## Put your player node in the `player` group so triggers can find it.

## Signals mirroring the runtime's, scoped to this event.
signal page_changed(page: MEEventPage, index: int)
signal event_started
signal event_finished(completed: bool)

@export_group("Event")

## Stable identity used for self switches and run counters. Leave empty to
## derive it from the node name (renaming the node then resets local state).
@export var event_id: String = ""

## The event's pages. Edited in the MakerEvents dock; the first page whose
## conditions all match (from the end of the array) is the active one.
@export var pages: Array[MEEventPage] = []

@export_group("")

## The MakerEvents autoload, resolved in `_ready()`.
var runtime: Node = null

## Index of the active page, -1 when no page matches.
var active_index: int = -1

var _active_page: MEEventPage = null
var _page_generation: int = 0
var _player_inside: bool = false
var _running: bool = false


func _ready() -> void:
	add_to_group("maker_events")
	runtime = get_node_or_null("/root/MakerEvents")
	body_entered.connect(_on_body_entered)
	body_exited.connect(_on_body_exited)
	if runtime != null:
		runtime.state_changed.connect(_refresh_active_page)
	_refresh_active_page()


func _exit_tree() -> void:
	# Stops any autorun/parallel loop started for the current page.
	_page_generation += 1
	if runtime != null and runtime.state_changed.is_connected(_refresh_active_page):
		runtime.state_changed.disconnect(_refresh_active_page)


# === ACTIVE PAGE ===========================================================

func _refresh_active_page() -> void:
	if runtime == null or pages.is_empty():
		return
	var res: Dictionary = runtime.resolve_active_page(pages, self)
	var new_page: MEEventPage = res.get("page")
	var new_index: int = res.get("index", -1)
	if new_page == _active_page:
		active_index = new_index
		return
	_page_generation += 1
	_active_page = new_page
	active_index = new_index
	page_changed.emit(new_page, new_index)
	runtime.page_changed.emit(self, new_page)
	_start_automatic(new_page)


## Force a re-evaluation (call after changing pages/conditions from code).
func refresh() -> void:
	_refresh_active_page()


# === TRIGGERS ==============================================================

func _physics_process(_delta: float) -> void:
	if runtime == null or _active_page == null or _running:
		return
	if _active_page.trigger != MEEventPage.Trigger.ACTION_BUTTON:
		return
	if runtime.is_busy():
		return
	var action: String = runtime.get_interact_action()
	if not InputMap.has_action(action):
		return
	if _player_inside and Input.is_action_just_pressed(action):
		start()


func _on_body_entered(body: Node) -> void:
	if not body.is_in_group("player"):
		return
	_player_inside = true
	if runtime == null or _active_page == null or _running or runtime.is_busy():
		return
	if _active_page.trigger == MEEventPage.Trigger.PLAYER_TOUCH:
		start()


func _on_body_exited(body: Node) -> void:
	if body.is_in_group("player"):
		_player_inside = false


## Runs the active page now, bypassing the busy check (used by triggers and
## by your code). Waits until the page finishes.
func start() -> void:
	if _active_page == null or runtime == null or _running:
		return
	_running = true
	event_started.emit()
	await runtime.run_page_once(self, _active_page)
	_running = false
	event_finished.emit(true)


# === AUTOMATIC TRIGGERS ====================================================

func _start_automatic(page: MEEventPage) -> void:
	if page == null or runtime == null:
		return
	var generation := _page_generation
	match page.trigger:
		MEEventPage.Trigger.AUTORUN:
			_autorun_loop(generation, page)
		MEEventPage.Trigger.PARALLEL_PROCESS:
			_parallel_loop(generation, page)
		_:
			pass


func _autorun_loop(generation: int, first_page: MEEventPage) -> void:
	var page := first_page
	while generation == _page_generation and is_instance_valid(self) and page != null:
		# Wait for other blocking events to finish first (MV behaviour).
		while runtime.is_busy() and generation == _page_generation:
			await get_tree().process_frame
		if generation != _page_generation:
			return
		await runtime.run_page_once(self, page)
		if generation != _page_generation:
			return
		await get_tree().process_frame
		if generation != _page_generation:
			return
		var res: Dictionary = runtime.resolve_active_page(pages, self)
		page = res.get("page")
		# When a different page became active, _refresh_active_page already
		# started its loop; end this one silently.
		if page != null and page != _active_page:
			return


func _parallel_loop(generation: int, first_page: MEEventPage) -> void:
	var page := first_page
	while generation == _page_generation and is_instance_valid(self) and page != null:
		await runtime.run_page_once(self, page, false)
		if generation != _page_generation:
			return
		await get_tree().process_frame


# === HELPERS ===============================================================

func get_event_key() -> String:
	if runtime != null:
		return runtime.event_key(self)
	return name


func get_active_page() -> MEEventPage:
	return _active_page
