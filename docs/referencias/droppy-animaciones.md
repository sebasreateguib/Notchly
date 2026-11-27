# Cómo anima Droppy (medido en video)

Fuente: grabación de pantalla propia, `referencias/videos/droppy-1.mov` (27 nov 2026, 15 s,
1398 × 804 px, frame rate variable con promedio de ~52 fps). El video no está en el repo.

**Método**: en cada uno de los 792 cuadros, y con el timestamp real de cada uno, se mide la forma
negra del notch (píxeles con valor ≤ 12): el ancho en la fila y = 40 px y el alto hasta la última fila
con ≥ 40 píxeles negros. Escala: **2 px = 1 pt**. Se comprobó con el notch cerrado, que mide 64 px = 32 pt.
Script: `tools/medir-video.py`. Datos crudos en `referencias/frames/medidas.csv` (fuera del repo).

> El alto medido solo cuenta la parte negra pura. Abajo, el panel abierto tiene un degradado
> de negro a gris oscuro, así que el panel real es más alto (~152 pt contra ~101 pt de negro puro).
> Para los tiempos da igual, porque las dos partes se mueven con el mismo spring.

## Tamaños (pt)

| Estado | Ancho | Alto |
|---|---|---|
| Notch físico, sin nada | ~183 | 32 |
| `peek` con música (alas) | 264 | 32 |
| Hover sobre el `peek` (crece un poco) | ~296 | ~36 |
| Abierto (música) | ~334 | ~152 (con el degradado) |
| Abierto ancho (Tray / Droplets) | ~527 | más alto según el contenido |
| "Playing Next" (cola) | ~334 | > 280 (se sale del recorte) |

Las esquinas superiores se abren hacia afuera unos ~20 pt por lado (las "orejas").

## Secuencias

**Abrir con hover** (t = 1.10 → 1.90 s)
1. **Hover swell**: al entrar el cursor, el `peek` crece +32 pt de ancho y +4 pt de alto en ~0.18 s,
   con un rebote pequeño (~8 %). Es una "pre-apertura" que avisa que se va a abrir.
2. **~250 ms después** arranca la apertura de verdad.
3. **El contenido del `peek` sale primero**: se difumina (blur) y desaparece en ~50 ms.
4. **La forma crece vacía**: solo negro durante ~170 ms.
5. **El contenido entra al ~85 % del crecimiento** (unos 175 ms después de empezar), con opacidad
   y blur, y queda nítido a los ~210 ms. Todo entra junto: no se ve stagger por elemento.
6. La forma llega al máximo a los ~0.28 s, rebota ~4 % y se asienta en ~0.55 s.

**Cerrar** (t = 9.05 → 9.70 s)
1. El contenido se va en ~40 ms (opacidad + blur), antes de que la forma se mueva casi nada.
2. **La forma colapsa al notch físico desnudo** (no al `peek`) en ~0.25 s, sin rebote.
3. **Después, las alas del `peek` vuelven a salir** en ~0.25 s, con un rebote pequeño (~2.5 %).
   La carátula y el visualizador entran difuminados y se enfocan mientras crecen.

**Cambio de tamaño estando abierto** (música → Tray → Droplets → vuelta)
- Ensanchar de 334 a 527 pt: ~0.26 s hasta el máximo y un rebote mínimo (~1 %).
- Crecer en alto para la grilla de Droplets: ~0.28 s, sin rebote visible.
- Volver a angostarse: ~0.25 s, sin rebote.

**Expandir "Playing Next"** (t = 6.17 / 7.47 s)
- Abre en ~0.19 s, rápido y sin rebote visible. Cierra en ~0.3 s y se asienta en ~0.4 s, sin rebote.

## Springs estimados (equivalentes SwiftUI)

Calculados con el overshoot (→ `dampingFraction`) y el tiempo hasta el pico (→ `response`).
Precisión aproximada de ±15 %. Sirven como punto de partida, no como verdad.

| Uso | Droppy (estimado) | boring.notch (código) |
|---|---|---|
| Hover swell | `spring(response: 0.28, dampingFraction: 0.63)` | `interactiveSpring(0.38, 0.8)` |
| Abrir | `spring(response: 0.39, dampingFraction: 0.72)` | `spring(0.42, 0.8)` |
| Cerrar | `spring(response: 0.25, dampingFraction: 1.0)` | `spring(0.45, 1.0)` |
| Alas del `peek` | `spring(response: 0.32, dampingFraction: 0.76)` | n/a |
| Cambio de tamaño abierto | `spring(response: 0.36, dampingFraction: 0.85)` | n/a |
| Salida de contenido | ~40–50 ms, opacidad + blur | `.smooth(0.35)` + scale 0.8 |
| Entrada de contenido | empieza a ~175 ms, dura ~40–60 ms, opacidad + blur | igual que la salida |

**Qué hace sentir "premium" a Droppy frente a boring.notch:**
- **Cierra mucho más rápido** (0.25 contra 0.45). Abre con algo de rebote y cierra seco y rápido.
- **El contenido nunca se ve aplastado**: sale antes de que la forma se mueva y entra cuando la forma
  ya casi llegó. Mientras la forma se mueve, adentro solo hay negro.
- **Dos etapas**: el hover swell antes de abrir, y al cerrar primero el notch desnudo y luego las alas.
- **Blur en todas las transiciones de contenido**, no solo opacidad.

## Otros detalles visuales

- **La parte de abajo del panel abierto es Liquid Glass transparente**: negro sólido arriba que se
  desvanece hasta dejar ver, nítido, lo que hay detrás. Medido en "Playing Next" (t = 6.8 s): lo de
  atrás no se ve hasta ~55 % del alto, se ve a ~50 % hacia el 80 % y casi completo abajo. En los bordes
  laterales e inferior el texto de atrás se curva por la refracción del cristal (efecto lente). No es
  un gris: detrás del cristal el fondo se ve incluso un poco más claro que afuera (43 contra 34).
  (Una primera lectura de este documento decía "degradado a gris". Era incorrecta: salía de promediar
  píxeles sin mirar la imagen.)
- La píldora de pestañas también es Liquid Glass transparente, y refracta el texto que pasa por debajo.
- **La barra de pestañas (home / tray / grid) es una píldora flotante aparte**, debajo del panel,
  con fondo gris translúcido. No está dentro de la forma negra.
- Dentro de "Droplets" hay una grilla de módulos: Weather, Now Playing, Notifications, Pomodoro,
  Camera, Calendar, Agents, Clipboard…
- Música abierta: carátula de ~50 pt con esquinas redondeadas, título en negrita, artista en gris,
  visualizador naranja a la derecha, barra de progreso con tiempos, y controles (cola, ⏮, ⏯, ⏭, salida de audio).
