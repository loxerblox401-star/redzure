--[[
	Redzure — modules/fruits.luau

	Auto recoger frutas, basado en como lo hace Night Hub / Blox Fruits:
	las frutas del suelo son Tools dentro de workspace (con Handle o PrimaryPart).
	El modulo se teletransporta a la fruta, dispara firetouchinterest (touch 0 y 1)
	y vuelve a la posicion donde estaba el personaje.

	Si el ejecutor no tiene firetouchinterest, mueve el Handle al personaje
	como respaldo (bring).

	Ciclo de vida (AGENTS.md):
		Init(deps)        deps.player, deps.logger (opcional), deps.getFruitContainer (opcional).
		Toggle(state)     Activa/desactiva (nil = invertir).
		Destroy()         Detiene el bucle y libera referencias.

	Metodos publicos:
		SetMaxDistance(studs)   Radio de busqueda (100..100000, por defecto 100000).
		GetMaxDistance()
		SetStatusListener(fn)
		IsRunning()
		GetCollected()
]]

local Players = game:GetService("Players")

local DEFAULT_MAX_DISTANCE = 100000
local MIN_DISTANCE = 100
local SCAN_INTERVAL = 0.4
local TOUCH_SETTLE = 0.12

local Fruits = {}
Fruits.__index = Fruits

function Fruits.Init(deps: any)
	local self = setmetatable({}, Fruits)
	deps = deps or {}

	self._player = deps.player or Players.LocalPlayer
	self._logger = deps.logger
	self._getFruitContainer = deps.getFruitContainer
	self._enabled = false
	self._destroyed = false
	self._thread = nil
	self._maxDistance = DEFAULT_MAX_DISTANCE
	self._statusListener = nil
	self._lastStatus = nil
	self._collected = 0
	self._busy = false

	return self
end

function Fruits:Toggle(state: any)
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
		self:_setStatus("buscando frutas")
		self._thread = task.spawn(function()
			while not self._destroyed and self._enabled do
				local ok, err = pcall(function()
					self:_scan()
				end)
				if not ok then
					self:_log("error: " .. tostring(err))
				end
				task.wait(SCAN_INTERVAL)
			end
			self._thread = nil
		end)
	else
		self._thread = nil
		self:_setStatus("auto frutas desactivado")
	end
end

function Fruits:Destroy()
	if self._destroyed then
		return
	end
	self._destroyed = true
	self._enabled = false
	self._thread = nil
	self._player = nil
	self._logger = nil
	self._getFruitContainer = nil
end

function Fruits:SetMaxDistance(distance: number): number
	if type(distance) ~= "number" or distance ~= distance then
		return self._maxDistance
	end
	self._maxDistance = math.clamp(math.floor(distance + 0.5), MIN_DISTANCE, 100000)
	return self._maxDistance
end

function Fruits:GetMaxDistance(): number
	return self._maxDistance
end

function Fruits:IsRunning(): boolean
	return self._enabled
end

function Fruits:GetCollected(): number
	return self._collected
end

function Fruits:SetStatusListener(fn: any)
	if type(fn) == "function" then
		self._statusListener = fn
	end
end

-- ---------------------------------------------------------------------------
-- Internos
-- ---------------------------------------------------------------------------

function Fruits:_setStatus(text: string)
	if text == self._lastStatus then
		return
	end
	self._lastStatus = text
	if type(self._statusListener) == "function" then
		pcall(self._statusListener, text)
	end
	if self._logger and type(self._logger.Note) == "function" then
		pcall(function()
			self._logger:Note("[fruits] " .. text)
		end)
	end
end

function Fruits:_log(message: string)
	if self._logger and type(self._logger.Note) == "function" then
		pcall(function()
			self._logger:Note("[fruits] " .. message)
		end)
	end
	print("[Redzure/fruits] " .. message)
end

function Fruits:_getCharacter(): Model?
	local player = self._player
	if not player then
		return nil
	end
	return player.Character
end

function Fruits:_getRoot(character: Model?): BasePart?
	if not character then
		return nil
	end
	return character:FindFirstChild("HumanoidRootPart")
		or character:FindFirstChild("UpperTorso")
		or character:FindFirstChild("Torso")
end

