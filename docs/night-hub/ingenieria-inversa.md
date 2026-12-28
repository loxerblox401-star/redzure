# Night Hub — ingeniería inversa y portado a Redzure

Notas sacadas del cliente en vivo (PID 29208, Blox Fruits) con el MCP madium.
Night Hub está protegido con Luraph v15.2: su código de la VM no se puede leer
(las funciones devuelven `nups` sin nombres, `debug.getconstants` solo da la
letra `n`). Lo que sí se puede hacer es leer su API pública en `getgenv()` y
observar sus valores y efectos.

## 1. Qué expone en `getgenv()`

- `__NightZHub`: tabla con ~70 claves.
  - Utilidades: `Tick`, `Every`, `Defer`, `Due`, `Wait`, `RunTask`, `RunJob`,
    `NewJob`, `StartJob`, `StopJob`, `StopAll`, `Jobs`, `Queue`, `Priority`.
  - Datos del juego: `GetData`, `GetSea` (devuelve `"Sea1"`), `GetBody`
    (devuelve `nombre, Humanoid, HumanoidRootPart`), `GetInventory` (nombres de
    ítems), `GetCombat`, `FindTool`, `HasItem`, `ReadItem`, `Inventory`.
  - Sistemas: `Player`, `Shared`, `Combat`, `Esp`, `Hunt`, `HopApi`, `HopMenu`,
    `Recommend`, `Cache`, `Ui`, `Window`.
  - `Combat.registerAttack` (userdata), `Combat.combatUtil`, `Combat.globalModule`.
  - `Tasks`: 41 entradas `{At, Every, Run, When?, Busy?}` ejecutadas por el hub.
- `__NightHubBfZ`: controlador de la ventana (`Tabs[1..18]`, `NavButtons`,
  `Current`, `Home`, `Scale` UIScale, `SetOpen`, `Open`, `Show`, `Hide`).
- `NightZLoader`: string del loader.
- `Window.Flags`: más de 300 flags. Cada uno es una tabla
  `{Value, Default, Set, SetName, ...}`; los desplegables añaden
  `Pick`, `Toggle`, `Options`, `AddOption`, `Multi`, `Picked`.
- `Ui.Rows`: 413 filas registradas. `Ui.Farm` tiene `AddSubTab`;
  las subpestañas tienen `AddSection(titulo, subtitulo)` y las secciones
  `AddToggle`, `AddSlider`, `AddButton`, `AddDropdown`.

### Pestañas de la ventana (18)

1 FARM · 2 CONFIG · 3 QUESTS · 4 STATS · 5 ITEMS · 6 MELEE · 7 FRUIT · 8 BOSS ·
9 RACE · 10 SEA · 11 PREHISTORIC · 12 EVENT · 13 FISHING · 14 PLAYER & PVP ·
15 TRAVEL · 16 HOP SERVER · 17 STATUS · 18 SETTINGS.

Cada pestaña tiene cabecera `P A G E   /   NOMBRE`, subpestañas y una lista
`ScrollingFrame` de secciones. El inicio tiene `QUICK TABS` y la barra lateral
`A L L   T A B S`. Ventana con `UIKit` de tarjetas redondeadas, acento rojo.

### Grupos de flags (prefijo)

- `ZP*`: jugador y PvP (noclip, velocidad, salto, ESP, FPS, cámara, aura PvP).
- `ZF*`: farm y pesca (modo, arma, radio, delay, masterización, frutas).
- `ZGear*`: equipo, raids, huesos, esferas, despertar.
- `ZItems*`: comprar/usar cada espada, arma o accesorio.
- `ZAuto*`: automatizaciones de bosses, estilos, razas, islas.
- `ZHunt*`, `Hop*`, `ZHop*`: viaje, barcos y salto de servidor.
- `ZQ*`, `Sea*`: eventos de mar y cola.

## 2. Valores reales observados (por defecto)

