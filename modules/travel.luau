--[[
	Redzure — modules/travel.luau

	Viaje entre islas de Blox Fruits. El script detecta solo el mar actual. El
	jugador solo elige la isla destino.

	Reglas de viaje:
		- Nunca se viaja a nivel del agua (el agua mata). Siempre se va por el
		  aire, por encima del mar.
		- Si tienes un barco cerca: lo usas y vuelas con el (velocidad max 500).
		- Si no tienes barco:
			- Si el destino esta mas lejos que el Boat Dealer mas cercano: vas
			  volando al dealer, compras un barco y vuelas con el al destino.
			- Si no, vas volando directo al destino (velocidad max 500).
		- En el Mar 3, si conviene, usa los portales rapidos (Castle on the Sea,
		  Mansion/Floating Turtle, Hydra y Tiki Outpost). Detecta el
		  teletransporte y sigue la ruta desde el nuevo punto.
		- Mientras dura el viaje se bloquea el movimiento por completo:
		  HumanoidRootPart anclado, controles desactivados, LocalScripts del
		  juego desactivados (sin teclas, dashes, soru ni habilidades),
		  herramientas desequipadas, velocidad y salto en 0, y noclip total
		  (sin colisiones) para evitar obstaculos.

	Ciclo de vida (AGENTS.md):
		Init(deps)      deps.player y deps.logger son opcionales.
		Toggle(state)   Empieza o detiene el viaje (nil = invertir).
		Destroy()       Detiene el viaje, restaura el movimiento y libera todo.

	Metodos publicos:
		SetSea(n) / GetSea()             Mar actual (1..3).
		SetDestination(id) / GetDestination()
		GetIslands()                     Lista de islas del mar actual { id, name, pos }.
		CurrentIslandId()                Isla mas cercana al personaje.
		Refresh()                        Vuelve a detectar el mar.
		SetWalkSpeed(n) / SetBoatSpeed(n)    Velocidad: a pie 100..500, barco 100..500.
		PlanPreview()                    Texto con la ruta optima (para la UI).
		SetStatusListener(fn)            fn(texto) cuando cambia el estado.
		IsRunning() / GetStatus()
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local MIN_SPEED = 100
local MAX_WALK_SPEED = 500
local MAX_BOAT_SPEED = 500
local DEFAULT_WALK_SPEED = 300
local DEFAULT_BOAT_SPEED = 500

local STOP_DISTANCE = 10
local DEALER_STOP_DISTANCE = 10
local BOAT_GRAB_DISTANCE = 600

-- Tiempos estimados (segundos) que usa el planificador.
local BUY_TIME = 2.0
local BOARD_TIME = 1.2
local BOAT_EDGE_OVERHEAD = 0.6

-- Nombres posibles del remoto BuyBoat (se prueban en orden hasta que aparezca
-- un barco tuyo en workspace.Boats).
-- "Brigade" es el nombre que compra Night Hub ($600) y el que el juego
-- acepta; se prueba primero y luego otros por si acaso.
local BOAT_NAMES = { "Brigade", "PirateBrigade", "Dinghy", "PirateSloop", "PirateBasic", "Sloop", "Guardian" }

local SEA_PLACE_IDS = {
	[2753915549] = 1,
	[4442272183] = 2,
	[79091703265657] = 2,
	[7449423635] = 3,
	[100117331123089] = 3,
}

-- Islas por mar. Las posiciones son coordenadas aproximadas del punto de
-- aparicion de cada isla (se pueden ajustar sin tocar la logica).
local ISLANDS = {
	[1] = {
		{ id = "starter", name = "Starter Island", pos = Vector3.new(1037, 16, 1427) },
		{ id = "middle_town", name = "Middle Town", pos = Vector3.new(-655, 7, 1587) },
		{ id = "jungle", name = "Jungle", pos = Vector3.new(-1600, 36, 150) },
		{ id = "pirate_village", name = "Pirate Village", pos = Vector3.new(-1140, 14, 3850) },
		{ id = "desert", name = "Desert", pos = Vector3.new(1000, 10, 4430) },
		{ id = "frozen_village", name = "Frozen Village", pos = Vector3.new(1300, 90, -1330) },
		{ id = "marine_fortress", name = "Marine Fortress", pos = Vector3.new(-4500, 20, 4300) },
		{ id = "skylands", name = "Skylands", pos = Vector3.new(-4652, 873, -1754) },
		{ id = "prison", name = "Prison", pos = Vector3.new(4850, 5, 740) },
		{ id = "colosseum", name = "Colosseum", pos = Vector3.new(-1535, 7, -3014) },
		{ id = "magma_village", name = "Magma Village", pos = Vector3.new(-5290, 12, 8450) },
		{ id = "underwater_city", name = "Underwater City", pos = Vector3.new(61163, 5, 1819) },
		{ id = "fountain_city", name = "Fountain City", pos = Vector3.new(5200, 10, 4050) },
	},
	[2] = {
		{ id = "rose", name = "Kingdom of Rose", pos = Vector3.new(-388, 73, 302) },
		{ id = "green_zone", name = "Green Zone", pos = Vector3.new(-2448, 73, -3150) },
		{ id = "graveyard", name = "Graveyard", pos = Vector3.new(-5380, 9, -710) },
		{ id = "snow_mountain", name = "Snow Mountain", pos = Vector3.new(561, 401, -5290) },
		{ id = "hot_cold", name = "Hot and Cold", pos = Vector3.new(-6020, 15, -5000) },
		{ id = "cursed_ship", name = "Cursed Ship", pos = Vector3.new(923, 126, 32885) },
		{ id = "ice_castle", name = "Ice Castle", pos = Vector3.new(5400, 28, -6230) },
		{ id = "forgotten_island", name = "Forgotten Island", pos = Vector3.new(-3050, 238, -10150) },
		{ id = "usoap_island", name = "Usoap Island", pos = Vector3.new(4816, 8, 2860) },
		{ id = "flamingo_mansion", name = "Flamingo Mansion", pos = Vector3.new(-317, 331, 597) },
	},
	[3] = {
		{ id = "port_town", name = "Port Town", pos = Vector3.new(-290, 7, 5300) },
		{ id = "hydra", name = "Hydra Island", pos = Vector3.new(5750, 610, -280) },
		{ id = "great_tree", name = "Great Tree", pos = Vector3.new(2276, 25, -6490) },
		{ id = "floating_turtle", name = "Floating Turtle", pos = Vector3.new(-12460, 375, -7550) },
		{ id = "castle", name = "Castle on the Sea", pos = Vector3.new(-5050, 315, -3150) },
		{ id = "sea_of_treats", name = "Sea of Treats", pos = Vector3.new(-1200, 50, -11150) },
		{ id = "haunted_castle", name = "Haunted Castle", pos = Vector3.new(-9500, 142, 5550) },
		{ id = "peanut_land", name = "Peanut Land", pos = Vector3.new(-2000, 50, -10500) },
		{ id = "ice_cream", name = "Ice Cream Island", pos = Vector3.new(-820, 65, -11000) },
		{ id = "tiki_outpost", name = "Tiki Outpost", pos = Vector3.new(-16200, 9, 420) },
	},
}

local ISLAND_INDEX = {}
for sea, list in pairs(ISLANDS) do
	ISLAND_INDEX[sea] = {}
	for _, island in ipairs(list) do
		ISLAND_INDEX[sea][island.id] = island
	end
end

-- Portales rapidos del Mar 3 (requieren derrotar a rip_indra para Castle <->
-- Mansion/Hydra, y a Tyrant of the Skies para Castle <-> Tiki Outpost).
-- Posiciones aproximadas de respaldo; primero se buscan las partes reales
-- llamadas "Portal" cerca de cada isla.
local PORTAL_KEYWORDS = {
	floating_turtle = { "mansion", "turtle" },
	hydra = { "hydra" },
	tiki_outpost = { "tiki" },
	castle = { "castle" },
}
local PORTAL_FALLBACK = {
	castle = Vector3.new(-5050, 330, -3150),
	floating_turtle = Vector3.new(-12460, 385, -7550),
	hydra = Vector3.new(5750, 620, -280),
	tiki_outpost = Vector3.new(-16200, 20, 420),
}
local PORTAL_WAIT = 8.0
local PORTAL_ENTRY = 6

local Travel = {}
Travel.__index = Travel
Travel.MIN_SPEED = MIN_SPEED
Travel.MAX_WALK_SPEED = MAX_WALK_SPEED
Travel.MAX_BOAT_SPEED = MAX_BOAT_SPEED

local function clampSpeed(value: any, fallback: number, maxSpeed: number): number
	local number = tonumber(value)
	if not number or number ~= number then
		return fallback
	end
	return math.floor(math.clamp(number, MIN_SPEED, maxSpeed) + 0.5)
end

-- ---------------------------------------------------------------------------
-- Ciclo de vida
-- ---------------------------------------------------------------------------

function Travel.Init(deps: any)
	local self = setmetatable({}, Travel)
	deps = deps or {}

	self._player = deps.player or Players.LocalPlayer
	self._logger = deps.logger
	self._onStatus = nil
	self._status = "Listo"
	self._destroyed = false
	self._running = false
	self._thread = nil
	self._savedMove = nil
	self._savedCollide = nil
	self._controls = nil
	self._movement = deps.movement
	self._disabledScripts = nil
	self._toolConnection = nil
	self._blockAt = 0
	self._inBoat = false
	self._portalsCache = nil
	self._portalsAt = nil

	self._commF = nil
	self._dealersCache = nil
	self._dealersAt = nil

	self._sea = SEA_PLACE_IDS[game.PlaceId] or 1
	self._destination = nil
	self._walkSpeed = DEFAULT_WALK_SPEED
	self._boatSpeed = DEFAULT_BOAT_SPEED

	local root = self:_getRoot()
	local startPos = if root then root.Position else ISLANDS[self._sea][1].pos
	self._destination = self:_nearestIslandId(startPos) or ISLANDS[self._sea][1].id

	self:_detectSea(true)

	return self
end

-- state == nil invierte el estado actual.
function Travel:Toggle(state: any)
	if self._destroyed then
		return
	end

	local enabled
	if state == nil then
		enabled = not self._running
	else
		enabled = state == true
	end

	if enabled == self._running then
		return
	end

	if enabled then
		self._running = true
		self._thread = task.spawn(function()
			local ok, err = pcall(function()
				self:_run()
			end)
			self:_restoreMovement()
			if not ok then
				warn("[Redzure/travel] " .. tostring(err))
				self._running = false
				self._thread = nil
				self:_setStatus("Error en el viaje")
			end
		end)
	else
		self._running = false
		self._thread = nil
	end
end

function Travel:Destroy()
	if self._destroyed then
		return
	end
	self:_restoreMovement()
	self._destroyed = true
	self._running = false
	self._thread = nil
	self._onStatus = nil
	self._logger = nil
	self._player = nil
	self._commF = nil
	self._dealersCache = nil
	self._dealersAt = nil
end

-- ---------------------------------------------------------------------------
-- Configuracion y consultas
-- ---------------------------------------------------------------------------

function Travel:SetSea(sea: any): number
	local value = tonumber(sea)
	if self._destroyed or not value or not ISLANDS[value] then
		return self._sea
	end
	value = math.floor(value)
	if value == self._sea then
		return self._sea
	end

	self._sea = value

	local root = self:_getRoot()
	local startPos = if root then root.Position else ISLANDS[value][1].pos
	self._destination = self:_nearestIslandId(startPos) or ISLANDS[value][1].id
	return self._sea
end

function Travel:GetSea(): number
	return self._sea
end

function Travel:GetIslands(): { any }
	return ISLANDS[self._sea]
end

function Travel:GetDestination(): string?
	return self._destination
end

function Travel:SetDestination(id: any): string?
	if self._destroyed or type(id) ~= "string" then
		return self._destination
	end
	if ISLAND_INDEX[self._sea][id] then
		self._destination = id
	end
	return self._destination
end

function Travel:CurrentIslandId(): string?
	local root = self:_getRoot()
	if not root then
		return nil
	end
	return self:_nearestIslandId(root.Position)
end

function Travel:Refresh()
	if self._destroyed then
		return
	end
	self:_detectSea()
end

function Travel:SetWalkSpeed(speed: any): number
	self._walkSpeed = clampSpeed(speed, self._walkSpeed, MAX_WALK_SPEED)
	return self._walkSpeed
end

function Travel:GetWalkSpeed(): number
	return self._walkSpeed
end

function Travel:SetBoatSpeed(speed: any): number
	self._boatSpeed = clampSpeed(speed, self._boatSpeed, MAX_BOAT_SPEED)
	return self._boatSpeed
end

function Travel:GetBoatSpeed(): number
	return self._boatSpeed
end

function Travel:IsRunning(): boolean
	return self._running and not self._destroyed
end

function Travel:GetStatus(): string
	return self._status
end

function Travel:SetStatusListener(listener: any)
	self._onStatus = if type(listener) == "function" then listener else nil
end

-- Texto corto con la ruta optima actual (para la UI).
function Travel:PlanPreview(): string
	if self._destroyed then
		return ""
	end
	local plan, err = self:_buildPlan()
	if not plan then
		return "Sin ruta: " .. tostring(err)
	end
	return plan.summary
end

function Travel:GetPlan(): (any, string?)
	return self:_buildPlan()
end

-- ---------------------------------------------------------------------------
-- Planificador
-- ---------------------------------------------------------------------------

local function stepLabel(step: any): string
	if step.usePortal then
		return "PORTAL"
	elseif step.method == "boat" then
		return if step.viaDealer then "BARCO (COMPRAR)" else "BARCO"
	end
	return "AIRE"
end

function Travel:_makePlan(steps: { any }, totalTime: number, routeOverride: string?, distanceOverride: number?): any
	local parts = {}
	local totalDistance = 0
	for _, step in ipairs(steps) do
		if step.type == "travel" then
			totalDistance += step.distance or 0
		end
		table.insert(parts, stepLabel(step))
	end

	local route = routeOverride or table.concat(parts, " + ")
	local distance = distanceOverride or totalDistance
	local dest = ISLAND_INDEX[self._sea][self._destination]
	local summary = string.format(
		"Ruta: %s | %.0f studs | ~%.1f s -> %s",
		route,
		distance,
		totalTime,
		if dest then dest.name else tostring(self._destination)
	)
	return {
		steps = steps,
		time = totalTime,
		route = route,
		distance = distance,
		summary = summary,
	}
end

-- Elige como viajar entre dos puntos:
--   barco propio -> barco
--   sin barco y destino mas lejos que el dealer mas cercano -> dealer + barco
--   en otro caso -> aire directo
function Travel:_travelOption(fromPos: Vector3, toPos: Vector3): any
	local distance = (toPos - fromPos).Magnitude

	if self:_findOwnBoat() then
		return {
			method = "boat",
			viaDealer = false,
			cost = BOARD_TIME + BOAT_EDGE_OVERHEAD + distance / self._boatSpeed,
			distance = distance,
		}
	end

	local dealer = self:_nearestDealer(fromPos)
	if dealer then
		local dealerDistance = (dealer.pos - fromPos).Magnitude
		if distance > dealerDistance then
			return {
				method = "boat",
				viaDealer = true,
				dealerPos = dealer.pos,
				cost = dealerDistance / self._walkSpeed + BUY_TIME + BOARD_TIME + distance / self._boatSpeed,
				distance = distance + dealerDistance,
			}
		end
	end

	return {
		method = "air",
		cost = distance / self._walkSpeed,
		distance = distance,
	}
end

function Travel:_buildPlan(): (any, string?)
	local islands = ISLANDS[self._sea]
	local index = ISLAND_INDEX[self._sea]
	if not islands or not index then
		return nil, "mar desconocido"
	end
	local dest = index[self._destination]
	if not dest then
		return nil, "sin destino"
	end

	local root = self:_getRoot()
	local startPos = if root then root.Position else islands[1].pos

	local function travelStep(fromPos: Vector3, toPos: Vector3, toIsland: string)
		local option = self:_travelOption(fromPos, toPos)
		return {
			type = "travel",
			method = option.method,
			viaDealer = option.viaDealer,
			toPos = toPos,
			toIsland = toIsland,
			distance = option.distance,
		}, option.cost
	end

	-- Opcion 1: viaje directo (barco o aire) al destino.
	local bestSteps = nil
	local bestCost = math.huge
	do
		local step, cost = travelStep(startPos, dest.pos, dest.id)
		bestSteps = { step }
		bestCost = cost
	end

	-- Opcion 2 (Mar 3): ruta con portales rapidos si es mas rapida.
	if self._sea == 3 and PORTAL_FALLBACK[dest.id] then
		local portalIslands = { castle = true, floating_turtle = true, hydra = true, tiki_outpost = true }
		local startId = self:_nearestIslandId(startPos)
		if startId and startId ~= dest.id and portalIslands[startId] then
			local portalStep = {
				type = "travel",
				method = "portal",
				usePortal = true,
				toPos = dest.pos,
				toIsland = dest.id,
				distance = (dest.pos - startPos).Magnitude,
			}
			local portalCost = portalStep.distance / self._walkSpeed + 4.0
			if portalCost < bestCost then
				bestSteps = { portalStep }
				bestCost = portalCost
			end
		end
	end

	if not bestSteps then
		return nil, "sin ruta disponible"
	end

	return self:_makePlan(bestSteps, bestCost), nil
end

-- ---------------------------------------------------------------------------
-- Ejecucion del viaje
-- ---------------------------------------------------------------------------

-- Bloquea el movimiento por completo mientras dura el viaje:
-- ancla el HumanoidRootPart (mata dashes, soru, saltos y habilidades que
-- muevan el cuerpo), desactiva controles, pone velocidad/salto en 0 y
-- activa noclip total (CanCollide = false en todo el personaje).
function Travel:_blockMovement()
	local humanoid = self:_getHumanoid()
	local root = self:_getRoot()
	if humanoid and not self._savedMove then
		self._savedMove = {
			walkSpeed = humanoid.WalkSpeed,
			jumpPower = humanoid.JumpPower,
			jumpHeight = humanoid.JumpHeight,
		}
	end
	if humanoid then
		pcall(function()
			humanoid.WalkSpeed = 0
			humanoid.JumpPower = 0
			humanoid.JumpHeight = 0
		end)
	end
	if root and not self._savedMove then
		self._savedMove = { walkSpeed = 16, jumpPower = 50, jumpHeight = 0, anchored = root.Anchored }
	elseif root and self._savedMove and self._savedMove.anchored == nil then
		self._savedMove.anchored = root.Anchored
	end
	if root then
		pcall(function()
			root.Anchored = true
		end)
	end

	-- Noclip total: guarda CanCollide de las partes del personaje.
	local character = self:_getCharacter()
	if character and not self._savedCollide then
		self._savedCollide = {}
		for _, part in ipairs(character:GetDescendants()) do
			if part:IsA("BasePart") then
				table.insert(self._savedCollide, { part = part, collide = part.CanCollide })
				pcall(function()
					part.CanCollide = false
				end)
			end
		end
	end

	-- Desactiva los controles del jugador (teclas de mover, salto, etc.).
	if not self._controls then
		self._controls = { module = nil }
		local player = self._player
		local scripts = player and player:FindFirstChild("PlayerScripts")
		local playerModule = scripts and scripts:FindFirstChild("PlayerModule")
		if playerModule and type(require) == "function" then
			local ok, module = pcall(require, playerModule)
			if ok and module and type(module.GetControls) == "function" then
				local okC, controls = pcall(function()
					return module:GetControls()
				end)
				if okC and controls then
					self._controls.module = controls
					pcall(function()
						controls:Disable()
					end)
				end
			end
		end
	end

	self._inBoat = false
	self._blockAt = 0
	if self._movement and type(self._movement.SetLocked) == "function" then
		pcall(function()
			self._movement:SetLocked(true)
		end)
	end
	self:_lockScripts()
	self:_watchTools()
	self:_applyBlock()
end

-- Contenedores donde viven los LocalScripts del juego (input, habilidades).
function Travel:_collectScriptRoots(): { any }
	local player = self._player
	local roots = {}
	if not player then
		return roots
	end
	local function add(container: any)
		if container then
			table.insert(roots, container)
		end
	end
	add(player:FindFirstChild("PlayerScripts"))
	add(player:FindFirstChild("PlayerGui"))
	add(player:FindFirstChild("Backpack"))
	add(player:FindFirstChildOfClass("Backpack"))
	local character = self:_getCharacter()
	if character then
		add(character)
		for _, child in ipairs(character:GetChildren()) do
			if child:IsA("Tool") then
				add(child)
			end
		end
	end
	return roots
end

-- Desactiva los LocalScripts del juego durante el viaje: sin input no hay
-- dashes, soru, teletransportes ni habilidades por teclas.
function Travel:_lockScripts()
	if not self._disabledScripts then
		self._disabledScripts = {}
	end
	for _, root in ipairs(self:_collectScriptRoots()) do
		local ok, list = pcall(function()
			return root:GetDescendants()
		end)
		if ok and type(list) == "table" then
			for _, item in ipairs(list) do
				if item:IsA("LocalScript") and self._disabledScripts[item] == nil then
					self._disabledScripts[item] = item.Disabled
					pcall(function()
						item.Disabled = true
					end)
				end
			end
		end
	end
end

function Travel:_unlockScripts()
	local saved = self._disabledScripts
	self._disabledScripts = nil
	if not saved then
		return
	end
	for script, wasDisabled in pairs(saved) do
		if script and script.Parent then
			pcall(function()
				script.Disabled = wasDisabled == true
			end)
		end
	end
end

-- Si el jugador equipa una herramienta durante el viaje, la desequipa.
function Travel:_watchTools()
	if self._toolConnection then
		return
	end
	local character = self:_getCharacter()
	local humanoid = self:_getHumanoid()
	if not character or not humanoid then
		return
	end
	self._toolConnection = character.ChildAdded:Connect(function(child)
		if not self._running or self._destroyed then
			return
		end
		if child:IsA("Tool") then
			task.defer(function()
				if self._running and not self._destroyed then
					pcall(function()
						humanoid:UnequipTools()
					end)
				end
			end)
		end
	end)
end

-- Refuerza el bloqueo durante el viaje (se llama en cada bucle de vuelo).
function Travel:_applyBlock()
	if self._destroyed or not self._running then
		return
	end
	local character = self:_getCharacter()
	local humanoid = self:_getHumanoid()
	local root = self:_getRoot()
	if humanoid then
		pcall(function()
			humanoid.WalkSpeed = 0
			humanoid.JumpPower = 0
			humanoid.JumpHeight = 0
			humanoid.Jump = false
		end)
		if character and character:FindFirstChildOfClass("Tool") then
			pcall(function()
				humanoid:UnequipTools()
			end)
		end
	end
	if root and not self._inBoat then
		pcall(function()
			root.Anchored = true
		end)
	end
	local now = os.clock()
	if now - (self._blockAt or 0) >= 0.3 then
		self._blockAt = now
		self:_lockScripts()
		self:_watchTools()
	end
end

function Travel:_restoreMovement()
	self:_unlockScripts()
	if self._toolConnection then
		pcall(function()
			self._toolConnection:Disconnect()
		end)
		self._toolConnection = nil
	end
	self._inBoat = false
	local saved = self._savedMove
	self._savedMove = nil
	local humanoid = self:_getHumanoid()
	local root = self:_getRoot()
	if humanoid and saved then
		pcall(function()
			humanoid.WalkSpeed = saved.walkSpeed
			humanoid.JumpPower = saved.jumpPower
			humanoid.JumpHeight = saved.jumpHeight
		end)
	end
	if root and saved then
		pcall(function()
			root.Anchored = saved.anchored == true
		end)
	end

	local collides = self._savedCollide
	self._savedCollide = nil
	if collides then
		for _, entry in ipairs(collides) do
			if entry.part and entry.part.Parent then
				pcall(function()
					entry.part.CanCollide = entry.collide
				end)
			end
		end
	end

	local controls = self._controls
	self._controls = nil
	if controls and controls.module then
		pcall(function()
			controls.module:Enable()
		end)
	end

	if self._movement and type(self._movement.SetLocked) == "function" then
		pcall(function()
			self._movement:SetLocked(false)
		end)
	end
end

-- Espera a que el personaje sea teletransportado (salto grande de posicion).
function Travel:_waitTeleport(origin: Vector3, timeout: number): (boolean, Vector3?)
	local deadline = os.clock() + (timeout or PORTAL_WAIT)
	while self._running and not self._destroyed and os.clock() < deadline do
		local root = self:_getRoot()
		if not root then
			return false, nil
		end
		self:_applyBlock()
		local pos = root.Position
		if (pos - origin).Magnitude > 500 then
			self:_log("teletransporte detectado")
			return true, pos
		end
		RunService.Heartbeat:Wait()
	end
	return false, nil
end

-- Busca las partes de portal cerca de una isla del Mar 3.
function Travel:_portalParts(islandId: string): { any }
	local now = os.clock()
	if not self._portalsCache or not self._portalsAt or (now - self._portalsAt) > 3 then
		self._portalsCache = {}
		self._portalsAt = now
		local ok, list = pcall(function()
			return workspace:GetDescendants()
		end)
		if ok and type(list) == "table" then
			for _, item in ipairs(list) do
				if item:IsA("BasePart") then
					local name = string.lower(tostring(item.Name or ""))
					if string.find(name, "portal", 1, true) then
						table.insert(self._portalsCache, item)
					end
				end
			end
		end
	end

	local island = ISLAND_INDEX[3] and ISLAND_INDEX[3][islandId]
	local found = {}
	if island then
		for _, part in ipairs(self._portalsCache) do
			if part.Parent and (part.Position - island.pos).Magnitude <= 1500 then
				local lower = string.lower(part.Name)
				local match = false
				for _, word in ipairs(PORTAL_KEYWORDS[islandId] or {}) do
					if string.find(lower, word, 1, true) then
						match = true
						break
					end
				end
				table.insert(found, { part = part, match = match })
			end
		end
	end
	if #found == 0 then
		local fallback = PORTAL_FALLBACK[islandId]
		if fallback then
			return { { pos = fallback, part = nil, match = true } }
		end
	end
	return found
end

-- Elige un portal de una isla para ir a `toIsland`.
function Travel:_pickPortal(islandId: string, toIsland: string): any
	local parts = self:_portalParts(islandId)
	if #parts == 0 then
		return nil
	end
	local words = PORTAL_KEYWORDS[toIsland] or {}
	for _, entry in ipairs(parts) do
		if entry.part then
			local lower = string.lower(entry.part.Name)
			for _, word in ipairs(words) do
				if string.find(lower, word, 1, true) then
					return entry
				end
			end
		end
	end
	for _, entry in ipairs(parts) do
		if entry.match then
			return entry
		end
	end
	return parts[1]
end

-- Se mete en un portal (posicion) y espera el teletransporte.
function Travel:_enterPortal(entryPos: Vector3): (boolean, Vector3?)
	if not self:_flyAir(entryPos, PORTAL_ENTRY) then
		return false, nil
	end
	-- Empuja al personaje dentro de la columna durante la espera.
	local root = self:_getRoot()
	if root then
		pcall(function()
			root.CFrame = CFrame.new(entryPos.X, entryPos.Y + 1, entryPos.Z)
		end)
	end
	return self:_waitTeleport(entryPos, PORTAL_WAIT)
end

-- Ruta por portales del Mar 3: isla actual -> portal -> Castillo -> portal ->
-- isla destino. Devuelve true si llego volando al destino.
function Travel:_travelByPortal(step: any): boolean
	local dest = ISLAND_INDEX[self._sea] and ISLAND_INDEX[self._sea][self._destination]
	if not dest then
		return false
	end
	local startId = self:_nearestIslandId(self:_currentPos())
	local portalIslands = { castle = true, floating_turtle = true, hydra = true, tiki_outpost = true }
	if not startId or not portalIslands[startId] or not portalIslands[dest.id] then
		return false
	end

	-- 1) Portal de la isla actual para salir de aqui.
	if startId ~= dest.id then
		local exitEntry = self:_pickPortal(startId, dest.id)
		if not exitEntry then
			return false
		end
		self:_setStatus("Usando portal de " .. startId .. "...")
		local ok, newPos = self:_enterPortal(exitEntry.pos)
		if not ok then
			return false
		end
		if newPos and (newPos - dest.pos).Magnitude <= 2500 then
			return self:_flyAir(dest.pos, STOP_DISTANCE)
		end

		-- 2) Estamos en el Castillo (o en otra isla con portal): buscar el
		-- portal que lleva al destino.
		local middleId = self:_nearestIslandId(self:_currentPos())
		if middleId == dest.id then
			return self:_flyAir(dest.pos, STOP_DISTANCE)
		end
		local middleEntry = self:_pickPortal(middleId or "castle", dest.id)
		if middleEntry then
			self:_setStatus("Portal hacia " .. dest.name .. "...")
			local ok2, newPos2 = self:_enterPortal(middleEntry.pos)
			if ok2 and newPos2 and (newPos2 - dest.pos).Magnitude <= 2500 then
				return self:_flyAir(dest.pos, STOP_DISTANCE)
			end
		end
	end

	return false
