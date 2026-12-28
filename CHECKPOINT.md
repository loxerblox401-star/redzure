# CHECKPOINT — Redzure

Fecha: 2026-12-21
Repo: loxerblox401-star/redzure (branch main)
Ruta local: C:\Users\saulb\.config\freebuff-desktop\local-projects\23fe8c11-862e-4d4a-90bf-acc70a8f9965

## 1. Qué es Redzure
Framework cliente en Luau puro para Roblox (Blox Fruits). Módulos independientes cargados por HTTP desde GitHub. UI flotante con paleta Redzure (#121216 / #E63946 / #00B4D8).

## 2. Reglas de arquitectura (AGENTS.md) — RESPETAR SIEMPRE
- Luau puro, sin asumir servidor-cliente.
- Inyección de dependencias en Init(deps): httpGet, readFile, writeFile.
- Ciclo de vida: Init(deps), Toggle(state), Destroy().
- Destroy() desconecta todas las RBXScriptConnection.
- Sin bucles bloqueantes sin task.wait().
- UI con paleta Redzure.

## 3. Módulos y estado
- auth.luau: validación Work.ink.
- movement.luau: noclip + velocidad fija (default 16, sliders 100-500), SetLocked.
- netwatch.luau: hook compartido __namecall.
- logger.luau: registro de remotos/pos/teclas, guarda redzure_log.txt.
- hits.luau: hit near mobs (RegisterAttack/RegisterHit).
- travel.luau: viaje entre islas (aire/barco), bloqueo total, portales Mar 3, noclip.
- farm.luau (NUEVO): auto farm nearest mob, weapon modes style/sword/gun, bring fruit, castle/exp toggles.
- ui.luau: ventana principal + paneles TRAVEL y FARM.

## 4. Commits recientes
- loader: resolver SHA por GitHub API y usarlo para todas las descargas (sin cache de `main`; pendiente de commit).
- polish ui: consola Redzure con cards, header de marca, paleta por capas y estados hover/activos (pendiente de commit; falta captura en vivo).
- revision log Madium: limitar objetivos a `workspace.Enemies`, filtrar NPCs de servicio y respetar cooldown minimo de combo (pendiente de commit; sin re-prueba en vivo).
- movement: conservar CanCollide original y enlazar Humanoid tardio al respawn (pendiente de commit; falta probar en vivo).
- 38f4ada: fix travel bloqueo total.
- 6a235aa: fix barco.
- 7961ba0: feat travel inicial.
- e73c91d: feat farm nearest mob + panel.

## 5. Dónde sacamos info
- Logs del usuario (redzure_log.txt en Workspace de Madium): remotos CommE, RegisterAttack/Hit, posiciones.
- Blox Fruits client remotes: ReplicatedStorage.Modules.Net.
- Madium (cliente mod de Roblox) para ejecutar scripts y auto-execute.
- GitHub raw para distribución.

## 6. Permisos del usuario
El usuario otorga permisos TOTALES de manipulación de su PC y archivos para esta tarea (instalar, editar, mover, commitear, pushear). No pedir confirmación para pasos normales.

## 7. Qué tomar en cuenta
- Compilar siempre con luau-compile antes de push.
- Respetar AGENTS.md.
- Usar Madium AutoExecute para pruebas (carpeta C:\Users\saulb\AppData\Local\Madium\AutoExecute).
- Logs en C:\Users\saulb\AppData\Local\Madium\Workspace\redzure_log.txt.
- Caché GitHub raw ~5 min; usar ?v=os.time().

## 8. Qué NO tomar en cuenta / evitar
- No afirmar comportamiento en Roblox sin verificar.
- No usar servicios de terceros no pedidos.
- No romper el bloqueo total del viaje (dashes, teclas, habilidades).
- No desactivar LocalScripts sin restaurarlos.
- No pushear sin compilar.

## 9. Flujo de trabajo
1. Editar módulos.
2. Compilar con luau-compile.
3. Commit + push a main.
4. Para probar: poner loader en AutoExecute o ejecutar en Madium, leer log.
5. Iterar fixes.

## 10. Estado actual / pendiente
- Log Madium (52 s): el farm eligio Blacksmith y Mysterious Entity repetidamente; ambos son NPCs que no deben ser objetivos. El farm tambien repite el mismo status a 5 Hz. El log confirma golpes recibidos contra Raider y muestra un `RegisterAttack` cada ~0.1 s, por encima del cooldown configurado del combo.
- Correccion local pendiente de publicar: farm/hits comparten un `getMobContainer` configurable y `init.luau` lo resuelve a `workspace.Enemies`; cooldown de hits minimo 0.4 s (paso 4 conserva 0.9 s); se deduplican status y logs de golpe.
- Movimiento: corregida restauracion de CanCollide para cada parte y piezas agregadas durante noclip; enlazado tardio del Humanoid al reaparecer. Falta validar en vivo.
- Farm materials: HECHO (toggle MATERIALS en panel FARM, commit bcdc7b9).
- Auto farm exp y castle con lógica real: pendiente (solo flags/filtro).
- Refinar farm nearest (bring mob vs teleport): pendiente.
- Probar bloqueo total y farm en vivo: parcial. Redzure cargó en Madium y la UI se vio en Blox Fruits; falta probar cada toggle.
- IMPORTANTE: en Madium/Blox Fruits `game:HttpGet` y `game:HttpGetAsync` devuelven un Instance, no string. Usar `request({Url=..., Method="GET"}).Body`. `loader.lua` ya intenta `request` primero, por eso funciona.

## 17. Ingeniería inversa de Night Hub y port (2026-12-28)
- RE en vivo (madium PID 29208): API `__NightZHub` (~70 claves), `__NightHubBfZ`, `Window.Flags` (300+), 41 `Tasks`, 18 pestañas. Ver `docs/night-hub/ingenieria-inversa.md`.
- Valores reales de Night Hub: `ZFRadius=400`, `ZFFarmY=25`, `ZFAttackDelay=0.1`, `ZPJump=70`, `BringRadius=300`, `BringCount=8`, `FarmMode=Level`, `FarmWeapon=Melee`.
- Frutas: son `Tool` en `workspace`; recoger = TP al `Handle` + `firetouchinterest(hrp, handle, 0/1)`. Verificado con `Sand Fruit` (desapareció de workspace).
- Nuevo `modules/fruits.luau`: auto recoger fruta más cercana, vuelve a la posición original, ignora frutas equipadas por otros jugadores. Toggle en panel FARM (`AUTO FRUTAS`) y en el puente (`RZ_AutoFruits`).
- `modules/movement.luau`: `SetJumpPower(50..500)` y `GetJumpPower()` aplicados al Humanoid.
- Probado en vivo: salto 120/50, recarga de Redzure con SHA `15b5e9a`, toggle NOCLIP de la subpestaña sincroniza con el módulo. Subpestaña REDZURE limpia (5 filas nuevas).
- Pendiente: UI de Redzure con estilo Night Hub (barra lateral, inicio, páginas).

Última compilación local: Luau 0.751, 14 archivos `.luau`/`.lua` compilados correctamente.

## 11. Loader one-liner (funciona en Madium/Blox Fruits)
```lua
local api = request({Url = "https://api.github.com/repos/loxerblox401-star/redzure/commits/main", Method = "GET"})
local sha = game:GetService("HttpService"):JSONDecode(api.Body).sha
getgenv().RedzureRepoRef = sha
local u = "https://raw.githubusercontent.com/loxerblox401-star/redzure/" .. sha .. "/loader.lua"
local r = request({Url = u, Method = "GET"})
assert(type(r.Body) == "string", "No se pudo descargar loader.lua")
loadstring(r.Body)()
```

## 12. Auto-execute (Madium)
Colocar un .lua en C:\Users\saulb\AppData\Local\Madium\AutoExecute para auto-cargar. Activar "roblox.auto_execute" en settings.json si se desea. Nota: el script de AutoExecute usa `game:HttpGet`; cambiarlo por `request` para que funcione en esta sesión.

## 13. Cómo se probó en vivo
- Madium corre con integridad Alta; el driver de input normal (Media) no puede escribir en su UI. Se usó PowerShell elevado con SendKeys/clipboard.
- En Madium: pestaña Script #2, `Run` o F5 ejecuta el script en Roblox inyectado.
- Roblox pid 1120, ventana HWND 329584.
- La UI de Redzure se mostró correcta: NOCLIP, sliders, HIT NEAR, registro, TRAVEL, FARM.

## 14. Revisión del log reciente y corrección
- Log del usuario (681 líneas): no aparecen errores de compilación/Lua; el farm sí registra golpes válidos contra `Marine Captain`.
- Viaje: log anuncia llegada a Green Zone, pero la posición salta ~1,972 studs inmediatamente después de liberar el bloqueo y termina bajo el agua. La llegada no está validada por el servidor; requiere nueva prueba y ajuste del flujo de llegada.
- Farm: alternaba `Running`/`Freefall`/`Landed` en cada ciclo porque reposicionaba el root 4 studs arriba del enemigo. Ahora lo coloca a un lado, a la altura del enemigo, y solo corrige posición si está a más de 2.5 studs del punto objetivo.
- Validación en vivo pendiente: usuario volverá a ejecutar viaje y farm y compartirá el log nuevo.

## 15. Farm por objetivo
- Farm conserva un objetivo enemigo válido y elige el más cercano al morir o desaparecer el objetivo.
- El personaje se ancla 25 studs sobre el enemigo; al desactivar farm o quedarse sin objetivos restaura el estado Anchored anterior.
- `hits` usa el objetivo compartido con farm, y el modo gun orienta la cámara hacia él mientras se farmea.
- EXP usa la búsqueda de enemigos más cercanos como ruta de farmeo de niveles; Castle mantiene el filtro de zona existente.
- Pendiente probar en Madium: fijación/anclaje, cambio al siguiente enemigo, equipamiento y puntería gun. La skill indicada en AGENTS.md no está presente en `.opencode/skills/` local.

## 16. Diagnóstico detallado de farm
- Logger ya no descarta `RE/RegisterHit`, así el siguiente registro muestra los argumentos de golpe enviados.
- Farm registra cambios de objetivo, vida (incluido derrotado) y una muestra por segundo con objetivo/HP/distancia/anclaje/modo/arma.
- Estas conexiones se desconectan al cambiar objetivo, apagar farm o destruir el módulo.
- Log Redzure (24.5 s): con Factory Staff el anclaje y distancia de 25 studs son correctos; un objetivo murió y otorgó 31,507 EXP. El objetivo siguiente se mantuvo en 7400 HP pese a ataques enviados.
- Comparado con el log Night Hub, Redzure mandaba `{}` como lista secundaria de `RE/RegisterHit`; Night Hub mandó pares `{Model, Part}`. Redzure ahora envía un solo par para el objetivo actual por golpe. Compilar y validar esta corrección en vivo antes de asumir que el segundo objetivo ya funciona.

## 17. Ingeniería inversa de Night Hub y port (2026-12-28)
- RE en vivo con madium (PID 29208): API `__NightZHub` (~70 claves), `__NightHubBfZ`, `Window.Flags` (300+), 41 `Tasks`, 18 pestañas. Detalle en `docs/night-hub/ingenieria-inversa.md`.
- Valores reales: `ZFRadius=400`, `ZFFarmY=25`, `ZFAttackDelay=0.1`, `ZPJump=70`, `BringRadius=300`, `BringCount=8`, `FarmMode=Level`, `FarmWeapon=Melee`.
- Frutas: `Tool` en `workspace`; recoger = TP al `Handle` + `firetouchinterest(hrp, handle, 0/1)`. Verificado con `Sand Fruit` (desapareció de workspace).
- Nuevo `modules/fruits.luau` (auto recoger fruta más cercana, vuelve a la posición, ignora frutas equipadas por jugadores). Luego recortado: sin `SetMaxDistance`, `GetMaxDistance`, `GetCollected`, `_busy`, `getFruitContainer` ni respaldo bring; búsqueda solo en `workspace`.
- `modules/movement.luau`: `SetJumpPower(50..500)` (probado 100 y vuelta a 50). `GetJumpPower` eliminado.
- `bridge_night_hub.luau`: 5 toggles en FARM -> REDZURE (NOCLIP, HIT NEAR, AUTO FARM, AUTO FRUTAS, VELOCIDAD). La subpestaña se reutiliza si ya existe; limpiar filas viejas a mano si se re-ejecuta.
- Archivos experimentales: `redzure.txt` (copia exacta del script de Night Hub; NO arranca solo, devuelve una función interna) y `redzure_brand.luau` (cambia NIGHT HUB -> REDZURE y Discord -> "loxer estuvo aqui"; solo sirve con Night Hub cargado). El usuario aclaró que quiere receta propia, no parche: dejarlos aparte.

## 18. UI nueva estilo Night Hub (commit 4a36d62)
- `modules/ui.luau` reescrito: ventana 780x480 arrastrable, topbar con marca `R` + `REDZURE`, sidebar con HOME, FARM, FRUITS, MOVEMENT, COMBAT, TRAVEL, LOGGER; HOME con 6 tarjetas de acceso rápido; páginas con toggles, sliders y botones; paleta Redzure.
- Métodos: `UI:Init(deps)` con movement/hits/logger/travel/farm/fruits/getGuiParent/onClosed; `Toggle(state)`; `Destroy()`; `_showPage(name)`; `_pages`; `_buttons`.
- Probado en vivo (PID 29208, carga SHA 4a36d62): `started=true`, ventana visible, las 7 páginas se muestran, noclip on/off, velocidad 120/16, salto 100/50, fruits on, hits on. Todo apagado al terminar.
- Pendiente: probar clics reales de ratón en la UI nueva; botón minimizar solo oculta; revisar pantallas pequeñas.

## 19. Traspaso
- `docs/TRASPASO.md` escrito para que otro agente siga sin releer el historial: reglas, cliente de prueba, estructura, API de Night Hub, estado y pendientes.
