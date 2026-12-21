--[[
	Redzure — modules/hits.luau

	"Hit Near Mobs": golpea automaticamente al mob vivo mas cercano dentro del
	rango usando los remotos reales del juego (estilo Blox Fruits):

		ReplicatedStorage.Modules.Net["RE/RegisterAttack"]:FireServer(cooldown, paso)
		ReplicatedStorage.Modules.Net["RE/RegisterHit"]:FireServer(parteDelMob, {}, nil, sesion)

	El primer argumento de RegisterHit debe ser una parte del mob objetivo
	(el servidor valida el golpe contra esa parte).

	La sesion de combate se obtiene de dos formas:
		1) Calculandola con SendHitsToServer (como en scripts publicos de Blox Fruits).
		2) Capturando un golpe real tuyo con hookmetamethod si (1) no esta disponible.
		   Si no hay sesion todavia, simula un clic sobre el mob para provocar un golpe real.

	Los objetivos se buscan dentro del contenedor configurable de enemigos, para
	no confundir NPCs de servicio/quest con enemigos.

	Ciclo de vida (AGENTS.md):
		Init(deps)      deps.player y getMobContainer son opcionales.
		Toggle(state)   Activa/desactiva (nil = invertir).
		Destroy()       Detiene el bucle, quita el hook y libera referencias.

	Métodos públicos:
		SetRange(studs)    Rango de busqueda en studs (5..100).
	SetDelay(seg)      Delay minimo entre golpes en segundos (0.4..2).
		RefreshSession()   Olvida la sesion guardada para recalcularla.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local MIN_RANGE = 5
local MAX_RANGE = 100
local DEFAULT_RANGE = 25

local MIN_DELAY = 0.4
local MAX_DELAY = 2
local DEFAULT_DELAY = 0.4

-- Pasos de combo observados en el cliente del juego.
local ATTACK_STEPS = {
	{ cooldown = 0.4, step = 1 },
	{ cooldown = 0.4, step = 2 },
	{ cooldown = 0.4, step = 3 },
	{ cooldown = 0.9, step = 4 },
}

-- Partes del mob que se prueban, en orden de preferencia, para RegisterHit.
local MOB_PARTS = {
	"RightLowerLeg",
	"LeftLowerLeg",
	"UpperTorso",
	"LowerTorso",
	"Torso",
	"HumanoidRootPart",
	"Head",
}

local Hits = {}
Hits.__index = Hits

-- ---------------------------------------------------------------------------
-- Utilidades de ejecutor
-- ---------------------------------------------------------------------------

local function readUpvalue(fn: any, index: number): (boolean, any)
	if type(getupvalue) == "function" then
		local ok, value = pcall(getupvalue, fn, index)
		if ok then
			return true, value
		end
	end
	if type(debug) == "table" and type(debug.getupvalue) == "function" then
		local ok, _, value = pcall(debug.getupvalue, fn, index)
		if ok then
			return true, value
		end
	end
	if type(getupvalues) == "function" then
		local ok, values = pcall(getupvalues, fn)
		if ok and type(values) == "table" and values[index] ~= nil then
			return true, values[index]
		end
	end
	return false, nil
end

-- ---------------------------------------------------------------------------
-- Ciclo de vida
-- ---------------------------------------------------------------------------

function Hits.Init(deps: any)
	local self = setmetatable({}, Hits)
	deps = deps or {}

	self._player = deps.player or Players.LocalPlayer
	self._mobContainer = deps.mobContainer
	self._getMobContainer = deps.getMobContainer
	self._netwatch = deps.netwatch
	self._watch = nil
	self._logger = nil
	self._enabled = false
	self._range = DEFAULT_RANGE
	self._delay = DEFAULT_DELAY
	self._destroyed = false
	self._thread = nil
	self._lastLog = 0
	self._lastHitLog = 0

	self._registerAttack = nil
	self._registerHit = nil
	self._session = nil
	self._hitPart = nil
	self._stepIndex = 0
	self._partIndex = 0
	self._sessionLogged = false
	self._targetProvider = nil

	self._namecallHooked = false
	self._originalNamecall = nil

	return self
