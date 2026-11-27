# Droppy: Droplet de Agentes (solo referencia visual)

Fuente: https://getdroppy.app/features/agents (consultada el 27 nov 2026). Droppy es una app de pago
(pago único) y "Agents" es un Droplet gratis dentro de ella. No se toca su código ni sus assets: aquí
solo se anota lo que se ve en sus capturas públicas. Las capturas están en
`referencias/capturas/`, que está en `.gitignore` y no se sube al repo.

Los videos de la página (`agents-2026111901.mp4`, `agents-2026111902.mp4`) devuelven 404 por ahora.
Vale la pena volver a revisarlos más adelante.

## Qué dice la página

- Agentes soportados: Claude Code, Codex, Cursor, Antigravity y OpenCode.
- Codex se sigue leyendo sus "rollout logs". No dice cómo se integra con Claude Code (hooks, socket u otro).
- Muestra la herramienta en curso, el archivo actual y las líneas cambiadas.
- Tiene dos tamaños: una "pill" en el notch y una tarjeta expandida.
- Se pueden responder preguntas y aprobaciones desde el notch.
- Todo local, sin enviar datos.

## Qué se ve en las capturas

**Pill (`peek`)** (`agents-2026111902.png`)
- Ala izquierda: un icono pixel-art naranja del agente.
- Ala derecha: un anillo de progreso, como un spinner, con un arco naranja sobre una pista oscura.
- Nada más: la pill es mínima y no lleva texto.

**Tarjeta expandida** (`agents-2026111901.png`)
- Cabecera: el icono del agente, el nombre ("Claude") en negrita y dos botones circulares a la derecha
  (lista de sesiones e historial, aparentemente).
- Columna izquierda: lista de pasos. Un ✓ marca un paso terminado ("Read Notes.md") y un ▶ naranja el
  paso en curso ("Edit Hero.swift").
- Columna derecha: una subtarjeta del archivo actual con el nombre en fuente monoespaciada naranja,
  el diff `+19` en verde y `−5` en rojo, el estado ("Saving...") y una barra de progreso naranja.
- El naranja funciona como acento del agente y el diff usa verde y rojo.

## Qué tomar y qué no

- Tomar las ideas: la pill mínima con el icono a la izquierda y la actividad a la derecha; el paso en
  curso en la tarjeta expandida; el diff `+/−` del archivo actual.
- No tomar el icono: el bicho pixel-art naranja se parece a la mascota de Claude Code, que es de Anthropic.
  Notchy necesita una mascota o forma propia (sección 3c del README).
- Lo que el Droppy estático no muestra, y que Notchy tiene que diseñar por su cuenta: cómo se anima la
  transición entre estados (pensando → leyendo → editando…), cómo entra un permiso pendiente y cómo
  se celebra el "terminado".
