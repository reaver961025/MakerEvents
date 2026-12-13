@tool
class_name MECommonEvents
extends Resource
## Shared event pages callable from any event (like RPG Maker MV's common events).
##
## Stored as a single `.tres` file (by default `res://maker_events_common_events.tres`,
## configurable in Project Settings). Each entry is a plain [MEEventPage]:
## its conditions are ignored and its command list runs inside the caller's
## context (self switches belong to the calling event, as in MV).

## The shared pages, callable by name via `MECallCommonEventCommand`.
@export var events: Array[MEEventPage] = []


func find_page(page_name: String) -> MEEventPage:
	for page in events:
		if page != null and page.page_name == page_name:
			return page
	return null


func get_page_names() -> PackedStringArray:
	var names := PackedStringArray()
	for page in events:
		if page != null:
			names.append(page.page_name)
	return names
