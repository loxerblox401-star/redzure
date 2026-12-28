# TRASPASO — Redzure

Documento para que otro agente siga el proyecto sin releer todo el historial.
Leer esto primero, después `AGENTS.md` y `CHECKPOINT.md`.

## 1. Qué es Redzure

Framework cliente propio en Luau puro para Blox Fruits. Hace lo mismo que
Night Hub (otro hub de Blox Fruits) pero con código propio: noclip, velocidad,
salto, hit near, auto farm, frutas, viaje, registro y UI. No usa la VM ni el
key de Night Hub.

Repo: `loxerblox401-star/redzure`, rama `main`.
Raw base: `https://raw.githubusercontent.com/loxerblox401-star/redzure/main`.
Ruta local: `C:\Users\saulb\.config\freebuff-desktop\local-projects\23fe8c11-862e-4d4a-90bf-acc70a8f9965`.

## 2. Reglas de trabajo

- `AGENTS.md`: Luau puro, inyección de dependencias en `Init(deps)`,
  ciclo `Init` / `Toggle(state)` / `Destroy()`, `Destroy()` desconecta
  conexiones, sin bucles bloqueantes, paleta #121216 / #E63946 / #00B4D8.
- Compilar SIEMPRE antes de push:
  `/tmp/luau-check/luau-compile.exe --binary <archivo>`
  (`/tmp` = `C:/Users/saulb/AppData/Local/Temp`).
- Commit + push a `main` tras cada cambio.
- Probar en vivo con el MCP `madium` (`execute_luau`, `pid` obligatorio).
  No hacer esperas largas con GitHub: cargar/testear desde Madium.
- No tocar la VM ni el key system de Night Hub.
- No dejar toggles encendidos en el cliente. Auto farm solo si se pide.
- Responder en español, breve. El usuario da permisos totales sobre su PC.

## 3. Cliente de prueba (Madium)

- PID **29208**, Blox Fruits (place 2753915549), jugador `vamosaprobar2`.
- Otros PID (7756, 14184) están en otro place.
- `execute_luau` con `{pid, source, timeout}`; acepta `task.wait`.
- `readfile` / `writefile` trabajan en `C:\Users\saulb\AppData\Local\Madium\Workspace`.
- `request({Url=..., Method="GET"})` devuelve `.Body` string; `game:HttpGet`
  devuelve Instance en este entorno.
- Truco: copiar un módulo al Workspace de Madium y ejecutarlo con
  `loadstring(readfile("x.luau"), "@x.luau")()`.
- `firetouchinterest` existe en este entorno.
- `inspect_visible_ui` falla en este cliente (bug con ImageButton). No usar.

## 4. Estructura del repo

| Archivo | Qué hace |
| --- | --- |
| `loader.lua` | Carga Redzure: resuelve SHA por GitHub API y descarga `init.luau` + módulos |
| `init.luau` | Carga módulos por `deps.httpGet` y los conecta con DI |
| `modules/movement.luau` | Noclip (Stepped, guarda CanCollide), velocidad 16/100-500, salto 50-500, `SetLocked` |
| `modules/hits.luau` | Hit near mobs: rango 5-100, delay 0.4-2, `RE/RegisterAttack` + `RE/RegisterHit` con par `{Model, Part}` |
| `modules/farm.luau` | Auto farm: ancla HRP 25 studs sobre el mob, arma style/sword/gun, bring fruit, castle, exp, materials |
| `modules/fruits.luau` | Auto frutas: busca Tool de fruta en workspace, TP al Handle + touch (0/1), vuelve a la posición |
| `modules/travel.luau` | Viaje entre islas (aire/barco por CFrame, sin remoto de barco), bloqueo de movimiento |
| `modules/logger.luau` | Registro de remotos, posición y teclas; guarda `redzure_log.txt` |
| `modules/netwatch.luau` | Un solo hook de `__namecall` compartido |
| `modules/auth.luau` | Validación Work.ink y sesión guardada |
| `modules/ui.luau` | UI nueva estilo Night Hub: topbar, sidebar, HOME con quick tabs y 7 páginas |
| `bridge_night_hub.luau` | Subpestaña REDZURE dentro de Night Hub con 5 controles |
| `redzure.txt` | Copia exacta del script de Night Hub (NO arranca solo, no es el camino) |
| `redzure_brand.luau` | Parche de marca de la UI de Night Hub (experimento, no necesario) |
| `docs/night-hub/` | Estudio de Night Hub: `ingenieria-inversa.md` es el importante |

### UI (`modules/ui.luau`)

- Ventana 780x480 arrastrable, topbar con `R` + `REDZURE`.
- Sidebar: HOME, FARM, FRUITS, MOVEMENT, COMBAT, TRAVEL, LOGGER.
- HOME: `WELCOME TO REDZURE` + 6 tarjetas que abren páginas.
- `UI:Toggle(state)` muestra/oculta; `UI:Destroy()` borra el ScreenGui.
- `_showPage(name)`, `_pages[name]`, `_buttons[name]`.
- Controles por helpers `_toggle`, `_slider`, `_button`.
- Estado local de la UI: `_noclip`, `_hitNear` (los módulos no exponen getter).
- Se refresca con `SetStatusListener` de travel, farm y fruits.

