@tool
class_name METheme
extends RefCounted
## Central place for the editor section's look & feel (Dialogic 2 style:
## the whole editor lives in its own themed section, not in a bare dock).
##
## Colors are derived from the plugin icon: a blue brand (#2b6cb0 / #63b3ed)
## with an orange highlight (#f6ad55). Category colors tint command icons and
## the picker so the command list reads at a glance, like MV's command window.

const ACCENT := Color("#63b3ed")
const ACCENT_DARK := Color("#2b6cb0")
const HIGHLIGHT := Color("#f6ad55")
const DANGER := Color("#e57f7f")
const SUCCESS := Color("#7fd18c")

## Subtle panel background (sits on top of the editor's own panel color).
const PANEL_BG := Color(1.0, 1.0, 1.0, 0.045)
## Even subtler, for nested areas.
const PANEL_BG_SOFT := Color(1.0, 1.0, 1.0, 0.03)
## Border color for panels.
const PANEL_BORDER := Color(1.0, 1.0, 1.0, 0.09)

const CATEGORY_COLORS := {
	"Message": Color("#63b3ed"),
	"Logic": Color("#b48ead"),
	"State": Color("#e6b96f"),
	"Audio": Color("#a9dc76"),
	"Movement": Color("#66d9c4"),
	"Scene": Color("#e57f7f"),
	"Advanced": Color("#9aa0a6"),
}

const CATEGORY_ICONS := {
	"Message": "res://addons/maker_events/icons/cat_message.svg",
	"Logic": "res://addons/maker_events/icons/cat_logic.svg",
	"State": "res://addons/maker_events/icons/cat_state.svg",
	"Audio": "res://addons/maker_events/icons/cat_audio.svg",
	"Movement": "res://addons/maker_events/icons/cat_movement.svg",
	"Scene": "res://addons/maker_events/icons/cat_scene.svg",
	"Advanced": "res://addons/maker_events/icons/cat_advanced.svg",
}


## Accent tint for a category (falls back to a neutral gray).
static func category_color(category: String) -> Color:
	return CATEGORY_COLORS.get(category, Color(1, 1, 1, 0.7))


static func category_icon(category: String) -> Texture2D:
	var path: String = CATEGORY_ICONS.get(category, "")
	if path != "" and ResourceLoader.exists(path):
		return load(path)
	return null


# ========================================================================
# THEME
# ========================================================================

## Builds the Theme applied to the whole MakerEvents section. Defines
## type variations the editors reference by name:
##   MEHeader      — top header bar (PanelContainer)
##   MEPanel       — column card (PanelContainer)
##   MEPanelSoft   — nested card (PanelContainer)
##   MESection     — section header strip inside columns (PanelContainer)
##   MEStatusBar   — bottom status strip (PanelContainer)
static func build_theme() -> Theme:
	var t := Theme.new()
	t.set_type_variation("MEHeader", "PanelContainer")
	t.set_stylebox("panel", "MEHeader", _card(ACCENT_DARK.lerp(Color.BLACK, 0.35), 0.35))
	t.set_type_variation("MEPanel", "PanelContainer")
	t.set_stylebox("panel", "MEPanel", _card(PANEL_BG, 0.0))
	t.set_type_variation("MEPanelSoft", "PanelContainer")
	t.set_stylebox("panel", "MEPanelSoft", _card(PANEL_BG_SOFT, 0.0))
	t.set_type_variation("MESection", "PanelContainer")
	t.set_stylebox("panel", "MESection", _section_strip())
	t.set_type_variation("MEStatusBar", "PanelContainer")
	t.set_stylebox("panel", "MEStatusBar", _card(PANEL_BG_SOFT, 0.0, 3))
	return t


static func _card(bg: Color, border_alpha: float, radius: int = 6) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.set_corner_radius_all(radius)
	sb.border_width_bottom = 1
	sb.border_color = PANEL_BORDER if border_alpha <= 0.0 else Color(PANEL_BORDER, border_alpha)
	sb.content_margin_left = 10
	sb.content_margin_right = 10
	sb.content_margin_top = 6
	sb.content_margin_bottom = 6
	return sb


static func _section_strip() -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = PANEL_BG
	sb.set_corner_radius_all(4)
	sb.content_margin_left = 8
	sb.content_margin_right = 8
	sb.content_margin_top = 4
	sb.content_margin_bottom = 4
	return sb


# ========================================================================
# SMALL UI FACTORIES (shared by every editor view)
# ========================================================================

## A titled section inside a column: strip header + body container.
## When `expand` is true the section grows to fill the column's spare space.
static func make_section(parent: Control, title: String, accent: Color = ACCENT, expand: bool = false) -> VBoxContainer:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 4)
	if expand:
		box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	parent.add_child(box)
	var strip := PanelContainer.new()
	strip.theme_type_variation = "MESection"
	box.add_child(strip)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	strip.add_child(row)
	var dot := Label.new()
	dot.text = "▍"
	dot.modulate = accent
	row.add_child(dot)
	var label := Label.new()
	label.text = title
	label.modulate = Color(1, 1, 1, 0.85)
	row.add_child(label)
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 4)
	if expand:
		body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	box.add_child(body)
	return body


## Flat icon button used in all toolbars.
static func icon_button(text: String, tip: String, handler: Callable, accent: Color = Color(1, 1, 1, 0.75)) -> Button:
	var b := Button.new()
	b.text = text
	b.tooltip_text = tip
	b.focus_mode = Control.FOCUS_NONE
	b.flat = true
	b.modulate = accent
	b.pressed.connect(handler)
	return b


## The big, friendly empty state used when nothing is selected.
static func make_empty_state(icon_path: String, title: String, hint: String) -> Control:
	var center := CenterContainer.new()
	center.size_flags_vertical = Control.SIZE_EXPAND_FILL
	center.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	center.add_child(box)
	if icon_path != "" and ResourceLoader.exists(icon_path):
		var icon := TextureRect.new()
		icon.texture = load(icon_path)
		icon.custom_minimum_size = Vector2(48, 48)
		icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		icon.modulate = Color(1, 1, 1, 0.35)
		icon.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		box.add_child(icon)
	var title_label := Label.new()
	title_label.text = title
	title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title_label.add_theme_font_size_override("font_size", 16)
	title_label.modulate = Color(1, 1, 1, 0.8)
	box.add_child(title_label)
	var hint_label := Label.new()
	hint_label.text = hint
	hint_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint_label.custom_minimum_size = Vector2(320, 0)
	hint_label.modulate = Color(1, 1, 1, 0.5)
	box.add_child(hint_label)
	return center