end

-- state == nil invierte el estado actual.
function Hits:Toggle(state: any)
	if self._destroyed then
		return
	end

	local enabled
	if state == nil then
		enabled = not self._enabled
	else
		enabled = state == true
	end

	if enabled == self._enabled then
		return
	end
	self._enabled = enabled

	if enabled then
		self:_resolveRemotes()
		self._session = self:_computeSession()
		self:_hookCapture()
		self:_log("activado: RegisterHit usa parte del mob")

		self._thread = task.spawn(function()
			while not self._destroyed and self._enabled do
				local waitTime = self._delay
				local ok, result = pcall(function()
					return self:_tick()
				end)
				if not ok then
					warn("[Redzure/hits] " .. tostring(result))
				elseif type(result) == "number" and result > 0 then
					waitTime = result
				end
				task.wait(math.max(waitTime, 0.02))
			end
			self._thread = nil
		end)
	else
		self._thread = nil
		self:_unhookCapture()
	end
end

function Hits:Destroy()
	if self._destroyed then
		return
	end
	self._destroyed = true
	self._enabled = false
	self._thread = nil
	self:_unhookCapture()
	self._player = nil
	self._mobContainer = nil
	self._getMobContainer = nil
	self._registerAttack = nil
	self._registerHit = nil
end

-- ---------------------------------------------------------------------------
-- Configuración
-- ---------------------------------------------------------------------------

function Hits:SetRange(range: number): number
	if self._destroyed then
		return self._range
	end
	local value = tonumber(range)
	if not value or value ~= value then
		return self._range
	end
	self._range = math.clamp(value, MIN_RANGE, MAX_RANGE)
	return self._range
end

function Hits:SetDelay(delay: number): number
	if self._destroyed then
		return self._delay
	end
	local value = tonumber(delay)
	if not value or value ~= value then
		return self._delay
	end
	self._delay = math.clamp(value, MIN_DELAY, MAX_DELAY)
	return self._delay
end

function Hits:RefreshSession()
	self._session = nil
end

-- Permite que el modulo escriba sus mensajes en el registro del logger.
function Hits:SetLogger(logger: any)
	self._logger = logger
end

function Hits:SetTargetProvider(provider: any)
	self._targetProvider = if type(provider) == "function" then provider else nil
end

-- ---------------------------------------------------------------------------
-- Remotos y sesion
-- ---------------------------------------------------------------------------

function Hits:_resolveRemotes(): boolean
	if self._registerAttack and self._registerHit then
		if self._registerAttack.Parent and self._registerHit.Parent then
			return true
		end
	end
	self._registerAttack = nil
	self._registerHit = nil

	local modules = ReplicatedStorage:FindFirstChild("Modules")
	local net = modules and modules:FindFirstChild("Net")
	if net then
		self._registerAttack = net:FindFirstChild("RE/RegisterAttack")
		self._registerHit = net:FindFirstChild("RE/RegisterHit")
	end

	if not (self._registerAttack and self._registerHit) then
		for _, item in ipairs(ReplicatedStorage:GetDescendants()) do
			if item:IsA("RemoteEvent") then
				if item.Name == "RE/RegisterAttack" then
					self._registerAttack = item
				elseif item.Name == "RE/RegisterHit" then
					self._registerHit = item
				end
			end
		end
	end

	return self._registerAttack ~= nil and self._registerHit ~= nil
end