| Flag | Valor | Significado |
| --- | --- | --- |
| `ZFFarmY` | 25 | Altura sobre el mob al farmear (Redzure ya usa 25) |
| `ZFAttackDelay` | 0.1 s | Pausa entre ataques |
| `ZFRadius` | 400 | Radio de búsqueda de mobs |
| `ZFFastAttack` | true | Ataque rápido activo |
| `FarmMode` | `Level` | Modo de farm |
| `FarmWeapon` | `Melee` | Arma de farm |
| `ZPJump` | 70 | Salto (el juego normal usa 50) |
| `ZPSpeedX` | 1.3 | Multiplicador de velocidad |
| `BringRadius` | 300 | Radio para traer mobs |
| `BringCount` | 8 | Máximo de mobs traídos |
| `BringEnabled` | true | Traer mobs activo |
| `AutoStoreFruit` | true | Guardar fruta al recogerla |
| `AutoRandomFruit` | true | Comer fruta aleatoria |
| `ZPAntiAFK` | true | Anti AFK |
| `ZPLowEffects` | true | Bajar efectos |
| `FruitPick` | multi | Lista de frutas a recoger |

## 3. Cómo hace cada cosa (y qué hay en Redzure)

### Noclip

- Night Hub: `Player.Noclip(true)` pone `CanCollide = false` en todas las
  partes del personaje (`HumanoidRootPart` incluido; en Blox Fruits el HRP ya
  viene sin colisión). Se probó en vivo: 31/31 partes sin colisión.
- Redzure: `modules/movement.luau` hace lo mismo en `RunService.Stepped`,
  guarda el estado original de cada parte y lo restaura al apagar.

### Movimiento y velocidad

- Night Hub: `ZPWalkSpeed` (bool), `ZPJump = 70`, `ZPSpeedX = 1.3`,
  `Player.SkyJump`, `Player.Kick`, `MoveTo` (mover el personaje) y
  `Player.Noclip`. En partida normal el personaje corre con `WalkSpeed = 16`.
- Redzure: `movement:SetWalkSpeed` (100..500, mantiene la velocidad),
  `SetJumpPower` (50..500, nuevo), `travel` mueve el personaje y el barco por
  CFrame igual que Night Hub (el barco no manda remoto).

### Auto farm

- Night Hub: elige el mob más cercano dentro de `ZFRadius = 400`, se coloca a
  `ZFFarmY = 25` studs sobre el mob, ataca cada `ZFAttackDelay = 0.1 s` con
  `Combat.registerAttack` y manda `RE/RegisterAttack` + `RE/RegisterHit` con
  pares `{Model, Part}`. `BringEnabled` trae mobs en un radio de 300.
- Redzure: `modules/farm.luau` ancla el HRP a 25 studs sobre el objetivo y
  `modules/hits.luau` manda `RE/RegisterAttack` y `RE/RegisterHit` con un par
  `{Model, Part}`. El radio por defecto de Redzure es 2000; se puede bajar si
  se quiere imitar el de Night Hub.

### Frutas

- Las frutas del suelo son `Tool` en `workspace` (el ejemplo vivo fue
  `Sand Fruit` con un hijo `Fruit` y `Handle`). `workspace.Fruit1` es una
  estatua, no una fruta.
- Recoger = teletransportar el HRP al `Handle` y llamar
  `firetouchinterest(hrp, handle, 0)` y `1`. Verificado en vivo: la fruta
  desapareció de `workspace` y entró al inventario.
- Night Hub: `AutoFindFruit`, `FruitPick` (lista multi), `AutoStoreFruit`,
  `AutoBuyFruit`, `AutoRandomFruit`, `ZGearSnipeFruits`.
- Redzure: `modules/fruits.luau` (nuevo) busca el `Tool` de fruta más cercano,
  hace TP + touch y vuelve a la posición anterior. Control en el panel FARM
  (`AUTO FRUTAS`).

### Combate y remotos

- `RE/RegisterAttack(0.667, 1)` y `RE/RegisterHit` con pares `{Model, Part}`.
- `EquipEvent` para equipar herramientas (`CommF_ EquipEvent`).
- `CommF_:InvokeServer("BuyBoat", "Brigade")` para el barco.
- `ShipEvent` no se usa para mover el barco (ver `contexto.md`).

## 4. Lo que no se copió

- La VM de Luraph y el key system (no se tocan).
- Las 18 pestañas y 413 filas completas: son funciones por juego (raids,
  bosses, gear, pesca, razas). Redzure porta lo principal y lo amplía cuando
  hace falta.
- El estado interno de `Task`/`Jobs` de Night Hub: Redzure usa `task.spawn`
  con `task.wait` en cada módulo.
