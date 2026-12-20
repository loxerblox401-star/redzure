--[[
	Redzure — modules/logger.luau

	Recolector de datos para analizar como funciona un juego. Mientras se graba
	guarda lineas con tiempo en milisegundos desde el inicio:

		key          teclas (down/up)
		mouse        clics del mouse (down/up)
		char         aparicion del personaje
		state        cambios de estado del Humanoid (Running, Jumping, Climbing...)
		jump         inicio/fin de salto
		tool         herramienta equipada, desequipada y activated
		remote-in    eventos que el servidor envia al cliente (OnClientEvent)
		remote-out   eventos que el cliente envia al servidor (requiere hookmetamethod)
		pos          muestra de posicion cada 0.2 s
		info         inicio y fin del registro

	Ciclo de vida (AGENTS.md):
		Init(deps)   deps.player es opcional.
		Start()      Empieza a grabar y limpia el registro anterior.
		Stop()       Deja de grabar y desconecta todo (incluido el hook).
		Destroy()    Stop() y libera referencias.

	Métodos públicos:
		IsRecording()  Está grabando?
		GetLog()       Texto completo del registro.
		LineCount()    Cantidad de lineas.
]]

local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")

local MAX_LINES = 20000

-- Remotos que no aportan nada (spam de efectos y de UI). Se ignoran.
local SKIP_REMOTE_OUT = {
	getprofilebackgroundlist = true,
	delayedrequestfunction = true,
	["re/inputtelemetry"] = true,
	["re/registerhit"] = true,
	onanalyticsupdate = true,
	["re/onanalyticsactivity"] = true,
	getiscomingsoon = true,
	getsetting = true,
	xisd = true,
}

local SKIP_REMOTE_IN = {
	fx = true,
	combo = true,
	seginthit = true,
	["segmenthit"] = true,
	["re/cancelequipanim"] = true,
	["re/playattackstarteffect"] = true,
	["re/visualequipped"] = true,
	["re/visualunequipped"] = true,
	["re/onitemreplicationservicerefreshed"] = true,
	["fortbuilderalliesreplication"] = true,
	timesyncevent = true,
	requeststreamaroundasync = true,
	bodymover = true,
	charactertransparency = true,
}

local IN_DEDUPE_TIME = 1.0
local POS_IDLE_TIME = 3.0
local POS_MIN_MOVE = 15

local Logger = {}
Logger.__index = Logger

-- ---------------------------------------------------------------------------
-- Serialización corta de argumentos
-- ---------------------------------------------------------------------------

local function fmtValue(value: any, depth: number): string
	local kind = typeof(value)
	if kind == "nil" then
		return "nil"
	elseif kind == "boolean" or kind == "number" then
		return tostring(value)
	elseif kind == "string" then
		local text = value
		if #text > 80 then
			text = string.sub(text, 1, 80) .. "..."
		end
		return string.format("%q", text)
	elseif kind == "Instance" then
		return value.ClassName .. "(" .. value.Name .. ")"
	elseif kind == "Vector3" then
		return string.format("Vec3(%.1f,%.1f,%.1f)", value.X, value.Y, value.Z)
	elseif kind == "CFrame" then
		return string.format("CFrame(%.1f,%.1f,%.1f)", value.X, value.Y, value.Z)
	elseif kind == "EnumItem" then
		return tostring(value)
	elseif kind == "table" then
		if depth > 1 then
			return "{...}"
		end
		local parts = {}
		local count = 0
		for key, item in pairs(value) do
			count += 1
			if count > 6 then
				table.insert(parts, "...")
				break
			end
			if type(key) == "number" then
				table.insert(parts, fmtValue(item, depth + 1))
			else
				table.insert(parts, tostring(key) .. "=" .. fmtValue(item, depth + 1))
			end
		end
		return "{" .. table.concat(parts, ",") .. "}"
	end
	return kind
end

local function formatArgs(...: any): string
	local count = select("#", ...)
	local parts = {}
	for index = 1, count do
		if index > 6 then
			table.insert(parts, "...")
			break
		end
		table.insert(parts, fmtValue(select(index, ...), 0))
	end
	return "(" .. table.concat(parts, ", ") .. ")"
