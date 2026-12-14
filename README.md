# MakerEvents

<p align="center">
  <img src="icon.svg" width="96" alt="MakerEvents icon"/>
</p>

> **RPG Maker MV–style events for Godot 4.7+** — pages, switches, variables and a
> command list edited from a custom RPG Maker MV interface, with deep
> **Dialogic 2** integration. 100 % resource-based and plug & play: your game
> decides *how* every action executes.

**Español** · [English](#english) · [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md)

License: [MIT](LICENSE) · Works with: Godot **4.7+** (tested on 4.7.2) · Optional: [Dialogic 2](https://github.com/dialogic-godot/dialogic) (2.0-alpha, Godot 4.5+)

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
- **Plug & play de verdad**: el runtime no trae ninguna implementación de
  gameplay. Tú registras *handlers* y decides cómo se reproduce un sonido, cómo
  se mueve el jugador o cómo se hace un fundido. Sin handler registrado, el
  comando se salta con un aviso claro — nunca rompe tu juego.
- **Integración profunda con Dialogic 2**: escribes timelines Dialogic
  directamente en la interfaz de MakerEvents (edición inline del `.dtl` real,
  autocompletado con los personajes de Dialogic, creación de timelines nuevas),
  arranque vía `Dialogic.start()` con espera de `timeline_ended`, y espejo
  automático de tus switches/variables en Dialogic (`{me_gate_open}`).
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

Los comandos solo describen *qué* hacer. Tú registras *cómo*:

```gdscript
# Cualquier script de tu juego (por ejemplo un autoload):
func _ready() -> void:
    MakerEvents.register_handler("play_sound", _play_sound)
    MakerEvents.register_handler("move_player", _move_player)
    MakerEvents.register_handler("transfer_player", _transfer_player)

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

### Escribir diálogos con Dialogic 2 desde el addon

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

Sin Dialogic instalado el comando se degrada con elegancia (aviso y salto), o
usa tu propio runner registrado con `MakerEvents.register_dialogue_runner()`.

### Comandos incluidos (v1)

| Categoría | Comandos |
| --- | --- |
| **Message** | Show Timeline (Dialogic 2) |
| **Logic** | If/Else, Label, Jump to Label, Wait, Call Common Event, Call Method, Comment |
| **State** | Switch, Self Switch (A–D), Variable (set/+−×÷%/random) |
| **Audio** | Play Sound, Play Music, Stop Music *(handlers)* |
| **Movement** | Move Player, Set Direction, Move Event *(handlers)* |
| **Scene** | Transfer Player, Screen Effect *(handlers)* |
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
están en `examples/demo_handlers.gd`.

```bash
# Comprobación de compilación (headless)
godot --headless --path . --script res://tests/compile_check.gd
# Smoke test del runtime (27 checks)
godot --headless --path . res://tests/runtime_test.tscn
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

- **A dedicated editor section (Dialogic 2 style)**: the whole plugin lives in
  one bottom-panel tab — Event Editor, Common Events, Switches & Variables and
  Settings — with its own theme, an in-scene event browser, a command list
  with per-category icons, a context menu and a status bar.
- **RPG Maker MV–style editing**: numbered pages, page conditions, an
  auto-indented command list and a categorized command picker.
- **100 % Godot Resources**: every page (`MEEventPage`), condition
  (`MECondition`) and command (`MECommand`) is a `Resource` → stored in your
  `.tscn` or shared `.tres` files, git-friendly and serializable.
- **Truly plug & play**: the runtime ships no gameplay implementations. You
  register *handlers* and decide how a sound plays, how the player moves or
  how a fade renders. Without a handler the command skips with a clear
  warning — it never breaks your game.
- **Deep Dialogic 2 integration**: write Dialogic timelines directly inside
  the MakerEvents interface (inline editing of the real `.dtl`, autocompletion
  from Dialogic's characters, timeline creation), execution via
  `Dialogic.start()` awaiting `timeline_ended`, and automatic mirroring of
  your switches/variables into Dialogic (`{me_gate_open}`).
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

Commands only describe *what* to do. You register *how*:

```gdscript
# Any script in your game (e.g. an autoload):
func _ready() -> void:
    MakerEvents.register_handler("play_sound", _play_sound)
    MakerEvents.register_handler("move_player", _move_player)
    MakerEvents.register_handler("transfer_player", _transfer_player)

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

### Writing Dialogic 2 dialogue from the addon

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

Without Dialogic installed the command degrades gracefully (warning and skip),
or uses your own runner registered with
`MakerEvents.register_dialogue_runner()`.

### Built-in commands (v1)

| Category | Commands |
| --- | --- |
| **Message** | Show Timeline (Dialogic 2) |
| **Logic** | If/Else, Label, Jump to Label, Wait, Call Common Event, Call Method, Comment |
| **State** | Switch, Self Switch (A–D), Variable (set/+−×÷%/random) |
| **Audio** | Play Sound, Play Music, Stop Music *(handlers)* |
| **Movement** | Move Player, Set Direction, Move Event *(handlers)* |
| **Scene** | Transfer Player, Screen Effect *(handlers)* |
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
demo handlers live in `examples/demo_handlers.gd`.

```bash
# Compile check (headless)
godot --headless --path . --script res://tests/compile_check.gd
# Runtime smoke test (27 checks)
godot --headless --path . res://tests/runtime_test.tscn
```

### Acknowledgements

Inspired by the event systems of RPG Maker MV and by
[Kitchen Events](https://spritekitchen.com/blog/kitchen-events-godot-rpg-events/)
(Sprite Kitchen) — a different architecture, but a great reference for what
RPG Maker events in Godot can feel like. Dialogue powered by
[Dialogic 2](https://github.com/dialogic-godot/dialogic).

## License

[MIT](LICENSE)