end

function Travel:_currentPos(): Vector3
	local root = self:_getRoot()
	if root then
		return root.Position
	end
	return ISLANDS[self._sea][1].pos
end

function Travel:_run()
	local plan, err = self:_buildPlan()
	if not plan then
		self._running = false
		self._thread = nil
		self:_log("sin ruta: " .. tostring(err))
		self:_setStatus("Sin ruta: " .. tostring(err))
		return
	end

	local dest = ISLAND_INDEX[self._sea][self._destination]
	self:_log("plan: " .. plan.summary)
	self:_setStatus(plan.summary)
	self:_blockMovement()

	local ok = true
	for _, step in ipairs(plan.steps) do
		if not self._running or self._destroyed then
			ok = false
			break
		end

		if step.type == "travel" then
			if not self:_doTravel(step) then
				ok = false
				break
			end
		end
	end

	-- Si un paso fallo, respaldo: viaje directo (aire/barco) al destino.
	if not ok and self._running and not self._destroyed and dest then
		self:_log("respaldo: viaje directo a " .. dest.name)
		self:_setStatus("Respaldo: viaje directo a " .. dest.name)
		local option = self:_travelOption(self:_currentPos(), dest.pos)
		ok = self:_doTravel({
			type = "travel",
			method = option.method,
			viaDealer = option.viaDealer,
			toPos = dest.pos,
			toIsland = dest.id,
			distance = option.distance,
		})
	end

	self:_restoreMovement()

	if self._destroyed then
		return
	end
	self._running = false
	self._thread = nil

	if ok and dest then
		self:_log("llegaste a " .. dest.name)
		self:_setStatus("Llegaste a " .. dest.name)
	elseif ok then
		self:_setStatus("Viaje terminado")
	else
		self:_setStatus("Viaje detenido")
	end
