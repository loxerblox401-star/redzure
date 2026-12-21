--[[
	Redzure — modules/movement.luau

	Noclip (RunService.Stepped) y velocidad fija del Humanoid.

	Ciclo de vida (AGENTS.md):
		Init(deps)             Observa CharacterAdded y enlaza el Humanoid actual.
		Toggle(state)          Activa/desactiva el noclip (nil = invertir estado).
		Destroy()              Restaura CanCollide y WalkSpeed (16) y desconecta todo.

	Métodos públicos:
		SetWalkSpeed(speed)    Fija la velocidad (rango 100..500) y la mantiene fija.
		SetLocked(locked)      Bloqueo temporal (viaje): velocidad 0 y no la pisa.
		Al entrar al juego la velocidad queda en su valor por defecto (16).
]]

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local MIN_SPEED = 100
local MAX_SPEED = 500
local DEFAULT_SPEED = 16

-- Partes principales que se restauran al desactivar el noclip o destruir el módulo.
local MAIN_PART_NAMES = {
	HumanoidRootPart = true,
	Torso = true,
	UpperTorso = true,
	LowerTorso = true,
	Head = true,
}

local Movement = {}
Movement.__index = Movement

local function disconnect(connection: any)
	if connection then
		pcall(function()
			connection:Disconnect()
		end)
	end
end

-- ---------------------------------------------------------------------------
-- Ciclo de vida
-- ---------------------------------------------------------------------------

function Movement.Init(deps: any)
	local self = setmetatable({}, Movement)
	deps = deps or {}

	self._player = deps.player or Players.LocalPlayer
	self._connections = {}
	self._steppedConnection = nil
	self._humanoidConnection = nil
	self._humanoid = nil
	self._targetSpeed = DEFAULT_SPEED
	self._locked = false
	self._noclip = false
	self._destroyed = false

	if self._player then
		table.insert(self._connections, self._player.CharacterAdded:Connect(function(character)
			if not self._destroyed then
				self:_bindCharacter(character)
			end
		end))
		self:_bindCharacter(self._player.Character)
	end

	return self
end

-- state == nil invierte el estado actual.
function Movement:Toggle(state: any)
	if self._destroyed then
		return
	end

	local enabled
	if state == nil then
		enabled = not self._noclip
	else
		enabled = state == true
	end

	self._noclip = enabled

	if enabled then
		if not self._steppedConnection then
			self._steppedConnection = RunService.Stepped:Connect(function()
				if self._destroyed or not self._noclip then
					return
				end
				self:_setCollision(false)
			end)
		end
		self:_setCollision(false)
	else
		disconnect(self._steppedConnection)
		self._steppedConnection = nil
		self:_setCollision(true)
	end
end

function Movement:Destroy()
	if self._destroyed then
		return
	end
	self._destroyed = true
	self._noclip = false
	self._locked = false

	disconnect(self._steppedConnection)
	self._steppedConnection = nil

	for _, connection in ipairs(self._connections) do
		disconnect(connection)
	end
	table.clear(self._connections)

	-- Restaura la velocidad a 16 (el objetivo primero evita que el handler la repita).
	self._targetSpeed = DEFAULT_SPEED
	if self._humanoid then
		self._humanoid.WalkSpeed = DEFAULT_SPEED
	end
	disconnect(self._humanoidConnection)
	self._humanoidConnection = nil
	self._humanoid = nil

	self:_setCollision(true)

	self._player = nil
end

-- ---------------------------------------------------------------------------
-- Velocidad
-- ---------------------------------------------------------------------------

-- Fija la velocidad en el rango 100..500 y la mantiene fija ante cambios externos.
-- El valor por defecto (16) se acepta solo para volver a la velocidad inicial.
function Movement:SetWalkSpeed(speed: number): number
	if self._destroyed then
		return self._targetSpeed
	end
	if type(speed) ~= "number" or speed ~= speed then
		return self._targetSpeed
	end

	local clamped
	if math.floor(speed + 0.5) <= DEFAULT_SPEED then
		clamped = DEFAULT_SPEED
	else
		clamped = math.clamp(math.floor(speed + 0.5), MIN_SPEED, MAX_SPEED)
	end
	self._targetSpeed = clamped

	if not self._humanoid or not self._humanoid.Parent then
		self:_bindCharacter(self:_getCharacter())
	end

	if self._humanoid and not self._locked then
		self._humanoid.WalkSpeed = clamped
	end

	return clamped
end

-- Bloqueo temporal (lo usa travel): deja la velocidad en 0 y evita que el
-- listener de WalkSpeed la vuelva a subir. Al desbloquear restaura el objetivo.
function Movement:SetLocked(locked: boolean)
	if self._destroyed then
		return
	end
	locked = locked == true
	if locked == self._locked then
		return
	end
	self._locked = locked

	if not self._humanoid or not self._humanoid.Parent then
		self:_bindCharacter(self:_getCharacter())
	end
	if self._humanoid then
		self._humanoid.WalkSpeed = if locked then 0 else self._targetSpeed
	end
end

function Movement:IsLocked(): boolean
	return self._locked
end

-- ---------------------------------------------------------------------------
-- Internos
-- ---------------------------------------------------------------------------

function Movement:_getCharacter(): Model?
	local player = self._player
	if not player then
		return nil
	end
	return player.Character
end

function Movement:_bindCharacter(character: Model?)
	self:_unbindHumanoid()
	if self._destroyed or not character then
		return
	end

	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if humanoid then
		self._humanoid = humanoid
					self._humanoidConnection = humanoid:GetPropertyChangedSignal("WalkSpeed"):Connect(function()
			if self._destroyed or self._locked then
				return
			end
			if humanoid.WalkSpeed ~= self._targetSpeed then
				humanoid.WalkSpeed = self._targetSpeed
			end
		end)
		humanoid.WalkSpeed = if self._locked then 0 else self._targetSpeed
	end

	if self._noclip then
		self:_setCollision(false)
	end
end

function Movement:_unbindHumanoid()
	disconnect(self._humanoidConnection)
	self._humanoidConnection = nil
	self._humanoid = nil
end

-- canCollide = false: todas las BasePart del personaje.
-- canCollide = true: solo las partes principales (MAIN_PART_NAMES).
function Movement:_setCollision(canCollide: boolean)
	local character = self:_getCharacter()
	if not character then
		return
	end

	for _, descendant in ipairs(character:GetDescendants()) do
		if descendant:IsA("BasePart") then
			if canCollide then
				if MAIN_PART_NAMES[descendant.Name] then
					descendant.CanCollide = true
				end
			elseif descendant.CanCollide then
				descendant.CanCollide = false
			end
		end
	end
end

return Movement
