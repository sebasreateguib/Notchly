# Notchy

Mi propia versión de una app que convierte el notch del MacBook en una "Dynamic Island".
Referencias: [boring.notch](https://github.com/TheBoredTeam/boring.notch), Droppy, Canopy.
Segunda fase: notificaciones y aprobaciones de agentes de IA (estilo [Coucou](https://github.com/Louis-CFM/coucou)).

> **Prioridades, en orden:**
> 1. **Animaciones premium** del notch (base de todo: lo demás es contenido que vive dentro).
> 2. **Música sonando ahora** (carátula, título, progreso, controles).
> 3. **Agentes de IA** (logo animado del agente en uso, notificaciones, el proceso paso a paso,
>    permisos desde el notch, información de la sesión actual).
> 4. **Calendario y shelf de archivos** (como en boring.notch).
> 5. **Carátula a pantalla completa en la pantalla bloqueada**, con controles de música.
>
> Portapapeles, HUD de volumen y demás quedan como extras posteriores.

---

## 0. Desarrollo

```sh
brew install xcodegen cmake       # una sola vez
git submodule update --init       # baja mediaremote-adapter (música)
xcodegen                          # genera Notchy.xcodeproj desde project.yml
open Notchy.xcodeproj             # y Cmd + R
```

La música usa [mediaremote-adapter](https://github.com/ungive/mediaremote-adapter) (BSD-3), como
submódulo en `Vendor/`. Se compila desde el código fuente en cada build
(`tools/build-mediaremote-adapter.sh`). Si falta, la app compila igual pero sin música.

`Notchy.xcodeproj` no se sube al repo: la fuente es `project.yml`. Si agregas archivos, vuelve a
correr `xcodegen`. Para cerrar la app: icono de cápsula en la barra de menú → "Salir de Notchy".

---

## 1. Stack

| Capa | Tecnología | Por qué |
|---|---|---|
| Lenguaje | Swift 5.10+ / 6 | Nativo |
| UI | SwiftUI | Animaciones declarativas, springs, `matchedGeometryEffect`, `keyframeAnimator` |
| Ventana | AppKit (`NSPanel`) | SwiftUI solo no puede posicionar una ventana sobre la barra de menú |
| IDE | Xcode 16+ | Compilar, firmar, Instruments |
| Target | macOS 14+ | Da acceso a `.smooth`, `.snappy`, `.bouncy`, `phaseAnimator`, `keyframeAnimator`, `@Observable` |
| Paquetes (opcionales) | `KeyboardShortcuts`, `Defaults`, `Sparkle` | Atajos, preferencias, auto-update |
| Referencia | [DynamicNotchKit](https://github.com/MrKai77/DynamicNotchKit) | Para estudiar cómo resuelve ventana y posicionamiento |

> Los valores reales de boring.notch (ventana, forma, springs, hover) ya están verificados en
> [`docs/referencias/boring-notch.md`](docs/referencias/boring-notch.md). Droppy se estudia solo
> por video, sin tocar su código.

---

## 2. Arquitectura base

```
Notchy/
├── App/                 # NotchyApp.swift, AppDelegate, menú de la barra
├── Window/              # NotchPanel (NSPanel), NotchWindowController, ScreenObserver
├── Notch/
│   ├── NotchShape.swift         # Shape con radios animables
│   ├── NotchViewModel.swift     # estado: closed / peek / open + tamaños
│   ├── NotchContainerView.swift # contenedor animado
│   └── Animations.swift         # todos los springs y timings centralizados
├── Activities/          # contenido: música, batería, calendario, shelf, agentes
├── Services/            # MediaService, BatteryService, AgentSocketServer...
└── Settings/
```

Regla: **todos los valores de animación viven en `Animations.swift`.** Así se afinan en un solo lugar.

---

## 3. Plan de animaciones (prioridad)

### 3.1 Técnicas clave

1. **Ventana fija y grande, forma animada adentro.**
   Nunca se anima el `frame` del `NSPanel`: es lo que hace que se sienta tosco. La ventana
   tiene el tamaño máximo (notch abierto + margen de sombra), es transparente, y solo se anima
   la `Shape` de SwiftUI dentro. Fuera de la forma, `ignoresMouseEvents` o `hitTest` para no
   bloquear clics en otras apps.
2. **`NotchShape` con radios animables.**
   `Shape` propia con `animatableData` (`AnimatablePair`) para `topCornerRadius` y
   `bottomCornerRadius`. Cerrado: esquinas pequeñas, fundidas con el notch físico. Abierto:
   esquinas inferiores grandes. Esta interpolación de forma es lo que da el efecto "líquido".
3. **Springs, no curvas.**
   `.spring(response:dampingFraction:)`, `.smooth`, `.snappy`, `.bouncy`. Se usan valores
   distintos para abrir y cerrar (abrir con un poco de rebote, cerrar más seco).
4. **Contenido escalonado (stagger).**
   El contenido aparece *después* de que la forma empieza a crecer, con retraso de 40–80 ms por
   elemento, combinando `opacity` + `blur` + `scale` desde ~0.9. Al cerrar, el contenido
   desaparece *antes* que la forma.
5. **`matchedGeometryEffect`** para elementos que viajan entre estados (ej. la carátula del
   álbum pasa de miniatura en la "ala" izquierda a imagen grande al expandir).
6. **`contentTransition(.numericText())`** para contadores y tiempos; `symbolEffect` para iconos.
7. **Gestos interactivos.** Arrastrar hacia abajo para abrir y hacia arriba para cerrar, con
   `interactiveSpring` y la forma siguiendo el dedo/cursor. Al soltar, snap con velocidad real.
8. **Intención de hover.** Delay corto (~80–120 ms) antes de abrir y un margen de gracia al
   salir, para que no parpadee al rozar el borde.
9. **Haptics sutiles** (`NSHapticFeedbackManager`) al abrir, al aceptar o denegar.
10. **`Reduce Motion`.** Respetar `accessibilityReduceMotion` con fades simples.

### 3.2 Estados del notch

| Estado | Descripción | Tamaño aproximado |
|---|---|---|
| `closed` | Idéntico al notch físico, invisible | tamaño real del notch |
| `peek` | Live activity compacta: "alas" a izquierda y derecha del notch | notch + ~60 pt por lado |
| `open` | Panel expandido con contenido | ~400–500 × 150–220 pt |
| `alert` | Expansión automática por evento (ej. permiso de agente) | según contenido |

### 3.3 Valores de partida (a afinar a ojo)

Medidos en un video de Droppy: ver [`docs/referencias/droppy-animaciones.md`](docs/referencias/droppy-animaciones.md).

```swift
enum NotchAnimation {
    static let hoverSwell = Animation.spring(response: 0.28, dampingFraction: 0.63)
    static let open       = Animation.spring(response: 0.39, dampingFraction: 0.72)
    static let close      = Animation.spring(response: 0.25, dampingFraction: 1.0)
    static let peek       = Animation.spring(response: 0.32, dampingFraction: 0.76)
    static let resize     = Animation.spring(response: 0.36, dampingFraction: 0.85)
    static let contentOut = Animation.easeOut(duration: 0.05)   // opacidad + blur
    static let contentIn  = Animation.easeOut(duration: 0.06)   // opacidad + blur
    static let contentInDelay: Double = 0.175  // el contenido entra con la forma al ~85 %
    static let hoverOpenDelay: Double = 0.25   // del swell a la apertura
}
```

Reglas que salen del video:
- Mientras la forma se mueve, adentro solo hay negro. El contenido sale antes y entra después.
- Al cerrar, primero vuelve al notch físico desnudo y después salen las alas del `peek`.

### 3.4 Rendimiento (también es "premium")

- Objetivo: 60 fps constantes, 120 fps en ProMotion.
- Medir con Instruments (Core Animation, SwiftUI).
- Evitar `GeometryReader` anidados y recomputar vistas pesadas durante la animación.
- `drawingGroup()` solo donde convenga; verificar que no degrade el texto.
- Sombras: aparecen solo al abrir, con radio y opacidad animados.

---

## 3b. Música sonando ahora (prioridad #2)

**Qué se muestra**
- `peek`: carátula en miniatura en el ala izquierda y un visualizador de barras animado en la derecha.
- `open`: carátula grande, título, artista, barra de progreso, play/pausa/siguiente/anterior.
- Al cambiar de canción: transición de carátula con `matchedGeometryEffect` + crossfade, y color
  de acento tomado de la carátula (promedio o dominante) para teñir el fondo y el visualizador.

**Cómo leer la música (decisión crítica)**

| Fuente | Cubre | Notas |
|---|---|---|
| **MediaRemote** (API privada) | Cualquier app: Spotify, Apple Music, navegador, etc. | Desde macOS 15.4 Apple exige un entitlement en `mediaremoted` y las apps normales quedan bloqueadas |
| **[mediaremote-adapter](https://github.com/ungive/mediaremote-adapter)** | Lo mismo que MediaRemote, también en 15.4+ | Ejecuta MediaRemote a través de `/usr/bin/perl`, que sí tiene el entitlement. Es la solución que usa boring.notch |
| **Notificaciones distribuidas + AppleScript** | Spotify y Apple Music | Públicas y estables. Sirven de respaldo si el adaptador deja de funcionar |

Plan: **adaptador como fuente principal y AppleScript/notificaciones como fallback**, detrás de un
protocolo `NowPlayingProvider` para poder cambiar de fuente sin tocar la UI.

Riesgos conocidos (según el propio README del adaptador y reportes de usuarios):
- Una actualización futura de macOS puede volver a romperlo. De ahí el fallback.
- Hay reportes en [boring.notch #574](https://github.com/TheBoredTeam/boring.notch/issues/574)
  de que en algunas máquinas el título o el botón de pausa no funcionan. Hay que probarlo en mi Mac
  con el comando de prueba del adaptador antes de depender de él.
- Usa API privada, así que **no apta para la Mac App Store**.

---

## 3c. Agentes de IA (prioridad #3)

**Qué se muestra**

| Pieza | Descripción |
|---|---|
| **Logo animado del agente** | El logo del agente que se está usando (Claude, Codex, Cursor…) en el ala izquierda del `peek`, como en Droppy. Se anima *alrededor* del logo según el estado: `pensando`, `leyendo`, `editando`, `ejecutando`, `esperando permiso`, `terminado`, `error`. En el ala derecha, la actividad (anillo de progreso o similar). Ver `docs/referencias/droppy-agentes.md`. |
| **Proceso** | En `open`: lista de pasos (✓ terminado, ▶ en curso) y una tarjeta del archivo actual con el diff `+N −M`. |
| **Notificaciones** | Al terminar una tarea, al fallar, o cuando el agente hace una pregunta: el notch se expande, con sonido y haptic opcionales, y se cierra solo si no requiere acción. |
| **Permisos** | Botones Allow / Deny con el comando o archivo que el agente quiere tocar. Si no contesto a tiempo, devuelve `ask` para que Claude Code pregunte en la terminal como siempre. |
| **Sesión actual** | Proyecto (`cwd`), rama de git, herramienta en curso, tiempo transcurrido, archivos tocados y los últimos pasos. A verificar si el transcript permite mostrar modelo y tokens. |

**Arquitectura**

```
Claude Code ──hook──▶ helper CLI ──Unix socket──▶ Notchy (SessionStore ▶ UI)
                          ▲                              │
                          └──── decisión allow/deny ◀────┘
```

- Los hooks (`SessionStart`, `UserPromptSubmit`, `PreToolUse`, `PostToolUse`, `Notification`, `Stop`)
  reciben un JSON por stdin con `session_id`, `cwd`, `hook_event_name`, `tool_name`, `tool_input`.
- El helper reenvía el evento por socket. **Si Notchy no está corriendo, sale con código 0 al
  instante**, para no bloquear nunca a Claude Code.
- `PreToolUse` bloqueante: el helper mantiene el socket abierto hasta que hago clic, e imprime el
  JSON de decisión por stdout. Con timeout.
- `SessionStore` (`@Observable`) con una `Session` por `session_id` y una máquina de estados explícita.
- El instalador de hooks respalda `~/.claude/settings.json`, mezcla los hooks y **me muestra el diff
  antes de escribir**.
- Claude Code primero. Codex, Gemini CLI y Cursor después, detrás de un protocolo `AgentSource`.

**Mapeo evento → estado de animación**

| Evento | Estado |
|---|---|
| `UserPromptSubmit` | `pensando` |
| `PreToolUse` (`Read`, `Grep`, `Glob`) | `leyendo` |
| `PreToolUse` (`Edit`, `Write`) | `editando` |
| `PreToolUse` (`Bash`) | `ejecutando` |
| `PreToolUse` esperando decisión / `Notification` de permiso | `esperando permiso` (alert) |
| `Stop` | `terminado` |

Si hay varias sesiones a la vez, el `peek` muestra un indicador por sesión y el `open` las lista.

---

## 3d. Cómo conviven música y agentes en el `peek`

Solo hay dos alas, así que hace falta una regla de prioridad:

| Situación | Ala izquierda | Ala derecha |
|---|---|---|
| Solo música | carátula | visualizador |
| Música + agente trabajando | carátula | animación del agente |
| Agente pide permiso / termina | (se expande a `alert`) | (se expande a `alert`) |
| Solo agente | animación del agente | nombre del proyecto o contador |

`alert` siempre gana sobre todo lo demás, y al resolverse vuelve al estado anterior con una
transición animada.

**Logos de los agentes.** Los logos son marcas registradas de cada empresa. Se usan solo para
identificar qué agente está corriendo: sin deformarlos, sin recolorearlos y sin dar a entender que
Notchy es oficial. Por eso la animación va alrededor del logo (brillo, pulso, anillo) y no sobre su forma.
Antes de publicar, revisar las guías de marca de cada empresa.

---

## 3e. Calendario y shelf (prioridad #4)

- **Calendario**: eventos de hoy y mañana con EventKit (pide permiso de Calendario).
- **Shelf**: arrastrar archivos al notch para guardarlos temporalmente y sacarlos después
  (drag & drop, AirDrop y compartir). boring.notch lo tiene completo en
  `components/Shelf/`, así que se puede estudiar o reutilizar (GPL-3.0).

---

## 3f. Pantalla bloqueada (prioridad #5)

Carátula a pantalla completa con fondo difuminado, título, artista, progreso y controles, como en la
referencia `referencias/capturas/lockscreen-referencia.png`.

**Cómo es posible**: macOS no deja dibujar sobre la pantalla bloqueada con APIs públicas.
boring.notch lo resuelve con [SkyLightWindow](https://github.com/Lakr233/SkyLightWindow) (MIT), que
usa la API privada SkyLight para mover una ventana a un espacio que se ve con la pantalla bloqueada.
Escucha `com.apple.screenIsLocked` / `com.apple.screenIsUnlocked` por `DistributedNotificationCenter`.

**Riesgos que hay que probar pronto** (con un prototipo antes de construir la UI):
- Que la ventana no tape el campo de contraseña ni Touch ID.
- Que los botones reciban clics con la pantalla bloqueada (boring.notch muestra el notch, pero no está
  confirmado que se pueda interactuar).
- API privada: una actualización de macOS puede romperla.

---

## 4. Roadmap

### Fase 0: Setup
- [x] Proyecto Xcode con xcodegen (`project.yml`), SwiftUI lifecycle, `LSUIElement = YES` para no mostrar icono en el Dock.
- [x] Definir versión mínima de macOS: **14**.
- [x] Repo git.

### Fase 1: Ventana y notch
- [x] `NSPanel` sin bordes, transparente, sin sombra, nivel sobre la barra de menú, en todos los Spaces.
- [x] Medir el notch con `NSScreen.safeAreaInsets`, `auxiliaryTopLeftArea` y `auxiliaryTopRightArea`.
- [ ] Soporte de pantallas sin notch (barra simulada) y de varias pantallas.
- [ ] Detección de hover y de clics fuera para cerrar.

### Fase 2: Animaciones (**foco principal**)
- [x] `NotchShape` con radios animables.
- [x] Transición `closed ↔ open` con springs distintos, hover swell y contenido que sale antes y entra después (primera versión, sin probar a ojo).
- [ ] Estado `peek` con alas.
- [ ] Contenido con stagger + blur.
- [ ] `matchedGeometryEffect` entre `peek` y `open`.
- [ ] Gestos interactivos de arrastre.
- [ ] Haptics y `Reduce Motion`.
- [ ] Pantalla de debug con sliders para afinar springs en vivo.
- [ ] Pasada de rendimiento con Instruments.

### Fase 3: Música (**prioridad #2**)
- [x] Probar `mediaremote-adapter` en mi Mac: `test` sale con código 0 y lee Apple Music (27 nov 2026).
- [x] Protocolo `NowPlayingProvider` + implementación con el adaptador.
- [ ] Fallback con AppleScript / notificaciones distribuidas (Spotify, Apple Music).
- [x] UI `peek`: carátula + visualizador. UI `open`: carátula grande, título, progreso, controles (primera versión).
- [ ] Transición de carátula al cambiar de canción y color de acento extraído de la carátula.
- [x] Controles: play/pausa, siguiente, anterior, seek (arrastrando la barra).

### Fase 4: Agentes de IA (**prioridad #3**)
- [ ] Servidor de Unix domain socket dentro de la app.
- [ ] Simulador de eventos (script que manda JSON al socket) para desarrollar la UI sin Claude Code.
- [ ] `SessionStore` y máquina de estados (`pensando / leyendo / editando / ejecutando / esperando permiso / terminado / error`).
- [ ] Logo de cada agente (Claude, Codex…) y animación alrededor del logo, una por estado.
- [ ] Vista de proceso: lista de pasos + archivo actual con diff.
- [ ] Helper CLI para hooks de Claude Code: si la app no corre, sale con código 0 sin bloquear.
- [ ] Notificaciones: tarea terminada, error, pregunta del agente.
- [ ] Permisos desde el notch (hook `PreToolUse` bloqueante, con timeout que devuelve `ask`).
- [ ] Panel de información de la sesión: proyecto, rama, herramienta en curso, tiempo, archivos tocados.
- [ ] Instalador de hooks en `~/.claude/settings.json` con respaldo y diff.
- [ ] Saltar a la terminal de la sesión al hacer clic.
- [ ] Regla de prioridad música/agentes en el `peek` (sección 3d).
- [ ] Otros agentes más adelante (Codex, Gemini CLI, Cursor).

### Fase 5: Calendario y shelf (**prioridad #4**)
- [x] Calendario (EventKit): tira de 7 días y eventos del día elegido, a la derecha del reproductor (primera versión).
- [ ] Elegir qué calendarios se muestran.
- [ ] Recordatorios con checkbox.
- [ ] Aviso en el `peek` antes de una reunión, con botón para unirse.
- [ ] Shelf de archivos (drag & drop, AirDrop y compartir).

### Fase 6: Pantalla bloqueada (**prioridad #5**)
- [ ] Prototipo con SkyLightWindow: ¿se ve, tapa la contraseña, recibe clics? (hacerlo pronto, aunque la UI venga al final).
- [ ] UI a pantalla completa: carátula, fondo difuminado, título, progreso y controles.
- [ ] Se activa solo si hay música sonando; si no, la pantalla bloqueada queda normal.

### Fase 7: Extras
- [ ] Batería / carga (IOKit).
- [ ] Portapapeles.
- [ ] Reemplazo de HUD de volumen y brillo (requiere permisos de accesibilidad).
- [ ] Preferencias, atajos y auto-update con Sparkle.

### Fase 8: Distribución
- [ ] Firma y notarización (Apple Developer Program, 99 USD/año).
- [ ] Distribución fuera de la Mac App Store (APIs privadas y sockets lo hacen difícil dentro del sandbox).

---

## 5. Decisiones

Tomadas:
- **Open source, GPL-3.0**: la misma licencia que boring.notch, así que se puede reutilizar su código citando el origen.
- **macOS 14** como versión mínima.

Abiertas:

- ¿Usar DynamicNotchKit como base o hacer la ventana propia? (Propuesta: propia, para controlar las animaciones al detalle, usando la librería solo como referencia.)
- Nombre final y estilo visual (colores, tipografía, iconografía).

## 6. Referencias

- [boring.notch](https://github.com/TheBoredTeam/boring.notch): el mejor código para estudiar ventana, forma y animaciones.
- [DynamicNotchKit](https://github.com/MrKai77/DynamicNotchKit)
- [Coucou](https://github.com/Louis-CFM/coucou): arquitectura de hooks y aprobaciones.
- [mediaremote-adapter](https://github.com/ungive/mediaremote-adapter): lectura de "now playing" en macOS 15.4+.
- [SkyLightWindow](https://github.com/Lakr233/SkyLightWindow) (MIT): ventanas visibles en la pantalla bloqueada.
- [Notchi](https://github.com/sk-ruban/notchi), [NotchPal](https://github.com/simonveprek/NotchPal)
- Apple: SwiftUI Animation, `NSPanel`, `NSScreen.safeAreaInsets`.