end

-- Ejecuta un viaje a `step.toPos`: barco propio, comprar barco o aire directo.
function Travel:_doTravel(step: any): boolean
	if step.usePortal then
		self:_setStatus("Viajando por portal...")
		if self:_travelByPortal(step) then
			return true
		end
		self:_log("el portal no funciono: sigo por aire")
		self:_setStatus("Portal fallo: viajando directo...")
		return self:_flyAir(step.toPos, STOP_DISTANCE)
	end

	local boat = self:_findOwnBoat()
	if boat then
		self:_setStatus("Viajando en barco...")
		return self:_flyBoat(boat, step.toPos, STOP_DISTANCE)
	end

	if step.method == "boat" then
		local dealer = self:_nearestDealer(self:_currentPos())
		if dealer then
			self:_log("sin barco: voy al Boat Dealer")
			self:_setStatus("Yendo al Boat Dealer...")
			if not self:_flyAir(dealer.pos, DEALER_STOP_DISTANCE) then
				return false
			end
			self:_setStatus("Comprando barco...")
			boat = self:_buyBoat()
			if not boat then
				self:_log("no se pudo comprar barco: viajo por el aire")
				self:_setStatus("Sin barco: viajando por el aire...")
				return self:_flyAir(step.toPos, STOP_DISTANCE)
			end
			self:_setStatus("Viajando en barco...")
			return self:_flyBoat(boat, step.toPos, STOP_DISTANCE)
		end
	end

	self:_setStatus("Viajando por el aire...")
	return self:_flyAir(step.toPos, STOP_DISTANCE)