-- Intenta calcular la sesion de combate a partir de SendHitsToServer.
function Hits:_computeSession(): string?
	local player = self._player
	if not player then
		return nil
	end
	if type(getrenv) ~= "function" then
		return nil
	end

	local ok, session = pcall(function()
		local env = getrenv()
		local sendHits = env and env._G and env._G.SendHitsToServer
		if type(sendHits) ~= "function" then
			return nil
		end
		local found, combatThread = readUpvalue(sendHits, 1)
		if not found or combatThread == nil then
			return nil
		end
		local userIdSlice = tostring(player.UserId):sub(2, 4)
		local memorySlice = tostring(combatThread):sub(11, 15)
		if #userIdSlice == 0 or #memorySlice == 0 then
			return nil
		end
		return userIdSlice .. memorySlice
	end)

	if ok and type(session) == "string" and #session >= 4 then
		return session
	end
	return nil
end

-- Guarda la sesion de un RegisterHit real.
function Hits:_captureFromHit(_part: any, session: any)
	if type(session) == "string" and #session >= 4 and session ~= self._session then
		self._session = session
		self:_log("sesion capturada: " .. tostring(session))
	end
end

-- Observa los golpes reales del jugador para copiar la sesion y la parte usada.
function Hits:_hookCapture()
	-- 1) Hook compartido (netwatch).
	if self._netwatch then
		if self._watch then
			return
		end
		local hits = self
		self._watch = self._netwatch:Watch(nil, function(remote, method, part, _arg2, _arg3, session)
			if not hits._enabled or method ~= "FireServer" then
				return
			end
			local okName, name = pcall(function()
				return remote.Name
			end)
			if not okName or name ~= "RE/RegisterHit" then
				return
			end
			hits:_captureFromHit(part, session)
		end)
		if self._watch then
			self._namecallHooked = true
			if not self._sessionLogged then
				self._sessionLogged = true
				self:_log("escuchando RE/RegisterHit para capturar la sesion")
			end
		else
			self:_log("netwatch no pudo enganchar FireServer")
		end
		return
	end

	-- 2) Respaldo: hook propio si se usa sin netwatch.
	if self._namecallHooked then
		return
	end
	if type(hookmetamethod) ~= "function" or type(getnamecallmethod) ~= "function" then
		return
	end

	local hits = self
	local original
	local ok, result = pcall(function()
		original = hookmetamethod(game, "__namecall", function(target, ...)
			if hits._enabled and getnamecallmethod() == "FireServer" and target == hits._registerHit then
				local okArgs, part, _, _, session = pcall(function(...)
					return ...
				end, ...)
				if okArgs then
					hits:_captureFromHit(part, session)
				end
			end
			return original(target, ...)
		end)
	end)

	if ok and type(original) == "function" then
		self._originalNamecall = original
		self._namecallHooked = true
	else
		self._originalNamecall = nil
		self._namecallHooked = false
	end
end

function Hits:_unhookCapture()
	if self._watch then
		pcall(function()
			self._watch.Disconnect()
		end)
		self._watch = nil
		self._namecallHooked = false
		return
	end
	if not self._namecallHooked or not self._originalNamecall then
		return
	end
	self._namecallHooked = false
	local original = self._originalNamecall
	self._originalNamecall = nil
	pcall(function()
		hookmetamethod(game, "__namecall", original)
	end)
end

-- ---------------------------------------------------------------------------
-- Detección de mobs
-- ---------------------------------------------------------------------------

function Hits:_getCharacter(): Model?
	local player = self._player
	if not player then
		return nil
	end
	return player.Character
end

function Hits:_getRoot(character: Model?): BasePart?
	if not character then
		return nil
	end
	return character:FindFirstChild("HumanoidRootPart")
		or character:FindFirstChild("UpperTorso")
		or character:FindFirstChild("Torso")
		or character.PrimaryPart
end

-- Recolecta Models con Humanoid dentro de workspace (hasta 3 niveles de carpetas).
local function collectMobs(container: Instance, depth: number, out: { Model })
	for _, child in ipairs(container:GetChildren()) do
		if child:IsA("Model") then
			if child:FindFirstChildOfClass("Humanoid") then
				table.insert(out, child)
			elseif depth < 2 then
				collectMobs(child, depth + 1, out)
			end
		elseif child:IsA("Folder") and depth < 2 then
			collectMobs(child, depth + 1, out)
		end
	end
