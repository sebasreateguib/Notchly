# Cómo anima boring.notch (verificado en el código)

Leído del repo [TheBoredTeam/boring.notch](https://github.com/TheBoredTeam/boring.notch),
commit `b7611bb` (31 oct 2026). Licencia GPL-3.0, la misma que Notchy, así que se puede
reutilizar código citando el origen en la cabecera del archivo.

> `NotchShape.swift` de boring.notch viene a su vez de
> [DynamicNotchKit](https://github.com/MrKai77/DynamicNotchKit) (Kai Azim, MIT).
> Si se toma, hay que conservar ese crédito.

## Ventana (`components/Notch/BoringNotchWindow.swift`, `boringNotchApp.swift`)

- `NSPanel` con `isFloatingPanel = true`, `isOpaque = false`, `backgroundColor = .clear`,
  `hasShadow = false`, `isMovable = false`.
- `level = .mainMenu + 3`.
- `collectionBehavior = [.fullScreenAuxiliary, .stationary, .canJoinAllSpaces, .ignoresCycle]`.
- `canBecomeKey` y `canBecomeMain` devuelven `false`, así que nunca roba el foco.
- **Tamaño fijo**: 640 × 210 (abierto 640 × 190 + 20 de margen para la sombra). Solo se
  mueve el origen (`setFrameOrigin`) y nunca se anima el frame. Esto confirma la técnica 1 del README.

## Fijo al cambiar de escritorio (`managers/NotchSpaceManager.swift`, `private/CGSSpace.swift`)

Con solo `.canJoinAllSpaces`, la ventana se desliza con el escritorio al cambiar de Space y se ve
un notch "doble" moviéndose. boring.notch crea un Space privado con `CGSSpaceCreate` y nivel absoluto
`Int32.max`, y mete la ventana ahí (`CGSAddWindowsToSpaces`). Ese Space no participa en la transición.
Es API privada y viene de avaidyam/Parrot (MPL-2.0). En Notchy: `Notchy/Window/NotchSpace.swift`.

## Tamaño del notch (`sizing/matters.swift`)

- Ancho: `screen.frame.width - auxiliaryTopLeftArea.width - auxiliaryTopRightArea.width + 4`.
  Si no hay notch, 185 pt.
- Alto: `screen.safeAreaInsets.top`, o como alternativa la altura de la barra de menú
  (`screen.frame.maxY - screen.visibleFrame.maxY`).
- Ancho del `peek` con alas (música): `notchWidth + 2 * max(0, notchHeight - 12) + 20`.

## Forma (`components/Notch/NotchShape.swift`)

- `Shape` con `animatableData: AnimatablePair<CGFloat, CGFloat>` = `(topCornerRadius, bottomCornerRadius)`.
- Dibujada con `addQuadCurve`. Las esquinas superiores se abren **hacia afuera** (cóncavas),
  y por eso se funde con la barra de menú.
- Radios: cerrado **top 6 / bottom 14**, abierto **top 19 / bottom 24**.
- Encima se dibuja una línea negra de 1 pt en el borde superior para tapar la junta con el notch físico.

## Springs (`ContentView.swift`)

| Uso | Valor |
|---|---|
| Abrir | `.spring(response: 0.42, dampingFraction: 0.8)` |
| Cerrar | `.spring(response: 0.45, dampingFraction: 1.0)`, crítico y sin rebote |
| Hover (crecer un poco al pasar el cursor) | `.interactiveSpring(response: 0.38, dampingFraction: 0.8)` |
| Gesto de arrastre | `.smooth` |
| Entrada del contenido abierto | `.scale(0.8, anchor: .top) + .opacity`, `.smooth(duration: 0.35)` |
| Botones con rebote | `.spring(response: 0.3, dampingFraction: 0.3)` |

La animación se elige según el estado destino:
`.animation(vm.notchState == .open ? openAnimation : closeAnimation, value: vm.notchState)`.

## Hover

- Al entrar: un haptic (`.sensoryFeedback(.alignment)`) y se abre tras **0.3 s** (`minimumHoverDuration`, configurable).
- Al salir: **100 ms** de gracia y después cierra.
- La zona de hover se extiende 30 pt (`extendedHoverPadding`).

## Contenido

- **No hay stagger por elemento**: el contenido entra en bloque con scale y opacity.
  El stagger de 40–80 ms del README sería algo propio de Notchy.
- Blur de 20–30 en los elementos cuando el notch está cerrado, y 0 al abrir.
- `matchedGeometryEffect` con ids `"albumArt"` y `"spectrum"` entre el `peek` y el panel abierto.
- Carátula: cerrada 20 × 20 con radio 4, abierta 90 × 90 con radio 13.
- Sombra: negro al 70 %, radio 6, solo abierto o en hover.
- Gesto: `scaleEffect(1 + progress * 0.01, anchor: .top)`, mínimo 0.6.

## Comparación con los valores de partida del README

| | README | boring.notch |
|---|---|---|
| Abrir | 0.42 / 0.78 | 0.42 / 0.80 |
| Cerrar | 0.36 / 0.92 | 0.45 / 1.00 |
| Delay de hover | 80–120 ms | 300 ms |
| Stagger | sí | no |

Los valores finales salen de comparar con los videos de Droppy (ver `referencias/videos/`).