end

-- Vuela recto al personaje hasta `toPos` (linea recta, sin tocar el agua).
function Travel:_flyAir(toPos: Vector3, stopDistance: number): boolean
	stopDistance = stopDistance or STOP_DISTANCE
	local humanoid = self:_getHumanoid()
	if humanoid and humanoid.Sit then
		pcall(function()
			humanoid.Sit = false
		end)
		task.wait(0.05)
	end

	local root = self:_getRoot()
	if not root then
		return false
	end

	local target = Vector3.new(toPos.X, toPos.Y + 3, toPos.Z)
	local last = os.clock()
	local lastPos = root.Position

	while self._running and not self._destroyed do
		self:_applyBlock()
		root = self:_getRoot()
		if not root then
			return false
		end
		local currentHumanoid = self:_getHumanoid()
		if currentHumanoid and currentHumanoid.Health <= 0 then
			return false
		end
		if not root.Anchored then
			pcall(function()
				root.Anchored = true
			end)
		end

		local position = root.Position
		-- Teletransporte (portal, habilidad, servidor): seguimos desde el
		-- nuevo punto sin cortar la ruta.
		if (position - lastPos).Magnitude > 300 then
			self:_log("teletransporte detectado: sigo la ruta")
		end
		lastPos = position
		local delta = target - position
		local distance = delta.Magnitude
		if distance <= stopDistance then
			return true
		end

		local now = os.clock()
		local dt = math.clamp(now - last, 0.001, 0.1)
		last = now

		local stepLength = math.min(self._walkSpeed * dt, distance)
		local newPos = position + delta.Unit * stepLength
		local flat = Vector3.new(delta.X, 0, delta.Z)
		if flat.Magnitude > 0.05 then
			root.CFrame = CFrame.lookAt(newPos, newPos + flat.Unit)
		else
			root.CFrame = CFrame.new(newPos)
		end
		RunService.Heartbeat:Wait()
	end
	return false
