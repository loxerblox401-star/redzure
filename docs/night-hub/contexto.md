# Contexto — cómo funciona Blox Fruits según los registros

## Mapa y alturas

- El mar está a nivel bajo. El barco vuela a `y = 163.8` cuando va en línea
  recta sobre el agua.
- Las islas normales están a `y ≈ 50–100` (por ejemplo el área de Hydra a
  `y = 80`).
- Las islas de raid están lejos, en `x ≈ 71500–71900` y
  `z ≈ -15000` a `-22600`, con el suelo a `y ≈ 45–55`.
- Volver de un raid teletransporta al jugador con
  `SetLocalMovers("BodyPosition", Vec3(...))` a la zona de salida.

## Viaje en barco (lo importante)

Secuencia observada al viajar de Hydra a otra isla:

1. El hub compra el barco: aviso `Bought <Brigade> for $600`.
2. Aparece y se sube: `state Running -> Seated`,
   `Ship({uuid, 1, "__StreamedObject", false, Model(MarineBrigade)}, true, {Owner=Player})`.
3. El personaje queda `Seated`, `walkspeed=120`, y el barco sube en diagonal
   hasta `y = 163.8`.
4. Vuela recto a unos **400–430 studs/s** (cambia ~50 studs cada 0.2 s).
5. **No se envía ningún remote mientras vuela.** Solo cambia la posición del
   barco en el cliente.
6. Al llegar: `state Seated -> Running`,
   `Ship({...}, false, {Owner=Player})` y el personaje sube a la isla con
   `walkspeed=108` en zona segura.
7. A veces hace `FireCannon` (`CommF_ ("FireCannon", Vec3(...))`) pero solo
   como acción del barco, no para moverse.

Detalle del barco:

- Nombre de compra confirmado: `"Brigade"` (precio $600).
- Modelo que crea el servidor: `MarineBrigade` (o `PirateBrigade`).
- El objeto `Ship` que llega al cliente trae `{Owner = Player}` y el modelo.
- El barco se identifica por `workspace.Boats` y su hijo/atributo `Owner`.

## Otros hubs (búsqueda web)

- Hubs como REDZ y Defy mueven el barco con `TweenService` o CFrame directo
  sobre `boat.PrimaryPart` (en el cliente). No usan remoto de movimiento.
- Para comprar barco usan `CommF_:InvokeServer("BuyBoat", nombre)`.
- Confirma que el enfoque de Redzure (mover el barco en el cliente) es el
  mismo que usan los demás.

## Movimiento del personaje

- Night Hub lleva `walkspeed = 120` fijo en todo momento (corriendo, en
  raid, etc.). En zona segura el juego lo baja a 108.
- Salta y planea mucho (`Running -> Freefall -> Running`).
- Redzure lo limita a propósito: pie máximo 350, barco máximo 450, y bloquea
  el movimiento mientras viaja.

## Raids (ruido, no útil para viaje)

- Avisos con cuenta atrás `3`, `2`, `1`, `GO!` y `Raids("StartTimer", 750)`.
- Al limpiar cada isla: `Island #N cleared!`, `Air Jumps available: N`.
- Jefe: `BOSS SPAWNING IN...` y cuenta atrás.
- Final: `Raids("Finished")`, aviso de recompensa (`ƒ1000`) y teletransporte
  con `SetLocalMovers("BodyPosition", ...)`.
- El resto es combate: `TweenEvent`, `Chest`, `Stats`, `Notify`, `QuestUpdate`.

## Comparación con Redzure (`modules/travel.luau`)

| Regla | Night Hub (observado) | Redzure |
| --- | --- | --- |
| Mover barco | CFrame en el cliente | CFrame directo en `PrimaryPart` + mismas partes |
| Volar | Recto, `y=163.8` | Línea recta al destino |
| Comprar barco | `"Brigade"` ($600) | Lista con `"Brigade"`, prueba nombres |
| Al llegar | Expulsa del asiento y sube a la isla | Baja y termina el viaje |
| Velocidad | ~420 studs/s | Pie 350 máx, barco 450 máx |
| Remoto de barco | Ninguno | Ninguno |
| `ShipServiceEvent` | No usado al viajar | No usado |

## Pendiente / ideas

- Filtrar en `modules/logger.luau` el ruido de raids y combate si se quiere
  un registro más corto: `Stats`, `CommE`, `QuestUpdate`, `TweenEvent`,
  `Chest`, `Raids`, `UsedRaceSkill`, `RE/FishIndexUpdated`.
- Se podría usar `Ship` entrante (`{Owner = Player}`) para detectar el barco
  propio al instante en vez de escanear `workspace.Boats`.
