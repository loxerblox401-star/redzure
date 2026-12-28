--[[
	Redzure — modules/movement.luau

	Noclip (RunService.Stepped) y velocidad fija del Humanoid.

	Ciclo de vida (AGENTS.md):
		Init(deps)             Observa CharacterAdded y enlaza el Humanoid actual.
		Toggle(state)          Activa/desactiva el noclip (nil = invertir estado).
		Destroy()              Restaura CanCollide y WalkSpeed (16) y desconecta todo.

	Métodos públicos:
		SetWalkSpeed(speed)    Fija la velocidad (rango 100..500) y la mantiene fija.
		SetJumpPower(power)    Fija el salto (rango 50..500; 50 = valor normal del juego).
		SetLocked(locked)      Bloqueo temporal (viaje): velocidad 0 y no la pisa.
		Al entrar al juego la velocidad queda en su valor por defecto (16).
]]

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local MIN_SPEED = 100
local MAX_SPEED = 500
local DEFAULT_SPEED = 16
local MIN_JUMP = 50
local MAX_JUMP = 500
local DEFAULT_JUMP = 50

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
	self._characterChildConnection = nil
	self._characterDescendantConnection = nil
	self._boundCharacter = nil
	self._collisionStates = {}
	self._humanoid = nil
	self._targetSpeed = DEFAULT_SPEED
	self._jumpPower = DEFAULT_JUMP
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
		self:_watchCharacterParts()
		self:_setCollision(false)
	else
		disconnect(self._steppedConnection)
		self._steppedConnection = nil
		disconnect(self._characterDescendantConnection)
		self._characterDescendantConnection = nil
		self:_restoreCollision()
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
	self._jumpPower = DEFAULT_JUMP
	if self._humanoid then
		self._humanoid.WalkSpeed = DEFAULT_SPEED
	end
	disconnect(self._humanoidConnection)
	self._humanoidConnection = nil
	self._humanoid = nil

	disconnect(self._characterChildConnection)
	self._characterChildConnection = nil
	disconnect(self._characterDescendantConnection)
	self._characterDescendantConnection = nil
	self:_restoreCollision()
	self._boundCharacter = nil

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

-- Fija el salto (50..500). 50 es el salto normal del juego.
function Movement:SetJumpPower(power: number): number
	if self._destroyed then
		return self._jumpPower
	end
	if type(power) ~= "number" or power ~= power then
		return self._jumpPower
	end
	self._jumpPower = math.clamp(math.floor(power + 0.5), MIN_JUMP, MAX_JUMP)

	if not self._humanoid or not self._humanoid.Parent then
		self:_bindCharacter(self:_getCharacter())
	end
	if self._humanoid then
		pcall(function()
			self._humanoid.UseJumpPower = true
			self._humanoid.JumpPower = self._jumpPower
		end)
	end
	return self._jumpPower
end

function Movement:GetJumpPower(): number
	return self._jumpPower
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
	if self._boundCharacter ~= character then
		disconnect(self._characterChildConnection)
		self._characterChildConnection = nil
		disconnect(self._characterDescendantConnection)
		self._characterDescendantConnection = nil
		self:_restoreCollision()
		self._boundCharacter = character
	end
	if self._noclip then
		self:_watchCharacterParts()
	end

	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if humanoid then
		disconnect(self._characterChildConnection)
		self._characterChildConnection = nil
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
		if self._jumpPower ~= DEFAULT_JUMP then
			pcall(function()
				humanoid.UseJumpPower = true
				humanoid.JumpPower = self._jumpPower
			end)
		end
	elseif not self._characterChildConnection then
		self._characterChildConnection = character.ChildAdded:Connect(function(child)
			if child:IsA("Humanoid") and not self._destroyed and self:_getCharacter() == character then
				self:_bindCharacter(character)
			end
		end)
	end

	if self._noclip then
		self:_setCollision(false)
	end
end

function Movement:_watchCharacterParts()
	if self._characterDescendantConnection then
		return
	end
	local character = self:_getCharacter()
	if not character then
		return
	end
	self._boundCharacter = character
	self._characterDescendantConnection = character.DescendantAdded:Connect(function(descendant)
		if self._destroyed or not self._noclip or not descendant:IsA("BasePart") then
			return
		end
		if self._collisionStates[descendant] == nil then
			self._collisionStates[descendant] = descendant.CanCollide
		end
		descendant.CanCollide = false
	end)
end

function Movement:_restoreCollision()
	for part, canCollide in pairs(self._collisionStates) do
		if part and part.Parent then
			pcall(function()
				part.CanCollide = canCollide
			end)
		end
	end
	table.clear(self._collisionStates)
end

function Movement:_unbindHumanoid()
	disconnect(self._humanoidConnection)
	self._humanoidConnection = nil
	self._humanoid = nil
end

-- Guarda el estado original de cada parte antes de desactivar sus colisiones.
function Movement:_setCollision(canCollide: boolean)
	local character = self:_getCharacter()
	if not character then
		return
	end

	for _, descendant in ipairs(character:GetDescendants()) do
		if descendant:IsA("BasePart") then
			if canCollide then
				local original = self._collisionStates[descendant]
				if original ~= nil then
					descendant.CanCollide = original
				end
			elseif self._collisionStates[descendant] == nil then
				self._collisionStates[descendant] = descendant.CanCollide
				if descendant.CanCollide then
					descendant.CanCollide = false
				end
			elseif descendant.CanCollide then
				descendant.CanCollide = false
			end
		end
	end
	if canCollide then
		table.clear(self._collisionStates)
	end
end

return Movement