end

-- Vuela con tu barco por encima del mar hasta `toPos`.
function Travel:_flyBoat(boat: any, toPos: Vector3, stopDistance: number): boolean
	stopDistance = stopDistance or STOP_DISTANCE
	self._inBoat = true
	-- Desanclar antes de subir: sentarse con el root anclado falla.
	local rootRef = self:_getRoot()
	if rootRef then
		pcall(function()
			rootRef.Anchored = false
		end)
	end
	if not self:_boardBoat(boat) then
		self._inBoat = false
		self:_log("no se pudo subir al barco")
		return false
	end
	local humanoidRef = self:_getHumanoid()
	if humanoidRef then
		pcall(function()
			humanoidRef.Sit = true
		end)
	end

	local seat = self:_boatSeat(boat)
	local basePart = boat.PrimaryPart or seat
	if not basePart then
		return false
	end

	local function getPos(): Vector3?
		local p = boat.PrimaryPart or basePart
		if not p or not p.Parent or boat.Parent == nil then
			return nil
		end
		return p.Position
	end
	-- Mueve el barco entero igual que otros scripts: CFrame directo en el
	-- PrimaryPart y el resto de partes se desplazan lo mismo.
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

	if not getPos() then
		return false
	end

	local target = Vector3.new(toPos.X, toPos.Y + 6, toPos.Z)
	local last = os.clock()
	local arrived = false

	while self._running and not self._destroyed do
		self:_applyBlock()
		local position = getPos()
		if not position then
			break
		end
		local delta = target - position
		local distance = delta.Magnitude
		if distance <= stopDistance then
			arrived = true
			break
		end

		local now = os.clock()
		local dt = math.clamp(now - last, 0.001, 0.1)
		last = now

		local stepLength = math.min(self._boatSpeed * dt, distance)
		local newPos = position + delta.Unit * stepLength
		local flat = Vector3.new(delta.X, 0, delta.Z)
		if flat.Magnitude > 0.05 then
			moveBoat(CFrame.lookAt(newPos, newPos + flat.Unit))
		else
			moveBoat(CFrame.new(newPos))
		end
		-- Mantiene al personaje pegado al asiento y sentado; si se levanta,
		-- lo vuelve a sentar.
		local root = self:_getRoot()
		local currentSeat = self:_boatSeat(boat)
		if root and currentSeat then
			local humanoid = self:_getHumanoid()
			if humanoid and not humanoid.Sit then
				pcall(function()
					currentSeat:Sit(humanoid)
					humanoid.Sit = true
				end)
			end
			pcall(function()
				root.CFrame = currentSeat.CFrame * CFrame.new(0, 3, 0)
			end)
		end
		RunService.Heartbeat:Wait()
	end

	self._inBoat = false
	if arrived and self._running and not self._destroyed then
		-- Se baja del barco y deja al personaje en la isla.
		local root = self:_getRoot()
		if root then
			pcall(function()
				root.Anchored = false
			end)
		end
		local humanoid = self:_getHumanoid()
		if humanoid then
			pcall(function()
				humanoid.Sit = false
			end)
			task.wait(0.1)
		end
		if root then
			pcall(function()
				root.CFrame = CFrame.new(toPos.X, toPos.Y + 6, toPos.Z)
			end)
		end
	end
	return arrived