end

-- ---------------------------------------------------------------------------
-- Ciclo de vida
-- ---------------------------------------------------------------------------

function Logger.Init(deps: any)
	local self = setmetatable({}, Logger)
	deps = deps or {}

	self._player = deps.player or Players.LocalPlayer
	self._netwatch = deps.netwatch
	self._netwatchWatch = nil
	self._recording = false
	self._destroyed = false
	self._lines = {}
	self._truncated = false
	self._t0 = 0
	self._connections = {}
	self._sampleThread = nil
	self._namecallHooked = false
	self._originalNamecall = nil

	-- Filtros: conteo de remotos enviados, dedupe y muestreo de posicion.
	self._outCounts = {}
	self._lastInKey = nil
	self._lastInAt = 0
	self._lastPos = nil
	self._lastState = nil
	self._lastTool = nil
	self._lastPosAt = 0

	return self
end

function Logger:Start()
	if self._destroyed or self._recording then
		return
	end

	self._recording = true
	self._lines = {}
	self._truncated = false
	self._t0 = os.clock()
	self._outCounts = {}
	self._lastInKey = nil
	self._lastInAt = 0
	self._lastPos = nil
	self._lastState = nil
	self._lastTool = nil
	self._lastPosAt = 0

	self:_append("info", "registro iniciado")
	self:_connectInput()
	self:_connectCharacter()
	self:_connectRemotes()
	self:_hookNamecall()

	self._sampleThread = task.spawn(function()
		while self._recording and not self._destroyed do
			local ok, err = pcall(function()
				self:_samplePosition()
			end)
			if not ok then
				warn("[Redzure/logger] " .. tostring(err))
			end
			task.wait(0.2)
		end
	end)

	print("[Redzure/logger] Registro iniciado. Haz tus acciones y pulsa TERMINAR.")
end