-- Una fruta del suelo es un Tool con un hijo "Fruit" o con "fruit" en el nombre.
local function isFruitTool(instance: Instance): boolean
	if not instance:IsA("Tool") then
		return false
	end
	if instance:FindFirstChild("Fruit") then
		return true
	end
	return string.find(string.lower(instance.Name), "fruit") ~= nil
end

-- Una fruta equipada por otro jugador cuelga de su personaje (con Humanoid):
-- no se puede recoger y no debe entrar en la busqueda.
local function isHeldByPlayer(tool: Instance): boolean
	local parent = tool.Parent
	if not parent then
		return false
	end
	if parent:FindFirstChildOfClass("Humanoid") then
		return true
	end
	return Players:GetPlayerFromCharacter(parent) ~= nil
end

local function getHandle(tool: Instance): BasePart?
	local handle = tool:FindFirstChild("Handle")
	if handle and handle:IsA("BasePart") then
		return handle
	end
	if tool.PrimaryPart then
		return tool.PrimaryPart
	end
	return nil
end

function Fruits:_findNearest(character: Model, position: Vector3): (Instance?, BasePart?)
	local container = nil
	if type(self._getFruitContainer) == "function" then
		local ok, result = pcall(self._getFruitContainer)
		container = if ok then result else nil
	end
	if not container then
		container = workspace
	end

	local bestTool = nil
	local bestHandle = nil
	local bestDistance = math.huge

	for _, child in ipairs(container:GetChildren()) do
		if isFruitTool(child) and child.Parent ~= character and not isHeldByPlayer(child) then
			local handle = getHandle(child)
			if handle then
				local distance = (handle.Position - position).Magnitude
				if distance <= self._maxDistance and distance < bestDistance then
					bestTool = child
					bestHandle = handle
					bestDistance = distance
				end
			end
		end
	end

	return bestTool, bestHandle
end

function Fruits:_touch(root: BasePart, handle: BasePart)
	if type(firetouchinterest) == "function" then
		pcall(firetouchinterest, root, handle, 0)
		pcall(firetouchinterest, root, handle, 1)
	else
		-- Respaldo sin firetouchinterest: acerca la fruta al personaje.
		pcall(function()
			handle.CFrame = root.CFrame * CFrame.new(0, 0, -3)
		end)
	end
end

function Fruits:_collect(tool: Instance, handle: BasePart): boolean
	local character = self:_getCharacter()
	if not character then
		return false
	end
	local root = self:_getRoot(character)
	if not root then
		return false
	end

	local savedCFrame = root.CFrame
	local savedAnchored = root.Anchored

	pcall(function()
		root.Anchored = true
		root.CFrame = CFrame.new(handle.Position + Vector3.new(0, 3, 0))
	end)
	task.wait(0.05)

	self:_touch(root, handle)
	task.wait(TOUCH_SETTLE)

	-- Segundo intento si el servidor tardo en registrar el toque.
	if handle.Parent then
		self:_touch(root, handle)
		task.wait(0.2)
	end

	local collected = handle.Parent == nil or tool.Parent == nil

	-- Vuelve a donde estaba el personaje (si no murio ni cambio de mapa).
	if root.Parent then
		pcall(function()
			root.CFrame = savedCFrame
			root.Anchored = savedAnchored == true
		end)
	end

	return collected
end

function Fruits:_scan()
	if self._busy or self._destroyed or not self._enabled then
		return
	end
	local character = self:_getCharacter()
	if not character then
		self:_setStatus("sin personaje")
		return
	end
	local root = self:_getRoot(character)
	if not root then
		self:_setStatus("personaje sin root")
		return
	end

	local tool, handle = self:_findNearest(character, root.Position)
	if not tool or not handle then
		self:_setStatus("sin frutas en el mapa")
		return
	end

	self._busy = true
	self:_setStatus("recogiendo " .. tool.Name)
	local ok, collected = pcall(function()
		return self:_collect(tool, handle)
	end)
	self._busy = false

	if ok and collected then
		self._collected += 1
		self:_log("fruta recogida: " .. tool.Name .. " (total " .. tostring(self._collected) .. ")")
		self:_setStatus("recogida " .. tool.Name)
	elseif ok then
		self:_setStatus("no se pudo recoger " .. tool.Name)
	else
		self:_log("fallo al recoger: " .. tostring(collected))
	end
end

return Fruits
