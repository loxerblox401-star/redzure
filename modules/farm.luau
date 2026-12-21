--[[ 
	Redzure — modules/farm.luau

	Auto farm: se teletransporta al mob vivo mas cercano y lo farmea.
	Modos de arma: style / sword / gun (equipa la herramienta que corresponda).
	Opciones: auto bring fruit, auto farm castle, auto farm exp.

	Ciclo de vida (AGENTS.md):
		Init(deps)      deps.player, movement, hits, logger y getMobContainer opcionales.
		Toggle(state)   Activa/desactiva (nil = invertir).
		Destroy()       Detiene el bucle y libera referencias.

	Metodos publicos:
		SetWeaponMode(mode)   "style" | "sword" | "gun"
		SetBringFruit(bool)
		SetCastle(bool)
		SetExp(bool)
		SetStatusListener(fn)
		IsRunning()
]]

local Players = game:GetService("Players")

local FARM_RANGE = 2000
local CASTLE_RADIUS = 600
local FARM_HEIGHT = 25

-- Centro aproximado del castillo (Sea 3). Ajustable si hace falta.
local CASTLE_CENTER = Vector3.new(-5000, 50, -3000)

local Farm = {}
Farm.__index = Farm

local function disconnect(connection: any)
	if connection then
		pcall(function()
			connection:Disconnect()
		end)
	end
end

function Farm.Init(deps: any)
	local self = setmetatable({}, Farm)
	deps = deps or {}

	self._player = deps.player or Players.LocalPlayer
	self._mobContainer = deps.mobContainer
	self._getMobContainer = deps.getMobContainer
	self._movement = deps.movement
	self._hits = deps.hits
	self._logger = deps.logger
	self._enabled = false
	self._destroyed = false
	self._thread = nil
	self._statusListener = nil
	self._lastStatus = nil
	self._weaponMode = "style"
	self._bringFruit = false
	self._castleOnly = false
	self._expMode = false
	self._materials = false
	self._range = FARM_RANGE
	self._target = nil
	self._diagnosedTarget = nil
	self._targetHealthConnection = nil
	self._nextDiagnosticAt = 0
	self._anchoredRoot = nil
	self._wasAnchored = nil

	return self
end

function Farm:Toggle(state: any)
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
		if self._hits then
			self._hits:SetRange(100)
			if type(self._hits.SetTargetProvider) == "function" then
				self._hits:SetTargetProvider(function()
					local target = self._target
					if not target or not target.Parent then
						return nil
					end
					local targetHumanoid = target:FindFirstChildOfClass("Humanoid")
					if not targetHumanoid or targetHumanoid.Health <= 0 then
						return nil
					end
					return target
				end)
			end
			self._hits:Toggle(true)
		end
		self:_setStatus("auto farm activado")
		self._thread = task.spawn(function()
			while not self._destroyed and self._enabled do
				local waitTime = 0.2
				local ok, result = pcall(function()
					return self:_tick()
				end)
				if not ok then
					warn("[Redzure/farm] " .. tostring(result))
				elseif type(result) == "number" and result > 0 then
					waitTime = result
				end
				task.wait(math.max(waitTime, 0.05))
			end
			self._thread = nil
		end)
	else
		self._thread = nil
		self:_releaseAnchor()
		self._target = nil
		self:_setTarget(nil, nil)
		if self._hits and type(self._hits.SetTargetProvider) == "function" then
			self._hits:SetTargetProvider(nil)
		end
		if self._hits then
			self._hits:Toggle(false)
		end
		self:_setStatus("auto farm desactivado")
	end
end

function Farm:_releaseAnchor()
	local root = self._anchoredRoot
	local wasAnchored = self._wasAnchored
	self._anchoredRoot = nil
	self._wasAnchored = nil
	if root and root.Parent then
		pcall(function()
			root.Anchored = wasAnchored == true
		end)
	end
end

function Farm:_setTarget(mob: Model?, humanoid: Humanoid?)
	if mob == self._diagnosedTarget then
		return
	end
	if self._targetHealthConnection then
		self._targetHealthConnection:Disconnect()
		self._targetHealthConnection = nil
	end
	local previous = self._diagnosedTarget
	self._diagnosedTarget = mob
	if previous then
		self:_log("objetivo terminado/cambiado: " .. previous.Name)
	end
	if not mob or not humanoid then
		self:_log("sin objetivo; buscando enemigo cercano")
		return
	end
	self:_log(string.format("nuevo objetivo: %s (HP %.0f/%.0f)", mob.Name, humanoid.Health, humanoid.MaxHealth))
	self._targetHealthConnection = humanoid.HealthChanged:Connect(function(health)
		self:_log(string.format("objetivo %s HP %.0f/%.0f", mob.Name, health, humanoid.MaxHealth))
		if health <= 0 then
			self:_log("objetivo derrotado: " .. mob.Name)
		end
	end)