end

-- ---------------------------------------------------------------------------
-- Barco y remotos
-- ---------------------------------------------------------------------------

function Travel:_getCommF(): any
	if self._commF and self._commF.Parent then
		return self._commF
	end
	self._commF = nil
	local remotes = ReplicatedStorage:FindFirstChild("Remotes")
	local commF = remotes and remotes:FindFirstChild("CommF_")
	if commF then
		self._commF = commF
	end
	return self._commF
end

function Travel:_boatSeat(boat: any): any
	if not boat then
		return nil
	end
	local seat = boat:FindFirstChild("VehicleSeat", true)
		or boat:FindFirstChild("Seat", true)
		or boat:FindFirstChildWhichIsA("VehicleSeat", true)
		or boat:FindFirstChildWhichIsA("Seat", true)
	if seat and seat:IsA("BasePart") then
		return seat
	end
	return nil
end

function Travel:_isBoatOwnedByPlayer(boat: any): boolean
	local player = self._player
	if not player then
		return false
	end
	local owner = boat:FindFirstChild("Owner")
	if owner and owner.Value ~= nil then
		if owner.Value == player then
			return true
		end
		local okName, valueName = pcall(function()
			return owner.Value.Name
		end)
		if okName and valueName == player.Name then
			return true
		end
		if tostring(owner.Value) == tostring(player.Name) then
			return true
		end
	end
	for _, attrName in ipairs({ "Owner", "OwnerName", "OwnerUserId", "UserId" }) do
		local okAttr, value = pcall(function()
			return boat:GetAttribute(attrName)
		end)
		if okAttr and value ~= nil then
			if value == player or value == player.Name or value == player.UserId then
				return true
			end
			if tostring(value) == tostring(player.Name) or tostring(value) == tostring(player.UserId) then
				return true
			end
		end
	end
	return false
