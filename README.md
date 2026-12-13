# MakerEvents

> RPG Maker MV–style events for **Godot 4.7+**, with deep **Dialogic 2** integration.

**Español** | [English](#english)

---

## Español

MakerEvents lleva el sistema de eventos clásico de RPG Maker MV a Godot: eventos con **páginas**, **condiciones**, **interruptores (switches) locales y globales**, **variables**, y una lista de comandos editable desde una interfaz propia dentro del editor de Godot.

- **Interfaz estilo RPG Maker MV**: editor dockado con páginas, condiciones de página y lista de comandos (3 columnas).
- **100 % basado en recursos**: cada página, condición y comando es un `Resource` de Godot → guardado en `.tres`, versionable con git, serializable y extensible por código.
- **Plug & play**: el runtime no impone nada. El programador decide *cómo* se ejecuta cada acción (mover al jugador, reproducir un sonido, mostrar un diálogo) mediante **handlers sobrescribibles**.
- **Integración profunda con Dialogic 2**: los comandos de diálogo se escriben como **timelines de Dialogic directamente en el editor de MakerEvents** (edición de texto `.dtl` integrada, autocompletado de personajes, vista previa y arranque vía `Dialogic.start()`).

> ⚠️ Estado: desarrollo en curso. Este README se completará con capturas del editor, guía de instalación y documentación de la API.

### Estado del proyecto

- [x] Investigación y diseño de arquitectura
- [ ] Núcleo runtime (state, pages, interpreter)
- [ ] Dock del editor estilo RPG Maker MV
- [ ] Editor integrado de timelines Dialogic 2
- [ ] Proyecto de ejemplo
- [ ] Capturas de pantalla del editor

---

<a name="english"></a>
## English

MakerEvents brings the classic RPG Maker MV event system to Godot: events with **pages**, **conditions**, **local & global switches**, **variables**, and a command list edited from a custom interface inside the Godot editor.

- **RPG Maker MV–style UI**: docked editor with pages, page conditions and a 3-column command list.
- **100 % resource-based**: every page, condition and command is a Godot `Resource` → stored in `.tres`, git-friendly, serializable and extensible from code.
- **Plug & play**: the runtime enforces nothing. You decide *how* each action executes (moving the player, playing a sound, showing dialogue) through **overridable handlers**.
- **Deep Dialogic 2 integration**: dialogue commands are written as **Dialogic timelines directly inside the MakerEvents editor** (integrated `.dtl` text editing, character autocompletion, preview and start via `Dialogic.start()`).

> ⚠️ Status: work in progress. This README will be completed with editor screenshots, installation guide and API documentation.

### License

[MIT](LICENSE)
