--[[
	Redzure — modules/travel.luau

	Viaje entre islas de Blox Fruits. El script detecta solo el mar actual y si
	Rip Indra / Tyrant estan desbloqueados (portales del Castle on the Sea). El
	jugador solo elige la isla destino.

	Reglas de viaje:
		- Nunca se viaja a nivel del agua (el agua mata). Siempre se va por el
		  aire, por encima del mar.
		- Si tienes un barco cerca: lo usas y vuelas con el (velocidad max 450).
		- Si no tienes barco:
			- Si el destino esta mas lejos que el Boat Dealer mas cercano: vas
			  volando al dealer, compras un barco y vuelas con el al destino.
			- Si no, vas volando directo al destino (velocidad max 350).
		- Mientras dura el viaje se bloquea el movimiento del personaje
		  (WalkSpeed / salto en 0) para que el jugador no interfiera.
		- Portales (solo Third Sea): Castle <-> Floating Turtle y Castle <->
		  Hydra necesitan Rip Indra; Castle <-> Tiki Outpost necesita Tyrant.

	Ciclo de vida (AGENTS.md):
		Init(deps)      deps.player y deps.logger son opcionales.
		Toggle(state)   Empieza o detiene el viaje (nil = invertir).
		Destroy()       Detiene el viaje, restaura el movimiento y libera todo.

	Metodos publicos:
		SetSea(n) / GetSea()             Mar actual (1..3).
		SetDestination(id) / GetDestination()
		GetIslands()                     Lista de islas del mar actual { id, name, pos }.
		GetRipIndra() / GetTyrant() / GetPortalSummary()
		CurrentIslandId()                Isla mas cercana al personaje.
		Refresh()                        Vuelve a detectar mar y portales.
		SetWalkSpeed(n) / SetBoatSpeed(n)    Velocidad: a pie 100..350, barco 100..450.
		PlanPreview()                    Texto con la ruta optima (para la UI).
		SetStatusListener(fn)            fn(texto) cuando cambia el estado.
		IsRunning() / GetStatus()
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local MIN_SPEED = 100
local MAX_WALK_SPEED = 350
local MAX_BOAT_SPEED = 450
local DEFAULT_WALK_SPEED = 300
local DEFAULT_BOAT_SPEED = 450

local STOP_DISTANCE = 10
local PORTAL_STOP_DISTANCE = 3
local DEALER_STOP_DISTANCE = 10
local BOAT_GRAB_DISTANCE = 600
local FLY_CLEARANCE = 200
local CRUISE_MIN_Y = 180

-- Tiempos estimados (segundos) que usa el planificador.
local PORTAL_TIME = 2.0
local BUY_TIME = 2.0
local BOARD_TIME = 1.2
local BOAT_EDGE_OVERHEAD = 0.6

local TELEPORT_TIMEOUT = 3.0
local TELEPORT_MIN_DISTANCE = 150

-- Nombres posibles del remoto BuyBoat (se prueban en orden hasta que aparezca
-- un barco tuyo en workspace.Boats).
local BOAT_NAMES = { "Dinghy", "PirateSloop", "Sloop", "PirateBasic", "Brigade", "PirateBrigade", "Guardian" }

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

-- Portales del Third Sea: origen (posA / posB) y requisito para usarlos.
local PORTALS = {
	[3] = {
		{
			a = "castle",
			b = "floating_turtle",
			posA = Vector3.new(-5092, 315, -3130),
			posB = Vector3.new(-12471, 374, -7551),
			requires = "ripIndra",
		},
		{
			a = "castle",
			b = "hydra",
			posA = Vector3.new(-5092, 315, -3130),
			posB = Vector3.new(5756, 610, -282),
			requires = "ripIndra",
		},
		{
			a = "castle",
			b = "tiki_outpost",
			posA = Vector3.new(-5092, 315, -3130),
			posB = Vector3.new(-16200, 9, 420),
			requires = "tyrant",
		},
	},
}

local ISLAND_INDEX = {}
for sea, list in pairs(ISLANDS) do
	ISLAND_INDEX[sea] = {}
	for _, island in ipairs(list) do
		ISLAND_INDEX[sea][island.id] = island
	end
end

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
-- Deteccion automatica (portales)
-- ---------------------------------------------------------------------------

local function boolFromValue(value: any): boolean?
	if type(value) == "boolean" then
		return value
	end
	if type(value) == "number" then
		return value ~= 0
	end
	if type(value) == "string" then
		local lower = string.lower(value)
		if lower == "true" or lower == "1" or lower == "yes" or lower == "unlocked" or lower == "open" then
			return true
		end
		if lower == "false" or lower == "0" or lower == "no" or lower == "locked" or lower == "closed" then
			return false
		end
	end
	return nil
end

-- true = desbloqueado, false = bloqueado, nil = sin pista.
local function stateHint(name: any, value: any): boolean?
	local key = string.lower(tostring(name or ""))
	local bool = boolFromValue(value)
	if bool == nil then
		return nil
	end
	if string.find(key, "unlock", 1, true) or string.find(key, "enabl", 1, true) or string.find(key, "active", 1, true) or string.find(key, "open", 1, true) then
		return bool
	end
	if string.find(key, "lock", 1, true) or string.find(key, "disabl", 1, true) or string.find(key, "closed", 1, true) or string.find(key, "block", 1, true) then
		return not bool
	end
	return nil
end

local function readUnlockHint(object: any): boolean?
	if not object then
		return nil
	end
	local okAttrs, attrs = pcall(function()
		return object:GetAttributes()
	end)
	if okAttrs and type(attrs) == "table" then
		for name, value in pairs(attrs) do
			local hint = stateHint(name, value)
			if hint ~= nil then
				return hint
			end
		end
	end
	local okChildren, children = pcall(function()
		return object:GetChildren()
	end)
	if okChildren and type(children) == "table" then
		for _, child in ipairs(children) do
			if child:IsA("ValueBase") then
				local hint = stateHint(child.Name, child.Value)
				if hint ~= nil then
					return hint
				end
			end
		end
	end
	return nil
end

local function flagName(name: any): string?
	local key = string.lower(tostring(name or ""))
	if string.find(key, "tyrant", 1, true) then
		return "tyrant"
	end
	if string.find(key, "ripindra", 1, true) or string.find(key, "rip_indra", 1, true) then
		return "ripIndra"
	end
	return nil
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

	self._commF = nil
	self._dealersCache = nil
	self._dealersAt = nil

	self._sea = SEA_PLACE_IDS[game.PlaceId] or 1
	self._destination = nil
	self._ripIndra = false
	self._tyrant = false
	self._ripDetected = nil
	self._tyrantDetected = nil
	self._portalObjects = {}
	self._portalLastScan = nil
	self._walkSpeed = DEFAULT_WALK_SPEED
	self._boatSpeed = DEFAULT_BOAT_SPEED

	local root = self:_getRoot()
	local startPos = if root then root.Position else ISLANDS[self._sea][1].pos
	self._destination = self:_nearestIslandId(startPos) or ISLANDS[self._sea][1].id

	self:_detectSea(true)
	self:_detectPortals()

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
	self:_detectPortals()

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

function Travel:GetRipIndra(): boolean
	return self._ripIndra ~= false
end

function Travel:SetRipIndra(value: any): boolean
	self._ripIndra = value == true
	self._ripDetected = value == true
	return self._ripIndra
end

function Travel:GetTyrant(): boolean
	return self._tyrant ~= false
end

function Travel:SetTyrant(value: any): boolean
	self._tyrant = value == true
	self._tyrantDetected = value == true
	return self._tyrant
end

function Travel:GetPortalSummary(): string
	local function mark(value: boolean?): string
		if value == nil then
			return "?"
		end
		return if value then "SI" else "NO"
	end
	return "R. INDRA: " .. mark(self._ripDetected) .. " | TYRANT: " .. mark(self._tyrantDetected)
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
	self:_detectPortals()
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
	if step.type == "portal" then
		return "PORTAL"
	end
	if step.method == "boat" then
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
	local startId = self:_nearestIslandId(startPos) or islands[1].id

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

	-- Opcion 2: portal desbloqueado (solo Third Sea).
	for _, portal in ipairs(PORTALS[self._sea] or {}) do
		local unlocked = if portal.requires == "ripIndra" then self:GetRipIndra()
			elseif portal.requires == "tyrant" then self:GetTyrant()
			else true
		if unlocked then
			local routes = {
				{ origin = portal.posA, originIsland = portal.a, farIsland = portal.b },
				{ origin = portal.posB, originIsland = portal.b, farIsland = portal.a },
			}
			for _, route in ipairs(routes) do
				local steps = {}
				local cost = 0
				local alreadyThere = startId == route.originIsland and (startPos - route.origin).Magnitude <= 200
				if not alreadyThere then
					local step, stepCost = travelStep(startPos, route.origin, route.originIsland)
					table.insert(steps, step)
					cost += stepCost
				end
				table.insert(steps, { type = "portal", originPos = route.origin, toIsland = route.farIsland })
				cost += PORTAL_TIME
				if route.farIsland ~= dest.id then
					local farPos = (index[route.farIsland] and index[route.farIsland].pos) or startPos
					local step, stepCost = travelStep(farPos, dest.pos, dest.id)
					table.insert(steps, step)
					cost += stepCost
				end
				if cost < bestCost then
					bestCost = cost
					bestSteps = steps
				end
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

-- Bloquea el movimiento del personaje mientras dura el viaje.
function Travel:_blockMovement()
	local humanoid = self:_getHumanoid()
	if not humanoid then
		return
	end
	if not self._savedMove then
		self._savedMove = {
			walkSpeed = humanoid.WalkSpeed,
			jumpPower = humanoid.JumpPower,
			jumpHeight = humanoid.JumpHeight,
		}
	end
	pcall(function()
		humanoid.WalkSpeed = 0
		humanoid.JumpPower = 0
		humanoid.JumpHeight = 0
	end)
end

function Travel:_restoreMovement()
	local saved = self._savedMove
	self._savedMove = nil
	if not saved then
		return
	end
	local humanoid = self:_getHumanoid()
	if not humanoid then
		return
	end
	pcall(function()
		humanoid.WalkSpeed = saved.walkSpeed
		humanoid.JumpPower = saved.jumpPower
		humanoid.JumpHeight = saved.jumpHeight
	end)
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

		if step.type == "portal" then
			self:_log("usando portal hacia " .. tostring(step.toIsland))
			if not self:_doPortal(step) then
				self:_log("el portal no se activo")
				ok = false
				break
			end
		elseif step.type == "travel" then
			if not self:_doTravel(step) then
				ok = false
				break
			end
		end
	end

	-- Si un portal fallo, respaldo: viaje directo (aire/barco) al destino.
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

-- Vuela al personaje por encima del mar hasta `toPos` (sin tocar el agua).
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

	local cruiseY = math.max(root.Position.Y, toPos.Y, CRUISE_MIN_Y) + FLY_CLEARANCE
	local waypoint = Vector3.new(toPos.X, cruiseY, toPos.Z)
	local landing = Vector3.new(toPos.X, toPos.Y + 3, toPos.Z)
	local descending = false
	local last = os.clock()

	while self._running and not self._destroyed do
		root = self:_getRoot()
		if not root then
			return false
		end
		local currentHumanoid = self:_getHumanoid()
		if currentHumanoid and currentHumanoid.Health <= 0 then
			return false
		end

		local position = root.Position
		if not descending and (waypoint - position).Magnitude <= 4 then
			descending = true
		end
		local target = if descending then landing else waypoint
		local delta = target - position
		local distance = delta.Magnitude
		if descending and distance <= stopDistance then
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
	if not self:_boardBoat(boat) then
		self:_log("no se pudo subir al barco")
		return false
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
	local function moveBoat(cframe: CFrame)
		if type(boat.PivotTo) == "function" then
			boat:PivotTo(cframe)
		else
			local p = boat.PrimaryPart or basePart
			p.CFrame = cframe
		end
	end

	local startPos = getPos()
	if not startPos then
		return false
	end

	local cruiseY = math.max(startPos.Y, toPos.Y, CRUISE_MIN_Y) + FLY_CLEARANCE
	local waypoint = Vector3.new(toPos.X, cruiseY, toPos.Z)
	local landing = Vector3.new(toPos.X, toPos.Y + 6, toPos.Z)
	local descending = false
	local last = os.clock()
	local arrived = false

	while self._running and not self._destroyed do
		local position = getPos()
		if not position then
			break
		end
		if not descending and (waypoint - position).Magnitude <= 4 then
			descending = true
		end
		local target = if descending then landing else waypoint
		local delta = target - position
		local distance = delta.Magnitude
		if descending and distance <= stopDistance then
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
		RunService.Heartbeat:Wait()
	end

	if arrived and self._running and not self._destroyed then
		-- Se baja del barco y deja al personaje en la isla.
		local humanoid = self:_getHumanoid()
		if humanoid then
			pcall(function()
				humanoid.Sit = false
			end)
			task.wait(0.1)
		end
		local root = self:_getRoot()
		if root then
			pcall(function()
				root.CFrame = CFrame.new(toPos.X, toPos.Y + 6, toPos.Z)
			end)
		end
	end
	return arrived
end

-- Vuela hasta el portal y espera el teletransporte.
function Travel:_doPortal(step: any): boolean
	self:_setStatus("Entrando al portal...")
	if not self:_flyAir(step.originPos, PORTAL_STOP_DISTANCE) then
		return false
	end

	local root = self:_getRoot()
	if not root then
		return false
	end
	local before = root.Position
	local deadline = os.clock() + TELEPORT_TIMEOUT

	while self._running and not self._destroyed and os.clock() < deadline do
		local currentRoot = self:_getRoot()
		if not currentRoot then
			return false
		end
		if (currentRoot.Position - before).Magnitude >= TELEPORT_MIN_DISTANCE then
			self:_log("portal usado")
			return true
		end
		-- Empuja suavemente al personaje dentro de la columna del portal.
		pcall(function()
			currentRoot.CFrame = CFrame.new(step.originPos)
		end)
		task.wait(0.1)
	end
	return false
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
	for _, boatName in ipairs(BOAT_NAMES) do
		if not self._running or self._destroyed then
			return nil
		end
		pcall(function()
			commF:InvokeServer("BuyBoat", boatName)
		end)
		local deadline = os.clock() + 1.5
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
	if humanoid.SeatPart == seat then
		return true
	end

	pcall(function()
		humanoid.Sit = false
	end)
	task.wait(0.05)

	local deadline = os.clock() + 1.2
	while self._running and not self._destroyed and os.clock() < deadline do
		pcall(function()
			root.CFrame = seat.CFrame
		end)
		pcall(function()
			seat:Sit(humanoid)
		end)
		pcall(function()
			humanoid.Sit = true
		end)
		task.wait(0.05)
		if humanoid.SeatPart == seat then
			return true
		end
	end
	return humanoid.SeatPart == seat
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

function Travel:_findPortalObjects()
	self._portalObjects = self._portalObjects or {}
	if self._portalObjects.ripIndra and self._portalObjects.tyrant then
		return
	end
	if self._sea ~= 3 then
		return
	end
	local now = os.clock()
	if self._portalLastScan and (now - self._portalLastScan) < 1 then
		return
	end

	self._portalLastScan = now
	local roots = {}
	for _, name in ipairs({ "Map", "_WorldOrigin", "WorldOrigin" }) do
		local root = workspace:FindFirstChild(name)
		if root then
			table.insert(roots, root)
		end
	end
	for _, child in ipairs(workspace:GetChildren()) do
		if child ~= workspace.CurrentCamera then
			table.insert(roots, child)
		end
	end
	for _, root in ipairs(roots) do
		local ok, descendants = pcall(function()
			return root:GetDescendants()
		end)
		if ok and type(descendants) == "table" then
			for _, item in ipairs(descendants) do
				if item:IsA("Model") or item:IsA("BasePart") or item:IsA("Folder") or item:IsA("Configuration") then
					local name = string.lower(item.Name)
					if string.find(name, "portal", 1, true) then
						if string.find(name, "tyrant", 1, true) then
							self._portalObjects.tyrant = self._portalObjects.tyrant or item
						elseif string.find(name, "indra", 1, true) then
							self._portalObjects.ripIndra = self._portalObjects.ripIndra or item
						end
					end
				end
			end
		end
	end
end

function Travel:_detectPortals()
	local detected = { ripIndra = nil, tyrant = nil }
	local player = self._player
	if player then
		local okAttrs, attrs = pcall(function()
			return player:GetAttributes()
		end)
		if okAttrs and type(attrs) == "table" then
			for name, value in pairs(attrs) do
				local flag = flagName(name)
				local bool = boolFromValue(value)
				if flag and bool ~= nil and detected[flag] == nil then
					detected[flag] = bool
				end
			end
		end
		local data = player:FindFirstChild("Data")
		if data then
			local okDesc, descendants = pcall(function()
				return data:GetDescendants()
			end)
			if okDesc and type(descendants) == "table" then
				for _, item in ipairs(descendants) do
					if item:IsA("ValueBase") then
						local flag = flagName(item.Name)
						local bool = boolFromValue(item.Value)
						if flag and bool ~= nil and detected[flag] == nil then
							detected[flag] = bool
						end
					end
				end
			end
		end
	end

	self:_findPortalObjects()
	if detected.ripIndra == nil then
		detected.ripIndra = readUnlockHint(self._portalObjects.ripIndra)
	end
	if detected.tyrant == nil then
		detected.tyrant = readUnlockHint(self._portalObjects.tyrant)
	end

	self._ripDetected = detected.ripIndra
	self._tyrantDetected = detected.tyrant
	-- Sin pista clara se asume desbloqueado; si el portal no responde, la ruta
	-- usa el respaldo.
	self._ripIndra = detected.ripIndra ~= false
	self._tyrant = detected.tyrant ~= false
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
	if force then
		self:_detectPortals()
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
