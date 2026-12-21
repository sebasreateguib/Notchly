# Notchly: instrucciones para agentes

## Compilar y abrir

```sh
xcodebuild -project Notchly.xcodeproj -scheme Notchly -configuration Debug build
pkill -x Notchly
open ~/Library/Developer/Xcode/DerivedData/Notchly-*/Build/Products/Debug/Notchly.app
```

- Pasa siempre `-project Notchly.xcodeproj`: en la carpeta también está `Notchy.xcodeproj`.
- Si agregas un archivo, corre `xcodegen generate` antes de compilar.
- No uses `-derivedDataPath` ni abras copias de la app desde `build/`.

## La firma no se cambia

Compila siempre con la firma de `project.yml` (`Apple Development`). **Nunca** uses `CODE_SIGN_IDENTITY=-`,
`DEVELOPMENT_TEAM=` vacío, `CODE_SIGN_STYLE=Manual` ni `CODE_SIGNING_ALLOWED=NO` para una app que se vaya a abrir.

macOS asocia los permisos (Bluetooth, Calendario, Recordatorios, carpetas…) a la firma. Abrir una copia con el
mismo identificador, `com.notchly.Notchly`, y otra firma hace que los vuelva a pedir todos.

Si la firma o la apertura fallan dentro de un sandbox, pide permiso para correr el comando fuera de él. Si aun
así falla, detente y avisa; no lo resuelvas cambiando la firma.