end

-- Tu barco mas cercano que este a mano para subirte.
function Travel:_findOwnBoat(): any
	local boats = workspace:FindFirstChild("Boats")
	local root = self:_getRoot()
	if not boats or not root then
		return nil
	end
	local best = nil
	local bestDistance = math.huge
	for _, boat in ipairs(boats:GetChildren()) do
		local seat = self:_boatSeat(boat)
		if seat and self:_isBoatOwnedByPlayer(boat) then
			local health = boat:FindFirstChild("Humanoid")
			local alive = true
			if health and health:IsA("ValueBase") and tonumber(health.Value) and tonumber(health.Value) <= 0 then
				alive = false
			end
			if alive then
				local distance = (seat.Position - root.Position).Magnitude
				if distance < bestDistance then
					best = boat
					bestDistance = distance
				end
			end
		end
	end
	if best and bestDistance <= BOAT_GRAB_DISTANCE then
		return best
	end
	return nil
end

function Travel:_getDealers(): { any }
	local now = os.clock()
	if self._dealersCache and self._dealersAt and (now - self._dealersAt) < 1 then
		return self._dealersCache
	end
	local list = {}
	for _, folderName in ipairs({ "NPCs", "Enemies" }) do
		local folder = workspace:FindFirstChild(folderName)
		if folder then
			local ok, children = pcall(function()
				return folder:GetChildren()
			end)
			if ok and type(children) == "table" then
				for _, npc in ipairs(children) do
					local name = string.lower(tostring(npc.Name or ""))
					if string.find(name, "boat", 1, true) and (string.find(name, "dealer", 1, true) or string.find(name, "seller", 1, true)) then
						local part = nil
						if npc:IsA("BasePart") then
							part = npc
						elseif npc:IsA("Model") then
							part = npc.PrimaryPart or npc:FindFirstChild("HumanoidRootPart") or npc:FindFirstChildWhichIsA("BasePart", true)
						end
						if part then
							table.insert(list, { name = npc.Name, pos = part.Position, part = part })
						end
					end
				end
			end
		end
	end
	self._dealersCache = list
	self._dealersAt = now
	return list