end

function Hits:_findNearestMob(character: Model, position: Vector3): (Model?, Humanoid?)
	local models = {}
	local container = self._mobContainer
	if type(self._getMobContainer) == "function" then
		local ok, result = pcall(self._getMobContainer)
		container = if ok then result else nil
	elseif not container or not container.Parent then
		container = workspace:FindFirstChild("Enemies")
	end
	if not container then
		return nil, nil
	end
	collectMobs(container, 0, models)

	local bestModel = nil
	local bestHumanoid = nil
	local bestDistance = math.huge

	for _, model in ipairs(models) do
		if model ~= character and not Players:GetPlayerFromCharacter(model) then
			local humanoid = model:FindFirstChildOfClass("Humanoid")
			if humanoid and humanoid.Health > 0 then
				local mobRoot = self:_getRoot(model)
				if mobRoot then
					local distance = (mobRoot.Position - position).Magnitude
					if distance <= self._range and distance < bestDistance then
						bestModel = model
						bestHumanoid = humanoid
						bestDistance = distance
					end
				end
			end
		end
	end

	return bestModel, bestHumanoid
end

-- ---------------------------------------------------------------------------
-- Ataque
-- ---------------------------------------------------------------------------

function Hits:_getEquippedTool(character: Model): Tool?
	return character:FindFirstChildOfClass("Tool")
end

function Hits:_equipTool(character: Model, humanoid: Humanoid): Tool?
	local backpack = self._player and self._player:FindFirstChildOfClass("Backpack")
	if not backpack then
		return nil
	end
	local tool = backpack:FindFirstChildOfClass("Tool")
	if not tool then
		return nil
	end
	pcall(function()
		humanoid:EquipTool(tool)
	end)
	if tool.Parent == character then
		return tool
	end
	return nil
end

-- Devuelve una parte del mob objetivo para RegisterHit.
function Hits:_getHitPart(mob: Model): BasePart?
	for _, name in ipairs(MOB_PARTS) do
		local part = mob:FindFirstChild(name, true)
		if part and part:IsA("BasePart") then
			return part
		end
	end
	for _, item in ipairs(mob:GetDescendants()) do
		if item:IsA("BasePart") then
			return item
		end
	end
	return self:_getRoot(mob)
end

function Hits:_log(message: string)
	if self._logger and type(self._logger.Note) == "function" then
		pcall(function()
			self._logger:Note("[hits] " .. message)
		end)
	end
	local now = os.clock()
	if now - self._lastLog < 2 then
		return
	end
	self._lastLog = now
	print("[Redzure/hits] " .. message)
end

-- Simula un clic izquierdo del mouse en la posición del mob en pantalla.
function Hits:_clickAt(mobRoot: BasePart)
	local camera = workspace.CurrentCamera
	if not camera then
		return
	end
	local screenPos = camera:WorldToViewportPoint(mobRoot.Position)
	if screenPos.Z <= 0 then
		return
	end
	pcall(function()
		local vim = game:GetService("VirtualInputManager")
		vim:SendMouseMoveEvent(screenPos.X, screenPos.Y, camera)
		vim:SendMouseButtonEvent(screenPos.X, screenPos.Y, 1, true, game, 1)
		vim:SendMouseButtonEvent(screenPos.X, screenPos.Y, 1, false, game, 1)
	end)
end

-- Tiempo entre RegisterAttack y RegisterHit, igual que el cliente real.
local HIT_DELAY = 0.14

