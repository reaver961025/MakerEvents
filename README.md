# MakerEvents

<p align="center">
  <img src="icon.svg" width="96" alt="MakerEvents icon"/>
</p>

> **RPG Maker MV–style events for Godot 4.7+** — pages, switches, variables and a
> command list edited from a custom RPG Maker MV interface, with deep
> **Dialogic 2** integration, **Dialogue Manager** support, a built-in
> dialogue box, ready-made default handlers and an **Agent API** for AI
> agents. 100 % resource-based and plug & play: your game decides *how*
> every action executes.

**Español** · [English](#english) · [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md)

License: [MIT](LICENSE) · Works with: Godot **4.7+** (tested on 4.7.2) · Optional dialogue: [Dialogic 2](https://github.com/dialogic-godot/dialogic) (2.0-alpha, Godot 4.5+) · [Dialogue Manager](https://github.com/nathanhoad/godot_dialogue_manager) (v4) · [Agent API para agentes IA](docs/AGENT_API.md)

---

## 🇪🇸 Español

MakerEvents lleva el sistema de eventos clásico de RPG Maker MV a Godot: eventos
con **páginas**, **condiciones**, **interruptores locales y globales**,
**variables** y una lista de comandos que se edita desde una interfaz propia
dentro del editor de Godot, con la misma filosofía que la ventana de eventos de
RPG Maker MV. Y como Dialogic 2, **todo vive en su propia sección**: una
pestaña dedicada en el panel inferior del editor, con tema visual propio.

### Cómo se ve en el editor

| | |
|---|---|
| ![Event editor](docs/images/01_event_editor.png) | |
| **Sección "MakerEvents"** (panel inferior, estilo Dialogic 2): cabecera con tema propio, pestañas, navegador de eventos de la escena, páginas numeradas (regla de prioridad de MV), condiciones, lista de comandos ◆ con iconos por categoría y formulario de parámetros. | |
| ![Command picker](docs/images/02_command_picker.png) | ![Dialogic editor](docs/images/03_dialogic_editor.png) |
| **Selector de comandos** agrupado por categorías (Mensaje, Lógica, Estado, Audio, Movimiento, Escena, Avanzado), con buscador e iconos de color. | **Editor de timelines Dialogic 2 integrado**: editas el `.dtl` real de tu proyecto dentro de la sección, con autocompletado de personajes, inserción rápida de eventos y estado de guardado. |
| ![Common events](docs/images/04_common_events.png) | ![Globals database](docs/images/05_globals_database.png) |
| **Eventos comunes** con buscador, renombrado y la misma maquinaria de comandos. | **Base de datos de interruptores y variables globales** con búsqueda y numeración (el equivalente a Sistema > Interruptores/Variables de MV). |
| ![Settings](docs/images/06_settings.png) | |
| **Pestaña Settings**: ajustes del plugin, estado de la integración con Dialogic y enlaces. | |

### Características

#### Nuevo en 2.0.0 — integridad de referencias, tipado y composición

- **Renombrar ya no rompe nada** (el bug de la 1.2.1, corregido): renombrar un
  interruptor, variable o evento común refactoriza **todas** sus referencias
  en todas las escenas y eventos comunes (`MEProjectIndex`); renombrar un
  `event_id` además **migra el progreso guardado** del evento (self switches,
  contadores, variables locales).
- **Buscar usos**: `find_usages("switch", "gate_open")` lista cada comando,
  condición y página que referencia un nombre — el dolor número uno de RPG
  Maker, resuelto. También como botón 🔍 en la pestaña de la base de datos.
- **Borrado seguro**: borrar un nombre con referencias pide confirmación (la
  API devuelve la lista de usos; `force=true` los huérfana a propósito).
- **Variables con tipo y valor por defecto** (`int`/`float`/`string`/`bool`/
  `Vector2`/`any`), categorías tipo carpeta, y `validate_project()` que
  detecta typos (nombres usados sin declarar), nombres sin usar y llamadas a
  eventos comunes inexistentes.
- **8 comandos nuevos** (28 en total): Show Choices (con rama Cancelar),
  Input Number, Input Name, Show/Hide Picture, Tint Screen persistente,
  Wait for Input y Set Local Var — todos con handler por defecto.
- **Variables locales por evento** y **herencia de páginas** (`inherits_from`,
  con `common:<name>` incluido), **eventos comunes parametrizados**
  (`arguments` + `return_variable`) y **localización** de diálogos con
  `{CLAVE}` → `tr()`.
- **Guardados con migraciones**: las partidas de la 1.2.x cargan a través de
  una cadena de migraciones registrables en vez de rechazarse (schema 2).
- **Agent API v2**: `batch()` atómico con rollback, `snapshot_files()`,
  `export_event`/`import_event` en JSON y metadatos de tipos en
  `list_globals()`.

#### Nuevo en 2.1.0 — editor visual estilo Dialogic 2

- **Timeline de comandos visual**: la lista de comandos ahora son **tarjetas
  reordenables** (widgets) con icono de color por categoría, resumen vivo y
  cuerpo plegable de parámetros (doble clic o la flecha) — clon del editor
  visual de timelines de Dialogic 2.
- **If/Else embebidos**: las ramas se renderizan anidadas con sangría y
  **marcadores "end"** que cierran cada rama, con líneas conectoras de color
  del icono del If hasta su marcador (como Dialogic conecta condiciones con
  su End Branch).
- **Drag & drop completo**: arrastra tarjetas para reordenar (los subárboles
  If viajan enteros), y arrastra botones desde el **sidebar de comandos**
  (una columna nueva con un botón por comando, agrupados por categorías
  plegables, con borde de color) hasta cualquier punto del timeline —
  incluyendo *dentro* de una rama then/else.
- **Multi-selección** con Ctrl, duplicar/borrar/mover todo con undo/redo, y
  el botón «» plega el sidebar cuando necesitas todo el ancho.
- El picker clásico de MV sigue disponible con "+ Add Command…".


- **Sección de editor propia (estilo Dialogic 2)**: todo el plugin vive en una
  pestaña dedicada del panel inferior — Event Editor, Common Events,
  Switches & Variables y Settings — con tema propio, navegador de eventos de
  la escena, lista de comandos con iconos por categoría, menú contextual y
  barra de estado.
- **Edición estilo RPG Maker MV**: páginas numeradas, condiciones de página,
  lista de comandos con sangría automática para bloques If/Else y selector de
  comandos por categorías.
- **100 % recursos de Godot**: cada página (`MEEventPage`), condición
  (`MECondition`) y comando (`MECommand`) es un `Resource` → se guarda dentro de
  tu `.tscn` o en `.tres` compartidos, versionable con git y serializable.
- **Funciona ya, y sigue siendo plug & play**: desde la 1.2.0 el runtime trae
  **handlers por defecto** (`MEDefaultHandlers`) — sonidos, música, movimiento,
  transfers y efectos de pantalla funcionan sin escribir nada. Cuando tu juego
  registra su propio handler (`register_handler()`), **el tuyo gana**; desactiva
  todos los defaults con `MakerEvents.remove_default_handlers()` o el ajuste de
  proyecto `maker_events/runtime/default_handlers`.
- **Tres sistemas de diálogo + uno propio**: el comando **Show Timeline**
  despacha a un *provider*: tu runner custom (`register_dialogue_runner()`) →
  **Dialogic 2** → **Dialogue Manager** (Nathan Hoad) → **cuadro de texto
  integrado**. Fija uno en *Project Settings → MakerEvents → dialogue/provider*
  o déjalo en `auto`. El cuadro integrado lee `.txt` simples con
  `Personaje: texto`, `[¿Abrirlo?]` y `( Sí ) ( No )` — la opción elegida queda
  en una variable (`choice` por defecto) y emite `choice_made`.
- **Integración profunda con Dialogic 2**: escribes timelines Dialogic
  directamente en la interfaz de MakerEvents (edición inline del `.dtl` real,
  autocompletado con los personajes de Dialogic, creación de timelines nuevas),
  arranque vía `Dialogic.start()` con espera de `timeline_ended`, y espejo
  automático de tus switches/variables en Dialogic (`{me_gate_open}`).
  Con **Dialogue Manager** el runtime se registra como contexto de estado:
  sus condiciones/mutaciones llaman `MakerEvents.get_switch("…")` directamente.
- **API para agentes de IA (`MEAgentAPI`)**: un único objeto GDScript
  (`addons/maker_events/api/me_agent_api.gd`, también en
  `MakerEvents.agent`) expone métodos para inspeccionar y modificar el addon
  directamente: CRUD de eventos/páginas/comandos/condiciones, eventos
  comunes, switches y variables, archivos de diálogo y validación de
  escenas — cada método devuelve `{ok, error, …}`. Ideal para integrarlo
  desde cualquier servidor MCP externo o herramienta: véase
  [docs/AGENT_API.md](docs/AGENT_API.md).
- **Eventos comunes** compartidos (`MECommonEvents`) y bases de datos globales
  (`MEGlobals`), como el database de MV.
- **Guardado fácil**: `MakerEvents.save_data()` devuelve un diccionario apto
  para JSON; tu juego escribe el archivo.

### Instalación

1. Copia la carpeta `addons/maker_events` a tu proyecto (o clona este repo,
   que ya es un proyecto de Godot de ejemplo).
2. Activa **MakerEvents** en *Project Settings → Plugins*.
   - El plugin registra el autoload `MakerEvents`, el nodo **MEEvent** y la
     sección **MakerEvents** del editor (panel inferior).
3. (Opcional) Instala [Dialogic 2](https://github.com/dialogic-godot/dialogic) para los diálogos.

### Inicio rápido

1. Añade un nodo **MEEvent** a tu escena y dale un `CollisionShape2D`.
2. Pon tu jugador en el grupo `player` y añade la acción de input
   `interact` (configurable en *Project Settings → MakerEvents*).
3. Abre la sección **MakerEvents** (pestaña del panel inferior, junto a
   *Output/Debugger*; o pulsa *Open in MakerEvents Editor* en el inspector del evento).
4. Crea páginas, asigna condiciones (switch, self switch A–D, variable,
   método propio) y compón la lista de comandos con el selector.
5. Ejecuta la escena e interactúa.

### El patrón plug & play (para programadores)

Los comandos solo describen *qué* hacer. Desde la 1.2.0, los **handlers por
defecto** ya lo hacen todo funcionar; el día que quieras tus propias reglas,
tú registras *cómo* y tu handler reemplaza al default:

```gdscript
# Cualquier script de tu juego (por ejemplo un autoload):
func _ready() -> void:
    # Esto REEMPLAZA el handler por defecto de play_sound:
    MakerEvents.register_handler("play_sound", _play_sound)
    # Restaura el default cuando quieras:
    # MakerEvents.set_default_handler("play_sound", Callable())

func _play_sound(ctx: MEContext, cmd: MECommand) -> void:
    # Tus reglas: buses, pooling, audio posicional…
    var p := AudioStreamPlayer.new()
    p.stream = cmd.stream
    add_child(p)
    p.play()
    if cmd.wait_for_end:
        await p.finished
        p.queue_free()
```

Handlers disponibles: `play_sound`, `play_music`, `stop_music`,
`move_player`, `set_direction`, `move_event`, `transfer_player`,
`screen_effect`. Los comandos de Estado (switches, variables, self switches),
Lógica (If, Label/Jump, Wait, Common Events), Call Method, Emit Signal y Show
Timeline funcionan sin handlers.

Los métodos que escribas también reciben el contexto (`ctx.event`, `ctx.page`,
`ctx.player`, estado completo), así que tus comandos `Call Method` pueden hacer
lo que necesites — incluso ser asíncronos.

### Escribir diálogos desde el addon

**Con Dialogic 2** (detectado automáticamente):

1. Añade un comando **Show Timeline** en la pestaña *Event Editor*.
2. En *Parameters* escribe el timeline en el editor integrado (o pulsa un
   botón de inserción: Join, If, Choice, Jump, Signal, Wait…).
3. Pulsa **Save timeline**: se crea `res://dialogic/timelines/<nombre>.dtl`
   real en tu proyecto y Dialogic lo reconoce al instante.

En runtime el comando llama a `Dialogic.start()` y espera
`Dialogic.timeline_ended`, bloqueando el resto del evento. Además, tus
switches y variables se reflejan en Dialogic con el prefijo `me_`, así que un
timeline puede hacer:

```
if {me_gate_open}:
	La puerta está abierta. ¡Pasa!
else:
	La puerta está cerrada con llave.
```

**Con Dialogue Manager** (Nathan Hoad): el comando carga el recurso
`.dialogue`, lo pasa a su globo (`show_dialogue_balloon`) y espera
`dialogue_ended`. El runtime se registra como contexto de estado, así que las
condiciones y mutaciones de tus diálogos pueden hacer:

```
~ greeting
- when MakerEvents.get_switch("met_elder") == false
    Elder: ¿Primera vez por aquí?
- do MakerEvents.set_switch("met_elder", true)
Elder: Cuídate por el bosque.
```

**Sin ningún addon de diálogo**: el **cuadro de texto integrado** lee `.txt`
sencillos:

```
Elder: Bienvenido, viajero.
[¿Quieres abrir el cofre?]
( Sí ) ( No )
```

Cada línea espera la acción *interact*; la opción elegida se guarda en la
variable global `choice` y emite `choice_made(variable, index)` — enlázala con
un comando **If** para ramificar.

El **badge del editor** ("runs via …") te dice en todo momento qué sistema
ejecutará el archivo según su extensión (`.dtl` / `.dialogue` / `.txt`) y el
ajuste del proveedor.

### Agentes de IA (`MEAgentAPI`)

Un único objeto expone la API completa para herramientas externas (servidores
MCP de terceros, editores, CI). En GDScript:

```gdscript
var api := MakerEvents.agent          # o MEAgentAPI.new()
api.create_event("res://levels/forest.tscn", "ev_chest", {"x": 320, "y": 180})
api.add_page("res://levels/forest.tscn", "ev_chest", {"trigger": "Action Button"})
api.add_command("res://levels/forest.tscn", "ev_chest", 0, {
    "class": "MESwitchCommand",
    "parameters": {"switch_name": "chest_opened", "mode": "ON"},
})
api.upsert_global("switch", "chest_opened", false)
```

Cada método devuelve `{ok, error, …}` y valida sus entradas; las clases y
parámetros disponibles se descubren con `api.list_commands()` /
`api.list_conditions()`. Referencia completa con todos los métodos en
[docs/AGENT_API.md](docs/AGENT_API.md).

### Comandos incluidos (v1)

| Categoría | Comandos |
| --- | --- |
| **Message** | Show Timeline (Dialogic 2 · Dialogue Manager · cuadro integrado) |
| **Logic** | If/Else, Label, Jump to Label, Wait, Call Common Event, Call Method, Comment |
| **State** | Switch, Self Switch (A–D), Variable (set/+−×÷%/random) |
| **Audio** | Play Sound, Play Music, Stop Music *(defaults incluidos, reemplazables)* |
| **Movement** | Move Player, Set Direction, Move Event *(defaults incluidos, reemplazables)* |
| **Scene** | Transfer Player, Screen Effect *(defaults incluidos, reemplazables)* |
| **Advanced** | Emit Signal, Call Method |

### Comandos personalizados

```gdscript
@tool
class_name METeleportPoofCommand
extends MECommand

@export var target: Vector2 = Vector2.ZERO

func command_name() -> String: return "Teleport Poof"
static func category() -> String: return "Movement"
func summary() -> String: return "Poof → %s" % target

func execute(ctx: MEContext) -> void:
    # Tu implementación, con await si lo necesitas.
    ctx.event.global_position = target
```

Aparecerá solo en el selector de comandos y su formulario de parámetros se
genera a partir de sus propiedades exportadas.

### Guardar / cargar

```gdscript
var data := MakerEvents.save_data()          # Dictionary apto para JSON
if not MakerEvents.load_data(data):
    push_warning("Datos de eventos inválidos")
```

### Proyecto de ejemplo y pruebas

Este repositorio **es** un proyecto de Godot: ábrelo y ejecuta
`examples/main.tscn` (aldea con cofre, elder y puerta). Los handlers de demo
(`examples/demo_handlers.gd`) son **opcionales** desde la 1.2.0: los defaults
del runtime ya hacen funcionar la demo — ese archivo es ahora la referencia
para escribir los tuyos.

```bash
# Comprobación de compilación (93 checks, headless)
godot --headless --path . --script res://tests/compile_check.gd
# Smoke test del runtime (71 checks)
godot --headless --path . res://tests/runtime_test.tscn
# Battery de la Agent API (137 checks)
godot --headless --path . res://tests/agent_api_test.tscn
# Timeline visual estilo Dialogic (28 checks)
godot --headless --path . res://tests/visual_timeline_test.tscn
# Smoke del panel completo del editor (6 checks)
godot --headless --path . --script res://tests/panel_smoke_test.gd
```

---

<a name="english"></a>
## 🇬🇧 English

MakerEvents brings the classic RPG Maker MV event system to Godot: events with
**pages**, **conditions**, **local & global switches**, **variables** and a
command list edited from a custom interface inside the Godot editor, following
the same philosophy as RPG Maker MV's event window. And like Dialogic 2,
**everything lives in its own section**: a dedicated tab in the editor's
bottom panel, with its own theme.

### What it looks like

| | |
|---|---|
| ![Event editor](docs/images/01_event_editor.png) | |
| **The "MakerEvents" section** (bottom panel, Dialogic 2 style): themed header, tabs, an in-scene event browser, numbered pages (MV priority rule), conditions, a ◆ command list with per-category icons and a parameter form. | |
| ![Command picker](docs/images/02_command_picker.png) | ![Dialogic editor](docs/images/03_dialogic_editor.png) |
| **Command picker** grouped by category (Message, Logic, State, Audio, Movement, Scene, Advanced) with search and colored icons. | **Integrated Dialogic 2 timeline editor**: edit your project's real `.dtl` inside the section, with character autocompletion, quick-insert buttons and save state. |
| ![Common events](docs/images/04_common_events.png) | ![Globals database](docs/images/05_globals_database.png) |
| **Common events** with search, renaming and the same command machinery. | **Project-wide switches & variables database** with search and numbering (the equivalent of MV's System → Switches/Variables). |
| ![Settings](docs/images/06_settings.png) | |
| **Settings tab**: plugin settings, Dialogic integration status and links. | |

### Features

#### New in 2.0.0 — reference integrity, typing and composition

- **Renaming no longer breaks anything** (the 1.2.1 bug, fixed): renaming a
  switch, variable or common event refactors **every** reference across all
  scenes and common events (`MEProjectIndex`); renaming an `event_id` also
  **migrates the event's saved progress** (self switches, run counters,
  local vars).
- **Find usages**: `find_usages("switch", "gate_open")` lists every command,
  condition and page referencing a name — RPG Maker's #1 pain, solved. Also
  a 🔍 button in the globals database tab.
- **Safe deletes**: deleting a referenced name asks first (the API returns
  the usage list; `force=true` orphans them on purpose).
- **Typed variables with defaults** (`int`/`float`/`string`/`bool`/
  `Vector2`/`any`), folder-like categories, and `validate_project()` which
  flags typos (used-but-undeclared names), unused names and calls to missing
  common events.
- **8 new commands** (28 total): Show Choices (with cancel branch),
  Input Number, Input Name, Show/Hide Picture, persistent Tint Screen,
  Wait for Input and Set Local Var — all with default handlers.
- **Event-scoped local variables** and **page inheritance** (`inherits_from`,
  including `common:<name>`), **parametrized common events** (`arguments` +
  `return_variable`) and dialogue **localization** via `{KEY}` → `tr()`.
- **Migrating saves**: 1.2.x saves load through a registrable migration
  chain instead of being rejected (schema 2).
- **Agent API v2**: atomic `batch()` with rollback, `snapshot_files()`,
  JSON `export_event`/`import_event` and type metadata in `list_globals()`.

#### New in 2.1.0 — Dialogic 2 style visual editor

- **Visual command timeline**: the command list is now **reorderable widget
  cards** with category-tinted icons, live summaries and foldable parameter
  bodies (double-click or the fold arrow) — a clone of Dialogic 2's visual
  timeline editor, applied to RPG Maker events.
- **Embedded If/Else**: branches render nested with indentation and **"end"
  markers** closing each branch, with category-colored connector lines from
  the If card's icon to its marker (like Dialogic ties conditions to their
  End Branch).
- **Full drag & drop**: drag cards to reorder (If subtrees travel whole),
  and drag buttons from the **command sidebar** (a new column with one
  button per command, grouped in collapsible categories with color-coded
  left borders) anywhere on the timeline — including *inside* a then/else
  branch.
- **Multi-select** with Ctrl, duplicate/delete/move all undoable, and the
  "»" toggle collapses the sidebar when you need full width.
- The classic MV picker remains available via "+ Add Command…".


- **A dedicated editor section (Dialogic 2 style)**: the whole plugin lives in
  one bottom-panel tab — Event Editor, Common Events, Switches & Variables and
  Settings — with its own theme, an in-scene event browser, a command list
  with per-category icons, a context menu and a status bar.
- **RPG Maker MV–style editing**: numbered pages, page conditions, an
  auto-indented command list and a categorized command picker.
- **100 % Godot Resources**: every page (`MEEventPage`), condition
  (`MECondition`) and command (`MECommand`) is a `Resource` → stored in your
  `.tscn` or shared `.tres` files, git-friendly and serializable.
- **Works out of the box, still plug & play**: since 1.2.0 the runtime ships
  **default handlers** (`MEDefaultHandlers`) — sounds, music, movement,
  transfers and screen effects just work. The moment your game registers its
  own (`register_handler()`), **yours wins**; disable all defaults with
  `MakerEvents.remove_default_handlers()` or the project setting
  `maker_events/runtime/default_handlers`.
- **Three dialogue systems + your own**: the **Show Timeline** command
  dispatches to a provider: your custom runner
  (`register_dialogue_runner()`) → **Dialogic 2** → **Dialogue Manager**
  (Nathan Hoad) → **built-in text box**. Pin one in *Project Settings →
  MakerEvents → dialogue/provider* or leave it on `auto`. The built-in box
  reads plain `.txt` with `Speaker: text`, `[Open it?]` and `( Yes ) ( No )`
  options — the picked choice lands in a variable (`choice` by default) and
  emits `choice_made`.
- **Deep Dialogic 2 integration**: write Dialogic timelines directly inside
  the MakerEvents interface (inline editing of the real `.dtl`, autocompletion
  from Dialogic's characters, timeline creation), execution via
  `Dialogic.start()` awaiting `timeline_ended`, and automatic mirroring of
  your switches/variables into Dialogic (`{me_gate_open}`). With **Dialogue
  Manager**, the runtime registers itself as a state context, so dialogue
  conditions and mutations call `MakerEvents.get_switch("…")` directly.
- **AI agent API (`MEAgentAPI`)**: one GDScript object
  (`addons/maker_events/api/me_agent_api.gd`, also at `MakerEvents.agent`)
  exposing methods to inspect and modify the addon directly: CRUD over
  events/pages/commands/conditions, common events, switches & variables,
  dialogue files and scene validation — every method returns an
  `{ok, error, …}` envelope. Designed to be driven by any external MCP
  server or tool: see [docs/AGENT_API.md](docs/AGENT_API.md).
- **Common events** (`MECommonEvents`) and global databases (`MEGlobals`),
  like MV's database.
- **Easy saving**: `MakerEvents.save_data()` returns a JSON-safe dictionary;
  your game owns the file.

### Installation

1. Copy `addons/maker_events` into your project (or clone this repo — it is
   already a working Godot demo project).
2. Enable **MakerEvents** in *Project Settings → Plugins*.
   - The plugin registers the `MakerEvents` autoload, the **MEEvent** node and
     the **MakerEvents** editor section (bottom panel).
3. (Optional) Install [Dialogic 2](https://github.com/dialogic-godot/dialogic) for dialogue.

### Quick start

1. Add an **MEEvent** node to your scene and give it a `CollisionShape2D`.
2. Put your player in the `player` group and add the `interact` input action
   (configurable in *Project Settings → MakerEvents*).
3. Open the **MakerEvents** section (a bottom-panel tab next to
   *Output/Debugger*; or click *Open in MakerEvents Editor* in the event's
   inspector).
4. Create pages, assign conditions (switch, self switch A–D, variable, your
   own method) and build the command list with the picker.
5. Run the scene and interact.

### The plug & play pattern (for programmers)

Commands only describe *what* to do. Since 1.2.0 the **default handlers**
already make everything work; the day you want your own rules you register
*how* — and your handler replaces the default:

```gdscript
# Any script in your game (e.g. an autoload):
func _ready() -> void:
    # This REPLACES the default play_sound handler:
    MakerEvents.register_handler("play_sound", _play_sound)
    # Restore the default whenever you like:
    # MakerEvents.set_default_handler("play_sound", Callable())

func _play_sound(ctx: MEContext, cmd: MECommand) -> void:
    # Your rules: buses, pooling, positional audio…
    var p := AudioStreamPlayer.new()
    p.stream = cmd.stream
    add_child(p)
    p.play()
    if cmd.wait_for_end:
        await p.finished
        p.queue_free()
```

Available handlers: `play_sound`, `play_music`, `stop_music`, `move_player`,
`set_direction`, `move_event`, `transfer_player`, `screen_effect`. State
commands (switches, variables, self switches), Logic (If, Label/Jump, Wait,
Common Events), Call Method, Emit Signal and Show Timeline work without
handlers.

Your own methods also receive the context (`ctx.event`, `ctx.page`,
`ctx.player`, full state), so `Call Method` commands can do anything you need
— including awaiting coroutines.

### Writing dialogue from the addon

**With Dialogic 2** (detected automatically):

1. Add a **Show Timeline** command in the *Event Editor* tab.
2. Write the timeline in the integrated editor under *Parameters* (or use the
   quick-insert buttons: Join, If, Choice, Jump, Signal, Wait…).
3. Hit **Save timeline**: a real `res://dialogic/timelines/<name>.dtl` is
   created in your project and Dialogic picks it up instantly.

At runtime the command calls `Dialogic.start()` and waits for
`Dialogic.timeline_ended`, blocking the rest of the event. Your switches and
variables are mirrored into Dialogic with a `me_` prefix, so a timeline can do:

```
if {me_gate_open}:
	The gate is open. Come through!
else:
	The gate is locked.
```

**With Dialogue Manager** (Nathan Hoad): the command loads the `.dialogue`
resource, hands it to its balloon (`show_dialogue_balloon`) and awaits
`dialogue_ended`. The runtime registers itself as a state context, so your
dialogue conditions and mutations can do:

```
~ greeting
- when MakerEvents.get_switch("met_elder") == false
    Elder: First time here?
- do MakerEvents.set_switch("met_elder", true)
Elder: Stay safe in the woods.
```

**With no dialogue addon at all**: the **built-in text box** reads plain
`.txt` files:

```
Elder: Welcome, traveler.
[Do you want to open it?]
( Yes ) ( No )
```

Each line waits for the *interact* action; the picked option is stored in the
global `choice` variable and emits `choice_made(variable, index)` — chain an
**If** command on it to branch.

The editor badge ("runs via …") always tells you which system will run the
file based on its extension (`.dtl` / `.dialogue` / `.txt`) and the provider
setting.

### AI agents (`MEAgentAPI`)

One object exposes the full API for external tools (third-party MCP servers,
editors, CI). From GDScript:

```gdscript
var api := MakerEvents.agent          # or MEAgentAPI.new()
api.create_event("res://levels/forest.tscn", "ev_chest", {"x": 320, "y": 180})
api.add_page("res://levels/forest.tscn", "ev_chest", {"trigger": "Action Button"})
api.add_command("res://levels/forest.tscn", "ev_chest", 0, {
    "class": "MESwitchCommand",
    "parameters": {"switch_name": "chest_opened", "mode": "ON"},
})
api.upsert_global("switch", "chest_opened", false)
```

Every method returns `{ok, error, …}` and validates its inputs; available
classes and parameters are discovered with `api.list_commands()` /
`api.list_conditions()`. Full reference in
[docs/AGENT_API.md](docs/AGENT_API.md).

### Built-in commands (v1)

| Category | Commands |
| --- | --- |
| **Message** | Show Timeline (Dialogic 2 · Dialogue Manager · built-in box) |
| **Logic** | If/Else, Label, Jump to Label, Wait, Call Common Event, Call Method, Comment |
| **State** | Switch, Self Switch (A–D), Variable (set/+−×÷%/random) |
| **Audio** | Play Sound, Play Music, Stop Music *(defaults included, replaceable)* |
| **Movement** | Move Player, Set Direction, Move Event *(defaults included, replaceable)* |
| **Scene** | Transfer Player, Screen Effect *(defaults included, replaceable)* |
| **Advanced** | Emit Signal, Call Method |

### Custom commands

```gdscript
@tool
class_name METeleportPoofCommand
extends MECommand

@export var target: Vector2 = Vector2.ZERO

func command_name() -> String: return "Teleport Poof"
static func category() -> String: return "Movement"
func summary() -> String: return "Poof → %s" % target

func execute(ctx: MEContext) -> void:
    # Your implementation; use await if you need it.
    ctx.event.global_position = target
```

It shows up in the command picker automatically and its parameter form is
generated from its exported properties.

### Save / load

```gdscript
var data := MakerEvents.save_data()          # JSON-safe Dictionary
if not MakerEvents.load_data(data):
    push_warning("Invalid events save data")
```

### Example project & tests

This repository **is** a Godot project: open it and run
`examples/main.tscn` (a tiny village with a chest, an elder and a gate). The
demo handlers (`examples/demo_handlers.gd`) are **optional** since 1.2.0 —
the runtime's defaults already run the demo; that file is now the reference
for writing your own.

```bash
# Compile check (93 checks, headless)
godot --headless --path . --script res://tests/compile_check.gd
# Runtime smoke test (71 checks)
godot --headless --path . res://tests/runtime_test.tscn
# Agent API battery (137 checks)
godot --headless --path . res://tests/agent_api_test.tscn
# Dialogic-style visual timeline (28 checks)
godot --headless --path . res://tests/visual_timeline_test.tscn
# Full editor panel smoke (6 checks)
godot --headless --path . --script res://tests/panel_smoke_test.gd
```

### Acknowledgements

Inspired by the event systems of RPG Maker MV and by
[Kitchen Events](https://spritekitchen.com/blog/kitchen-events-godot-rpg-events/)
(Sprite Kitchen) — a different architecture, but a great reference for what
RPG Maker events in Godot can feel like. Dialogue powered by
[Dialogic 2](https://github.com/dialogic-godot/dialogic) and compatible with
[Dialogue Manager](https://github.com/nathanhoad/godot_dialogue_manager).

## License

[MIT](LICENSE)
