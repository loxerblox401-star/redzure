# Redzure

Framework modular en Luau puro para Roblox. Incluye autenticación con Work.ink, noclip, velocidad fija e interfaz gráfica. Se carga de forma remota desde un repositorio de GitHub.

## Estructura

```
init.luau              Punto de entrada remoto (descarga y compila los módulos)
loader.lua             Punto de entrada local (inyecta dependencias del entorno)
logger_loader.lua      Loader solo de registro (remotos, teclas, posicion) para analizar
modules/auth.luau      Validación de tokens Work.ink y sesión guardada
modules/movement.luau  Noclip, velocidad fija (16–500) y salto (50–500)
modules/hits.luau      Hit Near Mobs con rango y delay configurables
modules/logger.luau    Grabador de eventos y remotos
modules/netwatch.luau  Hook compartido de FireServer/InvokeServer
modules/travel.luau    Viaje entre islas (vuelo por el aire y barco)
modules/fruits.luau    Auto recoger frutas del suelo (TP + firetouchinterest)
modules/ui.luau        Ventana principal y paneles TRAVEL y FARM
bridge_night_hub.luau  Subpestaña REDZURE dentro de Night Hub (noclip, hit near, farm, frutas, velocidad)
redzure.txt            Copia exacta del script de Night Hub (mismo SHA), renombrada a Redzure
redzure_brand.luau     Cambia la marca de la interfaz: NIGHT HUB -> REDZURE y Discord -> "loxer estuvo aqui"
AGENTS.md              Reglas de arquitectura
docs/night-hub/        Estudio de Night Hub (contexto, remotos e ingenieria-inversa.md)
```

## Carga remota

1. Sube `init.luau` y la carpeta `modules/` a la raíz de tu repositorio.
2. Edita `loader.lua` y pon la URL raw de tu repo en `REPO_BASE_URL`, por ejemplo:
   ```lua
   local REPO_BASE_URL = "https://raw.githubusercontent.com/usuario/redzure/main"
   ```
3. Ejecuta `loader.lua` en un entorno que permita `loadstring` y HTTP.

Loader recomendado (resuelve el ultimo SHA y descarga todo desde una URL inmutable para saltarse el cache de la rama `main`):

```lua
local api = request({Url = "https://api.github.com/repos/loxerblox401-star/redzure/commits/main", Method = "GET"})
local sha = game:GetService("HttpService"):JSONDecode(api.Body).sha
getgenv().RedzureRepoRef = sha
local u = "https://raw.githubusercontent.com/loxerblox401-star/redzure/" .. sha .. "/loader.lua"
local r = request({Url = u, Method = "GET"})
assert(type(r.Body) == "string", "No se pudo descargar loader.lua")
loadstring(r.Body)()
```

Los archivos que se descargan son `init.luau`, `modules/*.luau`.

## Puente con Night Hub

Ejecuta Night Hub normal con tu key. Después ejecuta:

```lua
loadstring(game:HttpGet("https://raw.githubusercontent.com/loxerblox401-star/redzure/main/bridge_night_hub.luau?v=" .. os.time()))()
```

Crea la subpestaña `REDZURE` dentro de `FARM` en Night Hub con NOCLIP, HIT NEAR, AUTO FARM, AUTO FRUTAS y VELOCIDAD, conectados a los módulos de Redzure. Oculta la ventana propia de Redzure. No toca el key system.

## Redzure como copia de Night Hub

`redzure.txt` es el script de Night Hub copiado tal cual (mismo SHA-256). Para cambiarle la marca a la interfaz, ejecuta despues de cargarlo:

```lua
loadstring(game:HttpGet("https://raw.githubusercontent.com/loxerblox401-star/redzure/main/redzure_brand.luau?v=" .. os.time()))()
```

Cambia `NIGHT HUB`, `NIGHTZ` y `NIGHT` por `REDZURE`, oculta el boton de Discord y pone `loxer estuvo aqui` en su lugar. No toca la VM ni el key system. Control: `getgenv().__RedzureBrand` (`Destroy()`).

## Loader de registro

Para grabar lo que pasa en la partida sin abrir la UI de Redzure:

```lua
loadstring(game:HttpGet("https://raw.githubusercontent.com/loxerblox401-star/redzure/main/logger_loader.lua?v=" .. os.time()))()
```

Empieza a grabar solo. Guarda `redzure_log.txt` cada 5 s. Con `RightControl` termina, guarda y copia el registro al portapapeles. Se controla con `getgenv().RedzureLog` (`Stop()`, `Save(true)`, `GetLog()`, `IsRecording()`, `Destroy()`).

## Dependencias del entorno

`loader.lua` inyecta:

- `httpGet(url)`: usa `HttpService:GetAsync(url, true)`. Activa *Allow HTTP Requests* en Roblox Studio.
- `readFile(path)` y `writeFile(path, data)`: usan las funciones globales `readfile` y `writefile` si existen en el entorno.
- `getGuiParent()`: devuelve el `PlayerGui` del jugador local.
- `repoBaseUrl`: constante `REPO_BASE_URL` de `loader.lua`.

El repo debe ser público si no usas token en `httpGet`.

## Configuración

En `loader.lua`:

- `REPO_BASE_URL`: URL raw del repositorio.
- `BYPASS_AUTH = true`: omite la validación Work.ink para pruebas locales. En producción usa `false`.

En `init.luau`, `Init(deps)` acepta además `filePath` (por defecto `"redzure_session.json"`) y `baseUrl` (por defecto `https://work.ink`).

## Paleta

- Fondo oscuro mate: `#121216`
- Rojo carmesí: `#E63946`
- Azul eléctrico: `#00B4D8`

## Notas

- `loadstring` solo está disponible en entornos que lo permiten (ejecutores o servidor de Roblox), no en un `LocalScript` normal.
- En Roblox estándar no hay `readfile` ni `writefile`; el guardado de la sesión devolverá error hasta que se inyecten esas funciones.
- Sin probar en ejecución en Roblox ni contra Work.ink. Solo se verificó la sintaxis con `luau-compile`.
