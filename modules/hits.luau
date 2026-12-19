--[[
	Redzure — modules/hits.luau

	"Hit near mobs": golpea automaticamente al mob mas cercano dentro del rango.
	En cada ciclo (separado por un delay minimo) el personaje mira al mob y
	activa la herramienta equipada. Si no hay herramienta equipada, intenta
	equipar la primera que encuentre en la mochila.

	Un "mob" es cualquier Model de workspace con Humanoid vivo que no sea un
	personaje de jugador.

	Ciclo de vida (AGENTS.md):
		Init(deps)      deps.player es opcional.
		Toggle(state)   Activa/desactiva (nil = invertir).
		Destroy()       Detiene el bucle y libera referencias.

	Métodos públicos:
		SetRange(studs)   Rango de busqueda en studs (5..100).
		SetDelay(seg)     Delay minimo entre golpes en segundos (0.05..2).
]]

local Players = game:GetService("Players")

local MIN_RANGE = 5
local MAX_RANGE = 100
local DEFAULT_RANGE = 25

local MIN_DELAY = 0.05
local MAX_DELAY = 2
local DEFAULT_DELAY = 0.1

local Hits = {}
Hits.__index = Hits

-- ---------------------------------------------------------------------------
-- Ciclo de vida
-- ---------------------------------------------------------------------------

function Hits.Init(deps: any)
	local self = setmetatable({}, Hits)
	deps = deps or {}

	self._player = deps.player or Players.LocalPlayer
	self._enabled = false
	self._range = DEFAULT_RANGE
	self._delay = DEFAULT_DELAY
	self._destroyed = false
	self._thread = nil
	self._lastLog = 0

	return self
end

-- Imprime como máximo un mensaje cada 2 segundos para no llenar la consola.
function Hits:_log(message: string)
	local now = os.clock()
	if now - self._lastLog < 2 then
		return
	end
	self._lastLog = now
	print("[Redzure/hits] " .. message)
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
		self._thread = task.spawn(function()
			while not self._destroyed and self._enabled do
				local ok, err = pcall(function()
					self:_tick()
				end)
				if not ok then
					warn("[Redzure/hits] " .. tostring(err))
				end
				task.wait(self._delay)
			end
			self._thread = nil
		end)
	else
		self._thread = nil
	end
end

function Hits:Destroy()
	if self._destroyed then
		return
	end
	self._destroyed = true
	self._enabled = false
	self._thread = nil
	self._player = nil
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

-- ---------------------------------------------------------------------------
-- Internos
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

-- Recolecta Models con Humanoid dentro de workspace (hasta 3 niveles).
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
	collectMobs(workspace, 0, models)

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

-- Simula un clic izquierdo del mouse en la posición del mob en pantalla.
-- Sirve para juegos que escuchan MouseButton1 o usan mouse.Hit, no solo tools.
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

function Hits:_tick()
	local character = self:_getCharacter()
	if not character then
		self:_log("sin personaje")
		return
	end
	local root = self:_getRoot(character)
	if not root then
		self:_log("personaje sin HumanoidRootPart")
		return
	end

	local mob, humanoid = self:_findNearestMob(character, root.Position)
	if not mob or not humanoid then
		self:_log(string.format("sin mobs en rango (%d studs)", math.floor(self._range + 0.5)))
		return
	end
	if self._destroyed or not self._enabled then
		return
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

	local ownHumanoid = character:FindFirstChildOfClass("Humanoid")
	local tool = self:_getEquippedTool(character)
	if not tool and ownHumanoid then
		tool = self:_equipTool(character, ownHumanoid)
	end

	if tool then
		self:_log(string.format("golpeando a %s con %s", mob.Name, tool.Name))
		pcall(function()
			tool:Activate()
		end)
	else
		self:_log(string.format("mob %s cerca, pero sin herramienta equipada", mob.Name))
	end

	if mobRoot then
		self:_clickAt(mobRoot)
	end
end

return Hits
