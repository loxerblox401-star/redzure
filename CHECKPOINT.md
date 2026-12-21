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

## 10. Pendiente
- Farm materials.
- Auto farm exp y castle con lógica real.
- Refinar farm nearest (bring mob vs teleport).
- Probar bloqueo total en vivo con Madium.

## 11. Loader one-liner
loadstring(game:HttpGet("https://raw.githubusercontent.com/loxerblox401-star/redzure/main/loader.lua?v=" .. os.time()))()

## 12. Auto-execute (Madium)
Colocar un .lua en C:\Users\saulb\AppData\Local\Madium\AutoExecute para auto-cargar. Activar "roblox.auto_execute" en settings.json si se desea.
