@tool
class_name MEDtlHighlighter
extends SyntaxHighlighter
## Lightweight syntax highlighter for Dialogic `.dtl` timeline text.
##
## Recognizes (verified against Dialogic 2's text event formats):
## - `join/leave/update <name>`   — character actions
## - `label <name>` / `jump ...`  — flow control
## - `if …: / elif …: / else:`    — condition lines
## - `- choice text`              — choices
## - `[shortcodes]`               — signal, wait, and friends
## - `{expressions}`              — variable access
## - `"quoted"` names and # comments

const CHAR_COLOR := Color("7fb2e5")   # character/dialogue names
const KEYWORD_COLOR := Color("c792ea") # join/leave/jump/label/if/else
const TAG_COLOR := Color("e5b07f")    # [shortcodes]
const EXPRESSION_COLOR := Color("99e6a0") # {variables}
const CHOICE_COLOR := Color("ffd97d") # - choices
const QUOTE_COLOR := Color("d9d0a5")
const COMMENT_COLOR := Color(1, 1, 1, 0.4)

const KEYWORDS := ["join", "leave", "update", "jump", "label", "if", "elif", "else"]


func _get_line_syntax_highlighting(line: int) -> Dictionary:
	var result := {}
	var text := get_text_edit().get_line(line)
	if text.is_empty():
		return result

	var stripped := text.strip_edges()

	# Whole-line comment.
	if stripped.begins_with("#"):
		result[0] = {"color": COMMENT_COLOR}
		return result

	var search_from := 0

	# Leading keyword (join/leave/update/jump/label/if/elif/else).
	var first_word := stripped.split(" ", false)[0] if stripped != "" else ""
	if first_word != "" and _is_keyword(first_word):
		result[search_from + text.find(first_word)] = {"color": KEYWORD_COLOR}
		# Character name right after join/leave/update (blue, like dialogue).
		if first_word in ["join", "leave", "update"]:
			var after := stripped.substr(first_word.length()).strip_edges()
			if after != "":
				var name_col := text.find(after, search_from)
				result[name_col] = {"color": CHAR_COLOR}
		elif first_word == "if" or first_word == "elif":
			# Highlight the {expression} inside the condition.
			_highlight_expressions(text, result)
		search_from = text.length()

	# Choices: lines starting with "- ".
	if stripped.begins_with("- "):
		var dash_col := text.find("-")
		result[dash_col] = {"color": CHOICE_COLOR}
		result[dash_col + 2] = {"color": CHOICE_COLOR}

	# Highlight shortcodes [like_this] and {expressions} everywhere.
	_highlight_shortcodes(text, result)
	_highlight_expressions(text, result)
	_highlight_quotes(text, result)

	return result


func _is_keyword(word: String) -> bool:
	return KEYWORDS.has(word) or (word.ends_with(":") and KEYWORDS.has(word.trim_suffix(":")))


func _highlight_shortcodes(text: String, result: Dictionary) -> void:
	var open := text.find("[")
	while open >= 0:
		var close := text.find("]", open)
		if close < 0:
			break
		result[open] = {"color": TAG_COLOR}
		result[close] = {"color": TAG_COLOR}
		open = text.find("[", close + 1)


func _highlight_expressions(text: String, result: Dictionary) -> void:
	var open := text.find("{")
	while open >= 0:
		var close := text.find("}", open)
		if close < 0:
			break
		result[open] = {"color": EXPRESSION_COLOR}
		result[close] = {"color": EXPRESSION_COLOR}
		open = text.find("{", close + 1)


func _highlight_quotes(text: String, result: Dictionary) -> void:
	var open := text.find('"')
	while open >= 0:
		var close := text.find('"', open + 1)
		if close < 0:
			break
		result[open] = {"color": QUOTE_COLOR}
		result[close + 1] = {"color": QUOTE_COLOR}
		open = text.find('"', close + 1)
