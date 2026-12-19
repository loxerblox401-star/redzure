# AGENTS.md — Redzure

Reglas estrictas de arquitectura para el framework **Redzure** (Luau puro, cliente).
Todo agente o colaborador debe cumplirlas en todos los módulos.

## 1. Luau puro y agnóstico al entorno

- Escribe solo Luau estándar y limpio (`--!strict` cuando aplique).
- Nunca asumas arquitectura servidor-cliente: no uses `RemoteEvent`, `RemoteFunction`, `ServerScriptService` ni `ReplicatedStorage` como contrato.
- Toda la lógica vive en módulos de cliente independientes y se puede cargar sin un servidor.

## 2. Inyección de dependencias (Adapters)

- Un módulo no llama directamente a servicios externos.
- Si un módulo necesita HTTP (por ejemplo, consultar una API REST y decodificar con `HttpService:JSONDecode`) o leer/guardar archivos locales, recibe esas funciones inyectadas en `Init(deps)`:
  - `deps.httpGet`
  - `deps.readFile`
  - `deps.writeFile`
- El núcleo debe quedar 100% desacoplado y testeable: en pruebas se pueden pasar dobles (mocks) de esas funciones.
- No guardes estado global ni acceso directo a `HttpService` dentro de la lógica de negocio; el adaptador se encarga.

## 3. Ciclo de vida modular

- Cada módulo en `modules/` devuelve una tabla con:
  - `Init(deps)` — recibe dependencias y prepara el módulo.
  - `Toggle(state)` — activa o desactiva el comportamiento del módulo.
  - `Destroy()` — libera recursos del módulo.
- `Destroy()` siempre desconecta todas las `RBXScriptConnection` creadas por el módulo.
- No uses bucles sin `task.wait()` (ni `while true do` vacíos) que puedan bloquear el hilo.
- Un módulo destruido no debe seguir reaccionando a eventos ni ejecutando tareas.

## 4. Identidad visual (Redzure UI)

Cuando se diseñe interfaz con `ScreenGui`, se usa esta paleta:

| Uso           | Color     |
| ------------- | --------- |
| Fondo oscuro mate | `#121216` |
| Acento rojo carmesí | `#E63946` |
| Acento azul eléctrico | `#00B4D8` |

- El fondo base es `#121216` (oscuro mate).
- Los acentos usan `#E63946` (rojo carmesí) o `#00B4D8` (azul eléctrico).
- Respeta estos colores en todos los componentes de UI nuevos.