### Flujo de prueba en vivo

```lua
local api = request({Url="https://api.github.com/repos/loxerblox401-star/redzure/commits/main", Method="GET"})
local sha = game:GetService("HttpService"):JSONDecode(api.Body).sha
getgenv().RedzureRepoRef = sha
local r = request({Url="https://raw.githubusercontent.com/loxerblox401-star/redzure/"..sha.."/loader.lua", Method="GET"})
loadstring(r.Body)()
```

Chequeos útiles tras cargar (`app = getgenv().Redzure`):
`app._started`, `app._lastError`, `app._ui._screenGui.Enabled`,
`app._movement._noclip`, `app._movement._targetSpeed`,
`app._hits._enabled`, `app._farm._enabled`, `app._fruits:IsRunning()`.

## 5. Night Hub — lo importante

Todo el detalle en `docs/night-hub/ingenieria-inversa.md`.

- Protegido con Luraph v15.2: la VM no se puede leer (funciones sin upvalues
  útiles, `debug.getconstants` solo da `n`). Se estudia por su API pública.
- API en `getgenv()`:
  - `__NightZHub`: ~70 claves (`Player`, `Shared`, `Combat`, `Esp`, `Hunt`,
    `Ui`, `Window`, `Tasks` (41), `Jobs`, `StartJob`, `StopJob`, `StopAll`,
    `GetData`, `GetSea`, `GetBody`, `GetInventory`, `Combat.registerAttack`).
  - `__NightHubBfZ`: ventana (`Tabs[1..18]`, `NavButtons`, `Current`, `Open`,
    `SetOpen`, `Show`, `Flags`).
  - `Window.Flags`: 300+ flags `{Value, Default, Set, SetName}`.
    OJO: `flag:Set(true)` corrompe `Value` con la tabla. No usarlo.
    Para activar de verdad hay que usar la fila/UI (`flag.Value=true` no
    dispara la lógica en todos los flags).
  - GUI en `gethui()/CItNboykc`; `hub.Ui.Farm:AddSubTab("REDZURE")` devuelve
    la subpestaña existente si ya existe (añade otra sección).
- 18 pestañas: FARM, CONFIG, QUESTS, STATS, ITEMS, MELEE, FRUIT, BOSS, RACE,
  SEA, PREHISTORIC, EVENT, FISHING, PLAYER & PVP, TRAVEL, HOP SERVER, STATUS,
  SETTINGS. 413 filas en `Ui.Rows`.
- Valores reales: `ZFRadius=400`, `ZFFarmY=25`, `ZFAttackDelay=0.1`,
  `ZFFastAttack=true`, `ZPJump=70`, `ZPSpeedX=1.3`, `BringRadius=300`,
  `BringCount=8`, `FarmMode=Level`, `FarmWeapon=Melee`,
  `AutoStoreFruit=true`, `AutoRandomFruit=true`, `BringEnabled=true`.
- Noclip de Night Hub: `CanCollide=false` en todas las partes del personaje
  (el HRP ya viene sin colisión en Blox Fruits).
- Frutas: son `Tool` en `workspace` (hijo `Fruit`, `Handle`). Recoger = TP al
  Handle + `firetouchinterest(hrp, handle, 0/1)`. Excluir Tools que cuelgan
  del personaje de un jugador (fruta equipada). `workspace.Fruit1` es estatua.
- Remotos: `RE/RegisterAttack(0.667, 1)`, `RE/RegisterHit` con pares
  `{Model, Part}`, `CommF_:InvokeServer("BuyBoat", "Brigade")`,
  `CommF_:InvokeServer("SetLastSpawnPoint", isla)`. El barco se mueve por
  CFrame en el cliente, sin remoto.
- Defecto conocido: `bfz.Show("Tab2")` lanza error interno en Night Hub
  (`:440 attempt to index nil with 'Name'`) aunque cambia `Current`.

## 6. Estado actual y pendiente

Hecho y probado en vivo (último commit `4a36d62`):
- Módulos: movement (noclip/velocidad/salto), hits, farm, fruits, travel,
  logger, auth, netwatch.
- UI nueva estilo Night Hub; las 7 páginas se muestran, toggles y sliders
  responden (probado por API de la UI, no con clic real de ratón).
- Fruta recogida de verdad con `Sand Fruit` en el agua: desapareció de
  workspace.
- Subpestaña REDZURE del bridge con 5 controles sincronizados.

Pendiente / ideas:
- Probar los botones de la UI nueva con clic real (ratón por `send_input` de
  Madium); aún no se hizo.
- Revisar que la UI nueva se vea bien en pantallas pequeñas; `MinimizeButton`
  solo oculta, no hay bolita.
- Portar más funciones de Night Hub con código propio (ESP, tienda/compra de
  frutas, razas, boss hop, pesca, etc.).
- Auto farm: el radio de Redzure es 2000; Night Hub usa 400. No se cambió.
- Eliminar o archivar `redzure.txt` y `redzure_brand.luau` si ya no se usan
  (el usuario aceptó dejarlos aparte; pesan 3.7 MB).
- `CHECKPOINT.md` tiene entradas viejas de sesiones anteriores; las secciones
  17 en adelante son las recientes.