end

function Farm:Destroy()
	if self._destroyed then
		return
	end
	self._destroyed = true
	self._enabled = false
	self._thread = nil
	self:_releaseAnchor()
	self._target = nil
	self:_setTarget(nil, nil)
	if self._hits then
		if type(self._hits.SetTargetProvider) == "function" then
			self._hits:SetTargetProvider(nil)
		end
		self._hits:Toggle(false)
	end
	self._player = nil
	self._mobContainer = nil
	self._getMobContainer = nil
	self._movement = nil
	self._hits = nil
	self._logger = nil
end

function Farm:IsRunning(): boolean
	return self._enabled
end

function Farm:SetWeaponMode(mode: string): string
	if type(mode) ~= "string" then
		return self._weaponMode
	end
	local m = string.lower(mode)
	if m == "style" or m == "sword" or m == "gun" then
		self._weaponMode = m
	end
	return self._weaponMode
end

function Farm:GetWeaponMode(): string
	return self._weaponMode
end

function Farm:SetBringFruit(value: boolean)
	self._bringFruit = value == true
end

function Farm:GetBringFruit(): boolean
	return self._bringFruit
end

function Farm:SetCastle(value: boolean)
	self._castleOnly = value == true
end

function Farm:GetCastle(): boolean
	return self._castleOnly
end

function Farm:SetExp(value: boolean)
	self._expMode = value == true
end

function Farm:GetExp(): boolean
	return self._expMode
end

function Farm:SetMaterials(value: boolean)
	self._materials = value == true
end

function Farm:GetMaterials(): boolean
	return self._materials
end

function Farm:SetStatusListener(fn: any)
	if type(fn) == "function" then
		self._statusListener = fn
	end
end

function Farm:_setStatus(text: string)
	if text == self._lastStatus then
		return
	end
	self._lastStatus = text
	if type(self._statusListener) == "function" then
		pcall(self._statusListener, text)
	end
	if self._logger and type(self._logger.Note) == "function" then
		pcall(function()
			self._logger:Note("[farm] " .. text)
		end)
	end
end

function Farm:_log(message: string)
	if self._logger and type(self._logger.Note) == "function" then
		pcall(function()
			self._logger:Note("[farm] " .. message)
		end)
	end
	print("[Redzure/farm] " .. message)
end

function Farm:_getCharacter(): Model?
	local player = self._player
	if not player then
		return nil
	end
	return player.Character
end

function Farm:_getRoot(character: Model?): BasePart?
	if not character then
		return nil
	end
	return character:FindFirstChild("HumanoidRootPart")
		or character:FindFirstChild("UpperTorso")
		or character:FindFirstChild("Torso")
		or character.PrimaryPart
end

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

function Farm:_findNearestMob(character: Model, position: Vector3): (Model?, Humanoid?)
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
						if self._castleOnly then
							if (mobRoot.Position - CASTLE_CENTER).Magnitude > CASTLE_RADIUS then
								-- skip
							else
								bestModel = model
								bestHumanoid = humanoid
								bestDistance = distance
							end
						else
							bestModel = model
							bestHumanoid = humanoid
							bestDistance = distance
						end
					end
				end
			end
		end
	end

	return bestModel, bestHumanoid
end

function Farm:_toolMatches(tool: Instance, mode: string): boolean
	local n = string.lower(tool.Name)
	if mode == "sword" then
		return n:find("sword") ~= nil or n:find("blade") ~= nil or n:find("katana") ~= nil
	end
	if mode == "gun" then
		return n:find("gun") ~= nil or n:find("pistol") ~= nil or n:find("rifle") ~= nil or n:find("bazooka") ~= nil
	end
	-- style: melee, not sword/gun/fruit
	if n:find("sword") or n:find("gun") or n:find("fruit") then
		return false
	end
	return true
end