function Logger:Stop()
	if not self._recording then
		return
	end

	self:_appendSummary()
	self:_append("info", "registro terminado")
	self._recording = false

	for _, connection in ipairs(self._connections) do
		pcall(function()
			connection:Disconnect()
		end)
	end
	table.clear(self._connections)

	self._sampleThread = nil
	-- Con netwatch el hook compartido sigue activo; solo se desconecta el
	-- hook propio cuando el logger funciona sin netwatch.
	if not self._netwatch then
		self:_unhookNamecall()
	end

	print(string.format("[Redzure/logger] Registro terminado: %d lineas.", #self._lines))
end

function Logger:Destroy()
	if self._destroyed then
		return
	end
	if self._recording then
		self:Stop()
	end
	self._destroyed = true
	if self._netwatchWatch then
		pcall(function()
			self._netwatchWatch.Disconnect()
		end)
		self._netwatchWatch = nil
	end
	self._netwatch = nil
	self._player = nil
end

-- Resumen de remotos enviados (cuantas veces se llamo a cada uno).
function Logger:_appendSummary()
	local entries = {}
	for key, count in pairs(self._outCounts) do
		table.insert(entries, { key = key, count = count })
	end
	table.sort(entries, function(a, b)
		return a.count > b.count
	end)
	if #entries == 0 then
		return
	end
	self:_append("info", "resumen remotos enviados:")
	for index = 1, math.min(#entries, 20) do
		self:_append("info", string.format("  %dx %s", entries[index].count, entries[index].key))
	end
end

-- Registra un envio al servidor si no es spam.
function Logger:_noteOut(method: string, name: any, argsText: string)
	local lower = string.lower(tostring(name or ""))
	if SKIP_REMOTE_OUT[lower] then
		return
	end
	local key = method .. " " .. tostring(name)
	self._outCounts[key] = (self._outCounts[key] or 0) + 1
	self:_append("remote-out", key .. " " .. argsText)
end

-- Agrega una linea informativa al registro (si se esta grabando).
function Logger:Note(text: string)
	if self._destroyed or not self._recording then
		return
	end
	self:_append("info", tostring(text))
end

function Logger:IsRecording(): boolean
	return self._recording
end

function Logger:GetLog(): string
	return table.concat(self._lines, "\n")
end

function Logger:LineCount(): number
	return #self._lines
end

-- ---------------------------------------------------------------------------
-- Registro
-- ---------------------------------------------------------------------------

function Logger:_append(kind: string, text: string)
	if not self._recording then
		return
	end
	if #self._lines >= MAX_LINES then
		if not self._truncated then
			self._truncated = true
			table.insert(self._lines, "[...] limite de lineas alcanzado")
		end
		return
	end
	local elapsed = os.clock() - self._t0
	table.insert(self._lines, string.format("[%.3f] %s %s", elapsed, kind, text))
end

function Logger:_connect(signal: any, callback: (...any) -> ())
	local ok, connection = pcall(function()
		return signal:Connect(callback)
	end)
	if ok and connection then
		table.insert(self._connections, connection)
	end
end

-- Teclado y mouse ----------------------------------------------------------

function Logger:_connectInput()
	self:_connect(UserInputService.InputBegan, function(input)
		local kind = input.UserInputType
		if kind == Enum.UserInputType.Keyboard then
			self:_append("key", "down " .. input.KeyCode.Name)
		elseif kind == Enum.UserInputType.MouseButton1
			or kind == Enum.UserInputType.MouseButton2
			or kind == Enum.UserInputType.MouseButton3
		then
			self:_append(
				"mouse",
				string.format("down %s x=%.0f y=%.0f", kind.Name, input.Position.X, input.Position.Y)
			)
		end
	end)

	self:_connect(UserInputService.InputEnded, function(input)
		local kind = input.UserInputType
		if kind == Enum.UserInputType.Keyboard then
			self:_append("key", "up " .. input.KeyCode.Name)
		elseif kind == Enum.UserInputType.MouseButton1
			or kind == Enum.UserInputType.MouseButton2
			or kind == Enum.UserInputType.MouseButton3
		then
			self:_append("mouse", "up " .. kind.Name)
		end
	end)
end

-- Personaje, humanoid y herramientas ----------------------------------------

function Logger:_connectCharacter()
	local player = self._player
	if not player then
		return
	end

	self:_connect(player.CharacterAdded, function(character)
		self:_append("char", "CharacterAdded " .. character.Name)
		self:_bindCharacter(character)
	end)

	if player.Character then
		self:_bindCharacter(player.Character)
	end
end

function Logger:_bindTool(tool: Tool)
	self:_connect(tool.Activated, function()
		self:_append("tool", "Activated " .. tool.Name)
	end)
end

function Logger:_bindCharacter(character: Model)
	self:_connect(character.ChildAdded, function(child)
		if child:IsA("Tool") then
			self:_append("tool", "equipado " .. child.Name)
			self:_bindTool(child)
		end
	end)

	self:_connect(character.ChildRemoved, function(child)
		if child:IsA("Tool") and self._recording then
			self:_append("tool", "desequipado " .. child.Name)
		end
	end)

	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if humanoid then
		self:_connect(humanoid.StateChanged, function(oldState, newState)
			self:_append("state", oldState.Name .. " -> " .. newState.Name)
		end)
		self:_connect(humanoid.Jumping, function(active)
			self:_append("jump", if active then "inicio" else "fin")
		end)
	end

	for _, child in ipairs(character:GetChildren()) do
		if child:IsA("Tool") then
			self:_bindTool(child)
		end
	end
end

-- Remotos -------------------------------------------------------------------

function Logger:_connectRemotes()
	local roots = {
		game:GetService("ReplicatedStorage"),
		game:GetService("ReplicatedFirst"),
	}

	for _, root in ipairs(roots) do
		local ok, list = pcall(function()
			return root:GetDescendants()
		end)
		if ok then
			for _, item in ipairs(list) do
				if item:IsA("RemoteEvent") or item:IsA("UnreliableRemoteEvent") then
					local remote = item
					local lowerName = string.lower(tostring(remote.Name or ""))
					if not SKIP_REMOTE_IN[lowerName] then
						self:_connect(remote.OnClientEvent, function(...)
							local argsText = formatArgs(...)
							local key = remote.Name .. argsText
							local now = os.clock()
							if key == self._lastInKey and (now - self._lastInAt) < IN_DEDUPE_TIME then
								return
							end
							self._lastInKey = key
							self._lastInAt = now
							self:_append("remote-in", key)
						end)
					end
				end
			end
		end
	end
end

-- Hook de FireServer / InvokeServer. Si el ejecutor no lo permite, se omite.
function Logger:_hookNamecall()
	local logger = self

	-- 1) Hook compartido (netwatch): evita pisar el hook de otros modulos.
	if self._netwatch then
		self._netwatchWatch = self._netwatch:Watch(nil, function(remote, method, ...)
			if not logger._recording then
				return
			end
			local okName, name = pcall(function()
				return remote.Name
			end)
			local okArgs, argsText = pcall(formatArgs, ...)
			if okName and okArgs then
				logger:_noteOut(method, name, argsText)
			end
		end)
		if self._netwatchWatch then
			self:_append("info", "remotos de salida activos (FireServer/InvokeServer)")
		else
			self:_append("info", "no se pudo enganchar FireServer: netwatch no disponible")
		end
		return
	end

	-- 2) Respaldo: hook propio si el logger se usa sin netwatch.
	if type(hookmetamethod) ~= "function" or type(getnamecallmethod) ~= "function" then
		self:_append("info", "hookmetamethod no disponible: no se registran envios al servidor")
		return
	end
	local original
	local ok, result = pcall(function()
		original = hookmetamethod(game, "__namecall", function(target, ...)
			if logger._recording then
				local method = getnamecallmethod()
				if method == "FireServer" or method == "InvokeServer" then
					local okName, name = pcall(function()
						return target.Name
					end)
					local okArgs, argsText = pcall(formatArgs, ...)
					if okName and okArgs then
						logger:_noteOut(method, name, argsText)
					end
				end
			end
			return original(target, ...)
		end)
	end)

	if ok and type(original) == "function" then
		self._originalNamecall = original
		self._namecallHooked = true
		self:_append("info", "remotos de salida activos (FireServer/InvokeServer)")
	else
		self:_append("info", "no se pudo enganchar FireServer: " .. tostring(result))
	end
end

function Logger:_unhookNamecall()
	if not self._namecallHooked or not self._originalNamecall then
		return
	end
	self._namecallHooked = false
	pcall(function()
		hookmetamethod(game, "__namecall", self._originalNamecall)
	end)
	self._originalNamecall = nil
end

-- Muestreo de posicion ------------------------------------------------------

function Logger:_samplePosition()
	local player = self._player
	local character = player and player.Character
	if not character then
		return
	end
	local root = character:FindFirstChild("HumanoidRootPart")
	if not root then
		return
	end

	local humanoid = character:FindFirstChildOfClass("Humanoid")
	local position = root.Position
	local state = "?"
	local walkSpeed = 0
	if humanoid then
		local stateName = tostring(humanoid:GetState())
		state = string.match(stateName, "[%w]+$") or stateName
		walkSpeed = humanoid.WalkSpeed
	end

	local tool = character:FindFirstChildOfClass("Tool")
	local toolName = if tool then tool.Name else "-"

	-- Solo escribe pos cuando cambio algo importante o paso el tiempo.
	local now = os.clock()
	local moved = self._lastPos == nil or (position - self._lastPos).Magnitude >= POS_MIN_MOVE
	local changed = state ~= self._lastState or toolName ~= self._lastTool
	local idle = self._lastPosAt == 0 or (now - self._lastPosAt) >= POS_IDLE_TIME
	if not (moved or changed or idle) then
		return
	end
	self._lastPos = position
	self._lastState = state
	self._lastTool = toolName
	self._lastPosAt = now

	self:_append(
		"pos",
		string.format(
			"x=%.1f y=%.1f z=%.1f state=%s walkspeed=%.0f tool=%s",
			position.X,
			position.Y,
			position.Z,
			state,
			walkSpeed,
			toolName
		)
	)
end

return Logger
