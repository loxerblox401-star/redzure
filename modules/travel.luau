--[[
	Redzure — modules/travel.luau

	Viaje entre islas de Blox Fruits: el script detecta solo el mar actual, el
	HOME del jugador y si Rip Indra / Tyrant estan desbloqueados (portales del
	Castle on the Sea). El jugador solo elige la isla destino. El modulo planea
	la ruta mas rapida (siempre automatica) y la ejecuta.

	Metodos de viaje:
		- Sin barco: mueve el personaje a la velocidad del slider (100..500).
		- Barco: usa tu barco (o lo compra si estas junto al Boat Dealer) y lo
		  mueve a la velocidad del slider (100..500).
		- HOME: teletransporte al checkpoint guardado (CommF_ "TeleportToSpawn").
		- Portales (solo Third Sea): Castle <-> Mansion (Floating Turtle) y
		  Castle <-> Hydra necesitan Rip Indra; Castle <-> Tiki Outpost necesita
		  Tyrant. Se camina dentro del portal y se espera el teletransporte.

	Optimizacion: grafo de islas de un mar con Dijkstra sobre estados
	(isla, homeUsado, portalUsado). Cada ruta se compara en tiempo estimado.

	Velocidades y coordenadas son configurables; si un portal no responde se
	recurre a caminar directo al destino.

	Ciclo de vida (AGENTS.md):
		Init(deps)      deps.player y deps.logger son opcionales.
		Toggle(state)   Empieza o detiene el viaje (nil = invertir).
		Destroy()       Detiene el viaje y libera referencias.

	Metodos publicos:
		SetSea(n) / GetSea()             Mar actual (1..3).
		SetDestination(id)               Isla destino en el mar actual.
		GetHomePoint() / GetHomeLabel()  HOME detectado (solo usable en su mar).
		SetHomeHere(id)                  Fija el HOME; solo si estas en esa isla.
		GetPortalSummary()               Estado detectado de los portales.
		Refresh()                        Vuelve a detectar HOME y portales.
		SetWalkSpeed(n) / SetBoatSpeed(n)    Velocidad 100..500 studs/s.
		GetIslands()                     Lista de islas del mar actual { id, name, pos }.
		PlanPreview()                    Texto con la ruta optima (para la UI).
		SetStatusListener(fn)            fn(texto) cuando cambia el estado.
		IsRunning() / GetStatus()
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local MIN_SPEED = 100
local MAX_SPEED = 500
local DEFAULT_WALK_SPEED = 200
local DEFAULT_BOAT_SPEED = 350

local STOP_DISTANCE = 10
local PORTAL_STOP_DISTANCE = 3
local BOAT_STOP_DISTANCE = 18

-- Tiempos estimados (segundos) que usa el planificador.
local PORTAL_TIME = 2.0
local HOME_TIME = 1.5
local BOARD_TIME = 1.2
local BOAT_EDGE_OVERHEAD = 0.6

local TELEPORT_TIMEOUT = 3.0
local TELEPORT_MIN_DISTANCE = 150
local HOME_MIN_DISTANCE = 30

local AVAILABLE_METHODS = { auto = true, walk = true, boat = true, home = true, portal = true }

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
Travel.MAX_SPEED = MAX_SPEED
Travel.METHODS = { "auto", "walk", "boat", "home", "portal" }

local function stateKey(islandId: string, homeUsed: boolean, portalUsed: boolean): string
	return islandId .. "|" .. (if homeUsed then "1" else "0") .. "|" .. (if portalUsed then "1" else "0")
end

local function clampSpeed(value: any, fallback: number): number
	local number = tonumber(value)
	if not number or number ~= number then
		return fallback
	end
	return math.floor(math.clamp(number, MIN_SPEED, MAX_SPEED) + 0.5)
end

-- ---------------------------------------------------------------------------
-- Deteccion automatica (HOME y portales)
-- ---------------------------------------------------------------------------

local function normalizeName(text: any): string
	local value = string.lower(tostring(text or ""))
	value = string.gsub(value, "[%s_%-%'%|]", "")
	return value
end

local HOME_ALIASES = {
	starterisland = { sea = 1, id = "starter" },
	piratestarter = { sea = 1, id = "starter" },
	usoppisland = { sea = 2, id = "usoap_island" },
}

local HOME_LOOKUP = {}
for sea, list in pairs(ISLANDS) do
	for _, island in ipairs(list) do
		HOME_LOOKUP[normalizeName(island.name)] = { sea = sea, id = island.id }
		HOME_LOOKUP[normalizeName(island.id)] = { sea = sea, id = island.id }
	end
end
for key, entry in pairs(HOME_ALIASES) do
	HOME_LOOKUP[key] = entry
end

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
	self._lastLog = 0

	self._commF = nil

	self._sea = SEA_PLACE_IDS[game.PlaceId] or 1
	self._destination = nil
	self._home = nil
	self._homeSea = nil
	self._homeRaw = nil
	self._ripIndra = false
	self._tyrant = false
	self._ripDetected = nil
	self._tyrantDetected = nil
	self._portalObjects = {}
	self._portalLastScan = nil
	self._method = "auto"
	self._walkSpeed = DEFAULT_WALK_SPEED
	self._boatSpeed = DEFAULT_BOAT_SPEED

	local root = self:_getRoot()
	local startPos = if root then root.Position else ISLANDS[self._sea][1].pos
	self._destination = self:_nearestIslandId(startPos) or ISLANDS[self._sea][1].id

	self:_detectSea(true)
	self:_detectHome()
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
	self._destroyed = true
	self._running = false
	self._thread = nil
	self._onStatus = nil
	self._logger = nil
	self._player = nil
	self._commF = nil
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
	-- El HOME se vuelve a leer: solo se usa si pertenece al mar actual.
	self:_detectHome()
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

function Travel:GetHomePoint(): string?
	if self._home and self._homeSea == self._sea then
		return self._home
	end
	return nil
end

function Travel:GetHomeLabel(): string
	local island = nil
	if self._home and self._homeSea then
		local index = ISLAND_INDEX[self._homeSea]
		island = index and index[self._home]
	end
	if self._home and self._homeSea == self._sea then
		return if island then island.name else self._home
	end
	if self._home and self._homeSea then
		local name = if island then island.name else self._home
		return name .. " (OTRO MAR: SEA " .. tostring(self._homeSea) .. ")"
	end
	if self._homeRaw and self._homeRaw ~= "" then
		return self._homeRaw .. " (NO RECONOCIDO)"
	end
	return "DESCONOCIDO"
end

function Travel:SetHomePoint(id: any): string?
	if self._destroyed then
		return self:GetHomePoint()
	end
	if id == nil or id == "" or id == "__none__" then
		self._home = nil
		self._homeSea = nil
		self._homeRaw = nil
	elseif type(id) == "string" and ISLAND_INDEX[self._sea][id] then
		self._home = id
		self._homeSea = self._sea
		self._homeRaw = nil
	end
	return self:GetHomePoint()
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
	self:_detectHome()
	self:_detectPortals()
end

-- Comprueba si se puede fijar el HOME en `islandId`.
-- El servidor asigna el spawn mas cercano al personaje, asi que solo se
-- permite si el jugador esta parado en esa misma isla.
function Travel:CanSetHome(islandId: any): (boolean, string)
	if self._destroyed then
		return false, "script detenido"
	end
	if type(islandId) ~= "string" or not ISLAND_INDEX[self._sea][islandId] then
		return false, "isla no valida en este mar"
	end
	if self._sea == 1 then
		return false, "Sea 1 no tiene Set Home Point"
	end
	local target = ISLAND_INDEX[self._sea][islandId]
	local current = self:CurrentIslandId()
	if current ~= islandId then
		return false, "debes estar en " .. target.name .. " para fijar el HOME"
	end
	return true, "ok"
end

function Travel:SetHomeHere(islandId: any): (boolean, string)
	local can, reason = self:CanSetHome(islandId)
	if not can then
		return false, tostring(reason)
	end
	local target = ISLAND_INDEX[self._sea][islandId]
	local commF = self:_getCommF()
	if not commF then
		return false, "no se encontro CommF_"
	end
	if self._home == islandId and self._homeSea == self._sea then
		return true, "el HOME ya estaba en " .. target.name
	end

	-- Acerca al personaje al spawn de la isla elegida antes de pedir el cambio.
	local root = self:_getRoot()
	if root then
		pcall(function()
			root.CFrame = CFrame.new(target.pos)
		end)
		task.wait(0.1)
	end

	local before = self._homeRaw
	local ok = pcall(function()
		commF:InvokeServer("SetSpawnPoint")
	end)
	if not ok then
		return false, "el servidor rechazo SetSpawnPoint"
	end

	local deadline = os.clock() + 2.0
	self:_detectHome()
	while os.clock() < deadline do
		if self._home == islandId and self._homeSea == self._sea then
			return true, "HOME fijado en " .. target.name
		end
		task.wait(0.1)
		self:_detectHome()
	end
	if self._home == islandId and self._homeSea == self._sea then
		return true, "HOME fijado en " .. target.name
	end
	if self._homeRaw == before then
		return false, "el HOME no cambio (sigue en " .. self:GetHomeLabel() .. ")"
	end
	return false, "el HOME quedo en " .. self:GetHomeLabel()
end

function Travel:GetMethod(): string
	return self._method
end

function Travel:SetMethod(method: any): string
	if type(method) == "string" and AVAILABLE_METHODS[method] then
		self._method = method
	end
	return self._method
end

function Travel:SetWalkSpeed(speed: any): number
	self._walkSpeed = clampSpeed(speed, self._walkSpeed)
	return self._walkSpeed
end

function Travel:GetWalkSpeed(): number
	return self._walkSpeed
end

function Travel:SetBoatSpeed(speed: any): number
	self._boatSpeed = clampSpeed(speed, self._boatSpeed)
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

function Travel:_makePlan(steps: { any }, totalTime: number, routeOverride: string?, distanceOverride: number?): any
	local parts = {}
	local totalDistance = 0
	for _, step in ipairs(steps) do
		if step.type == "travel" then
			totalDistance += step.distance or 0
			table.insert(parts, if step.method == "boat" then "BARCO" else "CAMINAR")
		elseif step.type == "home" then
			table.insert(parts, "HOME")
		elseif step.type == "portal" then
			table.insert(parts, "PORTAL")
		end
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

	-- El metodo es siempre automatico: se elige la ruta mas rapida.
	local allowWalk = true
	local allowBoat = true
	local homeId = self:GetHomePoint()
	local allowHome = homeId ~= nil
	local allowPortal = true
	local boatAvailable = allowBoat and (self:_findOwnBoat() ~= nil or self:_dealerNearby() ~= nil)

	local walkSpeed = self._walkSpeed
	local boatSpeed = self._boatSpeed

	local function travelOption(fromPos: Vector3, toPos: Vector3)
		local distance = (toPos - fromPos).Magnitude
		local best = nil
		if allowWalk then
			best = { method = "walk", cost = distance / walkSpeed, distance = distance }
		end
		if boatAvailable then
			local cost = BOARD_TIME + BOAT_EDGE_OVERHEAD + distance / boatSpeed
			if not best or cost < best.cost then
				best = { method = "boat", cost = cost, distance = distance }
			end
		end
		return best
	end

	-- Ya estas en la isla destino: solo ve al punto exacto.
	if startId == dest.id then
		local option = travelOption(startPos, dest.pos)
		if not option then
			return nil, "metodo no disponible"
		end
		local step = {
			type = "travel",
			method = option.method,
			toPos = dest.pos,
			toIsland = dest.id,
			distance = option.distance,
		}
		local route = if option.method == "boat" then "BARCO" else "CAMINAR"
		return self:_makePlan({ step }, option.cost, route, option.distance), nil
	end

	local startKey = stateKey(startId, false, false)
	local dist: { [string]: number } = { [startKey] = 0 }
	local meta: { [string]: any } = {
		[startKey] = { id = startId, homeUsed = false, portalUsed = false },
	}
	local prev: { [string]: any } = {}
	local visited: { [string]: boolean } = {}

	local function relax(fromKey: string, toId: string, homeUsed: boolean, portalUsed: boolean, cost: number, step: any)
		local toKey = stateKey(toId, homeUsed, portalUsed)
		if not meta[toKey] then
			meta[toKey] = { id = toId, homeUsed = homeUsed, portalUsed = portalUsed }
		end
		local newDist = dist[fromKey] + cost
		local old = dist[toKey]
		if old == nil or newDist < old then
			dist[toKey] = newDist
			prev[toKey] = { from = fromKey, step = step }
		end
	end

	while true do
		local currentKey = nil
		local currentDist = math.huge
		for k, d in pairs(dist) do
			if not visited[k] and d < currentDist then
				currentKey = k
				currentDist = d
			end
		end
		if not currentKey then
			break
		end
		visited[currentKey] = true

		local state = meta[currentKey]
		local u = state.id
		local fromPos = if currentKey == startKey then startPos else index[u].pos

		-- Viaje normal (caminando o en barco) a cualquier otra isla.
		for _, other in ipairs(islands) do
			if other.id ~= u then
				local option = travelOption(fromPos, other.pos)
				if option then
					relax(currentKey, other.id, state.homeUsed, state.portalUsed, option.cost, {
						type = "travel",
						method = option.method,
						toPos = other.pos,
						toIsland = other.id,
						distance = option.distance,
					})
				end
			end
		end

		-- Portales del Third Sea.
		if allowPortal then
			for _, portal in ipairs(PORTALS[self._sea] or {}) do
				local unlocked = if portal.requires == "ripIndra" then self:GetRipIndra()
					elseif portal.requires == "tyrant" then self:GetTyrant()
					else true
				if unlocked then
					if u == portal.a then
						relax(currentKey, portal.b, state.homeUsed, true, PORTAL_TIME, {
							type = "portal",
							originPos = portal.posA,
							toIsland = portal.b,
						})
					elseif u == portal.b then
						relax(currentKey, portal.a, state.homeUsed, true, PORTAL_TIME, {
							type = "portal",
							originPos = portal.posB,
							toIsland = portal.a,
						})
					end
				end
			end
		end

		-- Home (teletransporte al checkpoint guardado, solo si es del mar actual).
		if allowHome and not state.homeUsed then
			relax(currentKey, homeId, true, state.portalUsed, HOME_TIME, {
				type = "home",
				toIsland = homeId,
			})
		end
	end

	-- Elige el mejor estado final en la isla destino.
	local bestKey = nil
	local bestCost = math.huge
	for k, d in pairs(dist) do
		local state = meta[k]
		if state and state.id == dest.id and d < bestCost then
			bestKey = k
			bestCost = d
		end
	end

	if not bestKey then
		return nil, "sin ruta disponible"
	end

	local steps = {}
	local k = bestKey
	while k ~= startKey do
		local entry = prev[k]
		if not entry then
			return nil, "ruta rota"
		end
		table.insert(steps, 1, entry.step)
		k = entry.from
	end

	return self:_makePlan(steps, bestCost), nil
end

-- ---------------------------------------------------------------------------
-- Ejecucion del viaje
-- ---------------------------------------------------------------------------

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

	local ok = true
	for _, step in ipairs(plan.steps) do
		if not self._running or self._destroyed then
			ok = false
			break
		end

		if step.type == "home" then
			self:_log("usando HOME")
			if not self:_doHome(step) then
				self:_log("HOME no respondio")
				ok = false
				break
			end
		elseif step.type == "portal" then
			self:_log("usando portal hacia " .. tostring(step.toIsland))
			if not self:_doPortal(step) then
				self:_log("el portal no se activo")
				ok = false
				break
			end
		elseif step.type == "travel" then
			local arrived = false
			if step.method == "boat" then
				self:_setStatus("Viajando en barco...")
				arrived = self:_doBoat(step.toPos)
				if not arrived and self._running and not self._destroyed then
					self:_log("barco no disponible: camino al destino")
					self:_setStatus("Viajando sin barco...")
					arrived = self:_doWalk(step.toPos, STOP_DISTANCE)
				end
			else
				self:_setStatus("Viajando sin barco...")
				arrived = self:_doWalk(step.toPos, STOP_DISTANCE)
			end
			if not arrived then
				ok = false
				break
			end
		end
	end

	-- Si HOME o un portal fallo, respaldo: caminar directo al destino.
	if not ok and self._running and not self._destroyed and dest then
		self:_log("respaldo: camino directo a " .. dest.name)
		self:_setStatus("Respaldo: caminando a " .. dest.name)
		ok = self:_doWalk(dest.pos, STOP_DISTANCE)
	end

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

-- Mueve el personaje en linea recta a `toPos` a la velocidad sin barco.
function Travel:_doWalk(toPos: Vector3, stopDistance: number): boolean
	stopDistance = stopDistance or STOP_DISTANCE

	-- Si estaba sentado en un barco, lo baja antes de caminar.
	local humanoid = self:_getHumanoid()
	if humanoid and humanoid.Sit then
		pcall(function()
			humanoid.Sit = false
		end)
		task.wait(0.05)
	end

	local last = os.clock()
	while self._running and not self._destroyed do
		local root = self:_getRoot()
		if not root then
			return false
		end
		local currentHumanoid = self:_getHumanoid()
		if currentHumanoid and currentHumanoid.Health <= 0 then
			return false
		end

		local position = root.Position
		local delta = toPos - position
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
			root.CFrame = root.CFrame.Rotation + newPos
		end
		RunService.Heartbeat:Wait()
	end
	return false
end

-- Camina hasta el portal y espera el teletransporte.
function Travel:_doPortal(step: any): boolean
	self:_setStatus("Entrando al portal...")
	if not self:_doWalk(step.originPos, PORTAL_STOP_DISTANCE) then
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

-- Teletransporte al checkpoint (HOME) con el remoto del juego.
function Travel:_doHome(step: any): boolean
	self:_setStatus("Teleportando al HOME...")
	local commF = self:_getCommF()
	if not commF then
		return false
	end
	local root = self:_getRoot()
	if not root then
		return false
	end
	local before = root.Position

	local ok = pcall(function()
		commF:InvokeServer("TeleportToSpawn")
	end)
	if not ok then
		return false
	end

	local deadline = os.clock() + TELEPORT_TIMEOUT
	while self._running and not self._destroyed and os.clock() < deadline do
		task.wait(0.1)
		local currentRoot = self:_getRoot()
		if currentRoot then
			if (currentRoot.Position - before).Magnitude >= HOME_MIN_DISTANCE then
				return true
			end
			if self:_nearestIslandId(currentRoot.Position) == step.toIsland then
				return true
			end
		end
	end
	return false
end

-- Viaja en tu barco (lo compra si estas junto al Boat Dealer).
function Travel:_doBoat(toPos: Vector3): boolean
	local boat = self:_findOwnBoat()
	if not boat then
		boat = self:_tryBuyBoat()
	end
	if not boat then
		return false
	end
	if not self:_boardBoat(boat) then
		self:_log("no se pudo subir al barco")
		return false
	end

	local part = boat.PrimaryPart or boat:FindFirstChild("VehicleSeat") or boat:FindFirstChild("Seat")
	if not part or not part:IsA("BasePart") then
		return false
	end

	local target = Vector3.new(toPos.X, part.Position.Y, toPos.Z)
	local arrived = false
	local last = os.clock()

	while self._running and not self._destroyed do
		if boat.Parent == nil or part.Parent == nil then
			break
		end
		local position = part.Position
		local flat = Vector3.new(target.X - position.X, 0, target.Z - position.Z)
		local distance = flat.Magnitude
		if distance <= BOAT_STOP_DISTANCE then
			arrived = true
			break
		end

		local now = os.clock()
		local dt = math.clamp(now - last, 0.001, 0.1)
		last = now

		local dir = flat.Unit
		local stepLength = math.min(self._boatSpeed * dt, distance)
		local newPos = position + dir * stepLength
		part.CFrame = CFrame.lookAt(newPos, newPos + dir)
		RunService.Heartbeat:Wait()
	end

	if arrived and self._running and not self._destroyed then
		-- Baja del barco y deja al personaje en la isla.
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

function Travel:_findOwnBoat(): any
	local boats = workspace:FindFirstChild("Boats")
	local player = self._player
	if not boats or not player then
		return nil
	end
	for _, boat in ipairs(boats:GetChildren()) do
		if boat:IsA("Model") and (boat:FindFirstChild("VehicleSeat") or boat:FindFirstChild("Seat")) then
			local owner = boat:FindFirstChild("BoatOwner") or boat:FindFirstChild("Owner")
			local value = owner and owner.Value
			if typeof(value) == "Instance" then
				value = value.Name
			end
			if value == player.Name then
				return boat
			end
		end
	end
	return nil
end

function Travel:_dealerNearby(): any
	local npcs = workspace:FindFirstChild("NPCs")
	local root = self:_getRoot()
	if not npcs or not root then
		return nil
	end
	for _, npc in ipairs(npcs:GetChildren()) do
		if npc.Name == "Boat Dealer" then
			local part = if npc:IsA("BasePart") then npc else (npc:FindFirstChild("HumanoidRootPart") or npc:FindFirstChildWhichIsA("BasePart", true))
			if part and (part.Position - root.Position).Magnitude <= 40 then
				return npc
			end
		end
	end
	return nil
end

function Travel:_tryBuyBoat(): any
	local npc = self:_dealerNearby()
	if not npc then
		return nil
	end
	local commF = self:_getCommF()
	if not commF then
		return nil
	end

	for _, boatName in ipairs({ "Boat", "Guardian" }) do
		pcall(function()
			commF:InvokeServer("BuyBoat", boatName)
		end)
		local deadline = os.clock() + 1.6
		while self._running and not self._destroyed and os.clock() < deadline do
			task.wait(0.1)
			local boat = self:_findOwnBoat()
			if boat then
				return boat
			end
		end
	end
	return nil
end

function Travel:_boardBoat(boat: any): boolean
	local seat = boat:FindFirstChild("VehicleSeat") or boat:FindFirstChild("Seat")
	if not seat or not seat:IsA("BasePart") then
		return false
	end
	local humanoid = self:_getHumanoid()
	local root = self:_getRoot()
	if not humanoid or not root then
		return false
	end
	if humanoid.SeatPart == seat then
		return true
	end

	pcall(function()
		humanoid.Sit = false
	end)
	task.wait(0.05)
	pcall(function()
		root.CFrame = seat.CFrame + Vector3.new(0, 2, 0)
	end)
	task.wait(0.1)
	pcall(function()
		humanoid.Sit = true
	end)
	pcall(function()
		root.CFrame = seat.CFrame
	end)

	local deadline = os.clock() + 1.0
	while self._running and not self._destroyed and os.clock() < deadline do
		task.wait(0.05)
		if humanoid.SeatPart == seat then
			return true
		end
	end
	pcall(function()
		root.CFrame = seat.CFrame
	end)
	task.wait(0.1)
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
	-- usa el respaldo a pie.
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
		self:_detectHome()
		self:_detectPortals()
	end
end

function Travel:_detectHome()
	local player = self._player
	local raw = nil
	if player then
		local data = player:FindFirstChild("Data")
		local spawnPoint = data and data:FindFirstChild("SpawnPoint")
		if spawnPoint and spawnPoint:IsA("ValueBase") then
			raw = spawnPoint.Value
		end
	end
	self._homeRaw = if raw ~= nil and tostring(raw) ~= "" then tostring(raw) else nil
	self._home = nil
	self._homeSea = nil
	if not self._homeRaw then
		return
	end

	local key = normalizeName(self._homeRaw)
	local entry = HOME_LOOKUP[key]
	if not entry and key ~= "" then
		for name, candidate in pairs(HOME_LOOKUP) do
			if name ~= "" and (string.find(key, name, 1, true) or string.find(name, key, 1, true)) then
				entry = candidate
				break
			end
		end
	end
	if entry then
		self._home = entry.id
		self._homeSea = entry.sea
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