function Farm:_equipWeapon()
	local character = self:_getCharacter()
	if not character then
		return
	end
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if not humanoid then
		return
	end
	local backpack = self._player and self._player:FindFirstChildOfClass("Backpack")
	if not backpack then
		return
	end

	local equipped = character:FindFirstChildOfClass("Tool")
	if equipped and self:_toolMatches(equipped, self._weaponMode) then
		return
	end

	local candidate = nil
	for _, tool in ipairs(backpack:GetChildren()) do
		if tool:IsA("Tool") and self:_toolMatches(tool, self._weaponMode) then
			candidate = tool
			break
		end
	end
	if candidate then
		pcall(function()
			humanoid:EquipTool(candidate)
		end)
	end
end

function Farm:_collectMaterials(root: BasePart)
	if not self._materials then
		return
	end
	local character = self:_getCharacter()
	for _, obj in ipairs(workspace:GetDescendants()) do
		if obj:IsA("Tool") then
			local n = string.lower(obj.Name)
			-- Materiales comunes en Blox Fruits (no frutas)
			local isMaterial = n:find("bone") or n:find("leather") or n:find("metal")
				or n:find("scrap") or n:find("egg") or n:find("fish")
				or n:find("scale") or n:find("tooth") or n:find("horn")
			if isMaterial and not n:find("fruit") then
				local handle = obj:FindFirstChild("Handle") or obj.PrimaryPart
				if handle and handle:IsA("BasePart") then
					pcall(function()
						handle.CFrame = root.CFrame * CFrame.new(0, 0, -4)
					end)
				end
			end
		end
	end
end

function Farm:_bringFruits(root: BasePart)
	if not self._bringFruit then
		return
	end
	for _, obj in ipairs(workspace:GetDescendants()) do
		if obj:IsA("Tool") then
			local n = string.lower(obj.Name)
			if n:find("fruit") then
				local handle = obj:FindFirstChild("Handle") or obj.PrimaryPart
				if handle and handle:IsA("BasePart") then
					pcall(function()
						handle.CFrame = root.CFrame * CFrame.new(0, 0, -6)
					end)
				end
			end
		end
	end
end

function Farm:_tick(): number
	local character = self:_getCharacter()
	if not character then
		self:_setStatus("sin personaje")
		return 0.5
	end
	local root = self:_getRoot(character)
	if not root then
		self:_setStatus("personaje sin root")
		return 0.5
	end

	self:_equipWeapon()

	local mob = self._target
	local humanoid = if mob and mob.Parent then mob:FindFirstChildOfClass("Humanoid") else nil
	if not humanoid or humanoid.Health <= 0 then
		mob, humanoid = self:_findNearestMob(character, root.Position)
		self._target = mob
		self:_setTarget(mob, humanoid)
	end
	if not mob or not humanoid then
		self:_releaseAnchor()
		self:_setStatus("sin mobs en rango")
		if self._bringFruit then
			self:_bringFruits(root)
		end
		if self._materials then
			self:_collectMaterials(root)
		end
		return 0.5
	end

	local mobRoot = self:_getRoot(mob)
	if mobRoot then
		if self._anchoredRoot ~= root then
			self:_releaseAnchor()
			self._anchoredRoot = root
			self._wasAnchored = root.Anchored
		end
		local targetPosition = mobRoot.Position + Vector3.new(0, FARM_HEIGHT, 0)
		pcall(function()
			root.Anchored = true
			root.CFrame = CFrame.lookAt(targetPosition, mobRoot.Position)
		end)
		if self._weaponMode == "gun" then
			local camera = workspace.CurrentCamera
			if camera then
				pcall(function()
					camera.CFrame = CFrame.lookAt(camera.CFrame.Position, mobRoot.Position)
				end)
			end
		end
	end

	self:_setStatus("farmeando " .. mob.Name)
	local now = os.clock()
	if now >= self._nextDiagnosticAt then
		self._nextDiagnosticAt = now + 1
		local distance = if mobRoot then (root.Position - mobRoot.Position).Magnitude else math.huge
		local equipped = character:FindFirstChildOfClass("Tool")
		self:_log(string.format(
			"estado objetivo=%s HP=%.0f/%.0f distancia=%.1f anclado=%s modo=%s arma=%s",
			mob.Name,
			humanoid.Health,
			humanoid.MaxHealth,
			distance,
			tostring(root.Anchored),
			self._weaponMode,
			if equipped then equipped.Name else "ninguna"
		))
	end

	if self._bringFruit then
		self:_bringFruits(root)
	end
	if self._materials then
		self:_collectMaterials(root)
	end

	return 0.2
end

return Farm