-- Un ciclo de ataque. Devuelve cuantos segundos esperar antes del siguiente.
function Hits:_tick(): number
	local character = self:_getCharacter()
	if not character then
		self:_log("sin personaje")
		return 0.15
	end
	local root = self:_getRoot(character)
	if not root then
		self:_log("personaje sin HumanoidRootPart")
		return 0.15
	end

	if not self:_resolveRemotes() then
		self:_log("no encontre RE/RegisterAttack y RE/RegisterHit")
		return 0.15
	end

	local mob, humanoid = self:_findNearestMob(character, root.Position)
	if self._targetProvider then
		local ok, target = pcall(self._targetProvider)
		if ok and target and target.Parent then
			local targetHumanoid = target:FindFirstChildOfClass("Humanoid")
			if targetHumanoid and targetHumanoid.Health > 0 then
				mob, humanoid = target, targetHumanoid
			end
		end
	end
	if not mob or not humanoid then
		self:_log(string.format("sin mobs en rango (%d studs)", math.floor(self._range + 0.5)))
		return 0.15
	end
	if self._destroyed or not self._enabled then
		return 0
	end

	-- Mira al mob en horizontal para que los golpes direccionales acierten.
	local mobRoot = self:_getRoot(mob)
	if mobRoot then
		local from = root.Position
		local target = mobRoot.Position
		local look = Vector3.new(target.X, from.Y, target.Z)
		if (look - from).Magnitude > 0.05 then
			pcall(function()
				root.CFrame = CFrame.lookAt(from, look)
			end)
		end
	end

	local session = self._session
	if not session then
		session = self:_computeSession()
		if session then
			self._session = session
		end
	end

	if not session then
		-- Sin sesion todavia: provoca un golpe real (clic) que sera capturado.
		local ownHumanoid = character:FindFirstChildOfClass("Humanoid")
		local tool = self:_getEquippedTool(character)
		if not tool and ownHumanoid then
			tool = self:_equipTool(character, ownHumanoid)
		end
		if tool then
			pcall(function()
				tool:Activate()
			end)
		end
		if mobRoot then
			self:_clickAt(mobRoot)
		end
		self:_log("sesion no disponible aun: golpea una vez al aire para capturarla")
		-- El juego solo acepta un ataque nuevo cada ~0.4 s.
		return math.max(self._delay, 0.4)
	end

	self._stepIndex = (self._stepIndex % #ATTACK_STEPS) + 1
	local attack = ATTACK_STEPS[self._stepIndex]
	if not self:_getHitPart(mob) then
		self:_log("no encontre una parte del mob para RegisterHit")
		return 0.2
	end

	-- El ritmo nunca baja del cooldown del combo del cliente. Un delay menor
	-- solo generaba RegisterAttack repetidos que el servidor descartaba.
	local interval = math.max(self._delay, attack.cooldown)
	local hitWait = math.min(HIT_DELAY, interval * 0.5)
	local cooldownArg = interval

	local okAttack, errAttack = pcall(function()
		self._registerAttack:FireServer(cooldownArg, attack.step)
	end)
	if not okAttack then
		self:_log("RegisterAttack fallo: " .. tostring(errAttack))
		return 0.2
	end

	-- El cliente real envia RegisterHit un momento despues del ataque.
	task.wait(hitWait)
	if self._destroyed or not self._enabled then
		return 0
	end

	-- Vuelve a comprobar que siga habiendo un mob en rango antes de golpear.
	local stillMob = mob
	local stillHumanoid = humanoid
	if mob.Parent == nil or humanoid.Health <= 0 then
		stillMob, stillHumanoid = self:_findNearestMob(character, root.Position)
	end
	if not stillMob or not stillHumanoid or stillHumanoid.Health <= 0 then
		return interval - hitWait
	end
	local hitPart = self:_getHitPart(stillMob)
	if not hitPart then
		self:_log("no encontre una parte del mob para RegisterHit")
		return interval - hitWait
	end

	if os.clock() - self._lastHitLog >= 1 then
		self._lastHitLog = os.clock()
		self:_log(string.format("golpeando a %s (paso %d, parte %s)", stillMob.Name, attack.step, hitPart.Name))
	end
	local okHit, errHit = pcall(function()
		self._registerHit:FireServer(hitPart, { { stillMob, hitPart } }, nil, session)
	end)
	if not okHit then
		self:_log("RegisterHit fallo: " .. tostring(errHit))
	end

	return math.max(interval - hitWait, 0)
end

return Hits
