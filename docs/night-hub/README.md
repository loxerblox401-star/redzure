# Night Hub — recopilación de estudio

Todo lo que aprendimos observando a Night Hub (otro script de Blox Fruits) con
el logger de Redzure (`logger_loader.lua`). Sirve como contexto para mejorar
`modules/travel.luau`, `modules/logger.luau` y el resto de módulos.

> Nota: esto es **observación**, no es el código fuente de Night Hub. Lo que
> hay aquí salió de los registros de remotos, posiciones y estados, más
> búsquedas en la web sobre cómo se mueve el barco.

## Archivos

| Archivo | Contenido |
| --- | --- |
| `contexto.md` | Reglas del juego, viaje en barco, raids y comparación con Redzure |
| `remotos.md` | Tabla de remotos observados (entrada y salida) y qué hacen |
| `registro-clave.md` | Líneas clave de los registros con su tiempo |
| `referencia-codigo.md` | Patrones de código equivalentes y dónde están en Redzure |
| `ingenieria-inversa.md` | API de `__NightZHub`, flags, valores reales y qué se portó a Redzure |

## Resumen corto

- El barco se mueve **solo en el cliente** (CFrame). Night Hub no manda
  ningún remote para moverlo.
- El barco comprado con nombre válido es `"Brigade"` ($600) y el modelo que
  aparece es `MarineBrigade` (o `PirateBrigade` del lado pirata).
- El viaje en barco pone la posición en `y = 163.8` fijo sobre el mar.
- Al llegar a la isla, el asiento se libera (`Seated -> Running`) y el
  personaje sube a la isla.
- En la recopilación anterior apareció `ShipServiceEvent`, pero en el viaje
  en barco largo (416 s) **no se usó ni una vez**. No hace falta para viajar.
- Los raids y el combate generan mucho ruido (`TweenEvent`, `CommE Notify`,
  `Stats`, `Chest`). No aportan nada al viaje.

## Cómo se obtuvieron los datos

1. Se ejecutó el loader de registro de Redzure:
   ```lua
   loadstring(game:HttpGet("https://raw.githubusercontent.com/loxerblox401-star/redzure/main/logger_loader.lua?v=" .. os.time()))()
   ```
2. Se dejó a Night Hub hacer lo suyo: viajar en barco, comprar barco, pelear
   y hacer raids.
3. Se leyeron los registros (`remote-in`, `remote-out`, `pos`, `state`).
4. Se contrastó con búsquedas web de otros hubs de Blox Fruits.
