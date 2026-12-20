# Remotos observados en Night Hub (Blox Fruits)

`remote-out` = lo que el cliente manda al servidor (`FireServer`/`InvokeServer`).
`remote-in` = lo que el servidor manda al cliente (`OnClientEvent`).

## Salida (cliente -> servidor)

| Remoto | Método | Argumentos vistos | Uso |
| --- | --- | --- | --- |
| `CommF_` | InvokeServer | `("SetLastSpawnPoint", "Loaf" / "Peanut" / "SeaCastle" / "Default" / "Hydra2")` | Guardar punto de aparición |
| `CommF_` | InvokeServer | `("FireCannon", Vec3(...))` | Cañón del barco (no mueve el barco) |
| `CommF_` | InvokeServer | `("BuyBoat", nombre)` (visto en otros hubs) | Comprar barco; nombre válido: `"Brigade"` |
| `Location` | FireServer | `Part(Region61)` / `nil` | Avisar en qué región está el jugador |
| `EquipEvent` | FireServer | `(true)` / `(false)` | Equipar o guardar herramienta |
| `RE/RegisterAttack` | FireServer | `(0.6666, 1)` | Registrar ataque de arma |
| `RF/GachaNetworkRF` | InvokeServer | `{SpokeNPC="Blox Fruit Gacha", Context="Check", BoxName="Halloween26Gacha" / "ZiolesGacha"}` | Revisar gachas |
| `RemoteFunction` | InvokeServer | `("progress")` | Consultar progreso |
| `GetUpdates` | InvokeServer | `()` | Pedir novedades del juego |
| `ShipServiceEvent` | FireServer | `(Model(PirateBrigade), CFrame(...))` y `()` | Apareció en una grabación anterior; **no** se usó al viajar |

## Entrada (servidor -> cliente)

| Remoto | Argumentos vistos | Uso |
| --- | --- | --- |
| `Ship` | `({uuid, 1, "__StreamedObject", false, Model(MarineBrigade)}, true/false, {Owner = Player})` | Barco creado / abordado (`true`) o expulsado / retirado (`false`) |
| `Chest` | `(Part(Chest1/2/3), true/false)` | Abrir o cerrar cofre |
| `Stats` | `(Model(jugador), "Hunger"/"SpeedMultiplier"/"DashLength", valor)` | Estadísticas del personaje |
| `CommE` | `("Notify", texto, duración, nil)` | Notificaciones (compras, avisos, recompensas) |
| `CommE` | `("ItemChanged", {datos}, "equip", id)` | Cambio de objeto (maestría, etc.) |
| `CommE` | `("SafeZone", true/false)` | Entrar o salir de zona segura |
| `SetLocalMovers` | `("BodyPosition", Vec3(...))` | Teletransporte (volver de raid) |
| `Raids` | `("StartTimer", 750)` / `("Finished")` | Inicio y fin del raid |
| `UsedRaceSkill` | `()` | Habilidad de raza usada |
| `TweenEvent` | `("RunTween"/"Destroy", objeto, {...}, {...}, 900)` | Animaciones y efectos (ruido) |
| `QuestUpdate` | `(nil)` | Actualizar misión |
| `RE/FishIndexUpdated` | `("ReceivedFishInventory", {...})` | Inventario de peces |
| `RE/OnItemValueChanged` | `({...})` | Valores de objetos equipados |
| `RE/GuideTracker` | `("BonusMomentsReward", "ClearDefaultOverride")` | Guía de recompensas |
| `RumbleEvent` | aparece en golpes (ruido) | Combate |
