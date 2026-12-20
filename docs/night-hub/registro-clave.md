# Líneas clave de los registros

Extractos limpios para no repetir el spam de posiciones y de combate.

## Grabación larga (416 s)

### Viaje en barco desde Hydra (compra y abordaje)

```
[294.257] remote-in CommE("Notify", "Bought <Brigade> for <Color=Green>$600<Color=/>")
[296.713] state Running -> Seated
[296.735] remote-in Ship({"95ba64a7-...",1,"__StreamedObject",false,Model(MarineBrigade)}, true, {Owner=Player(...)})
[296.752] tool desequipado Pole (1st Form)
[296.754] remote-out FireServer EquipEvent (false)
[296.923] pos x=3223.1 y=31.9 z=2311.0 state=Seated walkspeed=120 tool=-
[297.129] pos x=3146.4 y=72.2 z=2262.1 state=Seated walkspeed=120 tool=-
[297.339] pos x=3065.7 y=114.8 z=2210.6 state=Seated walkspeed=120 tool=-
[297.550] pos x=2986.6 y=156.6 z=2160.0 state=Seated walkspeed=120 tool=-
[297.758] pos x=2909.7 y=163.8 z=2110.5 state=Seated walkspeed=120 tool=-
[298.179] pos x=2748.6 y=163.8 z=2006.0 state=Seated walkspeed=120 tool=-
... (vuelo recto a y=163.8, ~420 studs/s, sin remotos de barco) ...
[316.431] remote-out InvokeServer CommF_ ("SetLastSpawnPoint", "SeaCastle")
... (sigue el vuelo recto) ...
[318.398] state Seated -> Running
[318.525] remote-in Ship({"4d402617-...",1,"__StreamedObject",false,Model(MarineBrigade)}, false, {Owner=Player(...)})
[319.009] pos x=-4990.9 y=232.3 z=-2918.0 state=Running walkspeed=120 tool=-
[319.016] remote-in CommE("SafeZone", true)
[319.217] pos x=-5018.5 y=285.0 z=-2937.2 state=Running walkspeed=108 tool=-
[319.430] remote-in CommE("Notify", "Loading map...", 7.5, nil)
```

Punto clave: entre el abordaje (`296.735`) y la salida (`318.398`) **no hay
ningún remote de movimiento de barco**. Solo `pos` y `state`.

### Segundo viaje en barco (a la zona de raid)

```
[296.754] ... (fin del viaje anterior)
[318.398] state Seated -> Running
[318.525] remote-in Ship({...}, false, {Owner=Player(...)})
...
[326.925] remote-in CommE("Notify", "<Color=Red>Welcome to the Raids event.<Color=/>", 6, nil)
```

### Inicio de raid

```
[335.993] remote-in CommE("Notify", "<Color=Green>GO!<Color=/>", 1.5, nil)
[335.993] remote-in Raids("StartTimer", 750)
...
[363.605] remote-in CommE("Notify", "<Color=Green>Island #1 cleared!<Color=/>", 6, nil)
[363.606] remote-in CommE("Notify", "Air Jumps available: 1", 6, nil)
...
[400.748] remote-in CommE("Notify", "<Color=Green>Island #2 cleared!<Color=/>", 6, nil)
...
[269.813] remote-in Raids("Finished")
[271.321] remote-in CommE("Notify", "You completed the raid with 09:32 time left.", 6, nil)
[272.846] remote-in SetLocalMovers("BodyPosition", Vec3(-433.7,19.5,5463.8))
```

### Combate normal (ruido)

```
[4.395] remote-in Ship({...}, false, {Owner=Player(...)})
[4.262] state Seated -> Running
[7.355] tool Activated Pole (1st Form)
[7.355] remote-out FireServer RE/RegisterAttack (0.6666666865348816, 1)
[9.095] remote-in Stats(Model(roblox_user_...), "Hunger", 0)
[9.095] remote-in CommE("Notify", "Earned <Color=Green>$1142<Color=/>")
[9.095] remote-in QuestUpdate(nil)
[16.362] remote-in TweenEvent("RunTween", MeshPart(LightSlash), {...}, {Transparency=1}, 900)
[18.098] remote-in CommE("Notify", "<Color=Green><Pole (1st Form)> MASTERY LEVEL UP!<Color=/> (470)")
```

## Grabación anterior (51 s, la primera)

- Barco `PirateBrigade` movido sentado (`Seated walkspeed=120`).
- `remote-out FireServer ShipServiceEvent (Model(PirateBrigade), CFrame(...))`
  y `remote-out FireServer ShipServiceEvent ()`.
- `remote-in Ship({"15b1b73e-...",1,"__StreamedObject",false,Model(MarineBrigade)}, false, {Owner=Player})`.
- `remote-out InvokeServer CommF_ ("FireCannon", Vec3(...))`.
- `remote-out FireServer Location (Part(Region61))` y `FireServer Location (nil)`.
- Nota: en esa grabación `ShipServiceEvent` salió con el barco; en la
  grabación larga de viaje en barco no salió nunca. Por eso no se usa para
  moverse.