end

function Travel:_nearestDealer(fromPos: Vector3): any
	local best = nil
	local bestDistance = math.huge
	for _, dealer in ipairs(self:_getDealers()) do
		local distance = (dealer.pos - fromPos).Magnitude
		if distance < bestDistance then
			best = dealer
			bestDistance = distance
		end
	end
	return best
end

function Travel:_buyBoat(): any
	local commF = self:_getCommF()
	if not commF then
		self:_log("no se encontro CommF_")
		return nil
	end
	-- Night Hub compra "Brigade" ($600): primero se prueba ese nombre.
	for _, boatName in ipairs(BOAT_NAMES) do
		if not self._running or self._destroyed then
			return nil
		end
		pcall(function()
			commF:InvokeServer("BuyBoat", boatName)
		end)
		local deadline = os.clock() + 2.0
		while self._running and not self._destroyed and os.clock() < deadline do
			task.wait(0.1)
			local boat = self:_findOwnBoat()
			if boat then
				self:_log("barco comprado: " .. boatName)
				return boat
			end
		end
	end
	self:_log("no se pudo comprar ningun barco")
	return nil
end

function Travel:_boardBoat(boat: any): boolean
	local seat = self:_boatSeat(boat)
	local humanoid = self:_getHumanoid()
	local root = self:_getRoot()
	if not seat or not humanoid or not root then
		return false
	end
	if humanoid.SeatPart == seat or humanoid.Sit then
		return true
	end

	-- Para sentarse hace falta no estar anclado. Se deja sin anclar durante
	-- el viaje en barco (el asiento lo mantiene quieto).
	pcall(function()
		root.Anchored = false
	end)
	pcall(function()
		humanoid.Jump = false
		humanoid.Sit = false
	end)
	task.wait(0.1)

	local deadline = os.clock() + 3.0
	local seated = false
	while self._running and not self._destroyed and os.clock() < deadline do
		self:_applyBlock()
		pcall(function()
			root.CFrame = seat.CFrame * CFrame.new(0, 3, 0)
		end)
		pcall(function()
			seat:Sit(humanoid)
		end)
		pcall(function()
			humanoid.Sit = true
		end)
		task.wait(0.1)
		if humanoid.SeatPart == seat or humanoid.Sit then
			seated = true
			break
		end
	end
	return seated
end

-- ---------------------------------------------------------------------------
-- Personaje e islas
-- ---------------------------------------------------------------------------

function Travel:_getCharacter(): Model?
	local player = self._player
	if not player then
		return nil
	end
	return player.Character
end

function Travel:_getRoot(): BasePart?
	local character = self:_getCharacter()
	if not character then
		return nil
	end
	return character:FindFirstChild("HumanoidRootPart") or character.PrimaryPart
end

function Travel:_getHumanoid(): Humanoid?
	local character = self:_getCharacter()
	if not character then
		return nil
	end
	return character:FindFirstChildOfClass("Humanoid")
end

function Travel:_nearestIslandId(position: Vector3): string?
	local bestId = nil
	local bestDistance = math.huge
	for _, island in ipairs(ISLANDS[self._sea] or {}) do
		local distance = (island.pos - position).Magnitude
		if distance < bestDistance then
			bestDistance = distance
			bestId = island.id
		end
	end
	return bestId
end

-- Mar por posicion: si el personaje esta sobre una isla clara de un mar.
function Travel:_guessSeaByPosition(): number?
	local root = self:_getRoot()
	if not root then
		return nil
	end
	local position = root.Position
	local bestSea: number? = nil
	local bestDist = math.huge
	local secondDist = math.huge
	for sea, list in pairs(ISLANDS) do
		local seaDist = math.huge
		for _, island in ipairs(list) do
			local distance = (island.pos - position).Magnitude
			if distance < seaDist then
				seaDist = distance
			end
		end
		if seaDist < bestDist then
			secondDist = bestDist
			bestDist = seaDist
			bestSea = sea
		elseif seaDist < secondDist then
			secondDist = seaDist
		end
	end
	if bestSea and bestDist <= 1200 and (secondDist - bestDist) >= 600 then
		return bestSea
	end
	return nil
end

-- Mar actual: primero PlaceId (incluye los IDs nuevos); si no aparece,
-- se adivina por la isla donde esta el personaje.
function Travel:_detectSea(force: boolean?)
	local sea = SEA_PLACE_IDS[game.PlaceId]
	if not sea then
		sea = self:_guessSeaByPosition() or self._sea or 1
	end
	if sea == self._sea then
		return
	end

	self._sea = sea
	local index = ISLAND_INDEX[sea]
	if not (self._destination and index[self._destination]) then
		local root = self:_getRoot()
		local startPos = if root then root.Position else ISLANDS[sea][1].pos
		self._destination = self:_nearestIslandId(startPos) or ISLANDS[sea][1].id
	end
end

function Travel:_log(message: string)
	if self._logger and type(self._logger.Note) == "function" then
		pcall(function()
			self._logger:Note("[travel] " .. message)
		end)
	end
	print("[Redzure/travel] " .. message)
end

function Travel:_setStatus(text: string)
	self._status = text
	local listener = self._onStatus
	if type(listener) == "function" then
		pcall(listener, text)
	end
end

return Travel
