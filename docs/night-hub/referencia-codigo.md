# Referencia de código

No tenemos el código fuente de Night Hub. Estos son los patrones equivalentes
que hacen lo mismo que observamos, y dónde están en Redzure.

## Mover el barco en el cliente (como Night Hub)

El barco se mueve poniendo el CFrame de su `PrimaryPart` y desplazando el
resto de partes lo mismo. Está en `modules/travel.luau`, función `moveBoat`:

```lua
local function moveBoat(cframe: CFrame)
	local pivot = boat.PrimaryPart or basePart
	if not pivot then
		return
	end
	local delta = cframe.Position - pivot.Position
	pivot.CFrame = cframe
	for _, item in ipairs(boat:GetDescendants()) do
		if item:IsA("BasePart") and item ~= pivot then
			item.CFrame = item.CFrame + delta
		end
	end
end
```

## Comprar barco

```lua
-- Prueba nombres hasta que el juego acepte uno.
local BOAT_NAMES = { "Dinghy", "PirateSloop", "PirateBasic", "Sloop", "PirateBrigade", "Brigade", "Guardian" }
CommF_:InvokeServer("BuyBoat", name)
```

Nombre confirmado en el registro: `"Brigade"` ($600).

## Detectar el barco propio

En `modules/travel.luau` se revisan los hijos de `workspace.Boats`:

- Hijo `Owner` (ObjectValue con `Value == player`, o nombre/usuario).
- Atributos `Owner`, `OwnerName`, `OwnerUserId`, `UserId`.
- Asiento `VehicleSeat` o `Seat`.

Idea pendiente: escuchar el remoto `Ship` entrante
(`Ship(datos, true, {Owner = Player})`) para detectar el barco al instante.

## Vuelo recto

En `modules/travel.luau`, `_flyAir` y `_flyBoat` mueven en línea recta al
destino (`toPos + (0, 3, 0)` a pie, `toPos + (0, 6, 0)` en barco) en cada
`Heartbeat`, sin puntos intermedios.

## Bloqueo de movimiento durante el viaje

`_blockMovement()` guarda `WalkSpeed`, `JumpPower` y `JumpHeight` del
Humanoid y los pone a 0. `_restoreMovement()` los restaura al terminar,
al apagar o al destruir el módulo.

## Límites de velocidad de Redzure

- A pie: 100 a 350.
- En barco: 100 a 450.

## Loader de registro usado para estudiar

```lua
loadstring(game:HttpGet("https://raw.githubusercontent.com/loxerblox401-star/redzure/main/logger_loader.lua?v=" .. os.time()))()
```

El logger está en `modules/logger.luau`. Filtros de ruido y resumen de
remotos enviados están en ese archivo.
