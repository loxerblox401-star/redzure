--[[
	Redzure — bridge_night_hub.luau

	Puente entre Night Hub (__NightZHub / __NightHubBfZ) y los módulos de Redzure.
	Se ejecuta DESPUÉS de cargar Night Hub con la key del usuario.

	Qué hace:
		1. Carga Redzure desde este repo si no está cargado (mismo loader SHA).
		2. Oculta la ventana propia de Redzure para dejar solo la de Night Hub.
		3. Crea la subpestaña REDZURE dentro de FARM con:
			- NOCLIP      -> movement:Toggle
			- HIT NEAR    -> hits:Toggle
			- AUTO FARM   -> farm:Toggle
			- AUTO FRUTAS -> fruits:Toggle
			- VELOCIDAD   -> movement:SetWalkSpeed (16..500)
		4. Sincroniza los toggles con los módulos cada 0.2 s.

	No toca el key system ni la VM de Night Hub. Solo usa su API pública en getgenv().
	Uso: loadstring(game:HttpGet("https://raw.githubusercontent.com/loxerblox401-star/redzure/main/bridge_night_hub.luau?v=" .. os.time()))()
]]

local REPO_BASE_URL = "https://raw.githubusercontent.com/loxerblox401-star/redzure"

local genv = getgenv()
local hub = genv.__NightZHub
local bfz = genv.__NightHubBfZ

if type(hub) ~= "table" or type(bfz) ~= "table" then
	error("[Redzure/bridge] Night Hub no está cargado en este cliente")
end

-- Cierra un puente anterior si se vuelve a ejecutar.
local previous = genv.__NightHubBridge
if type(previous) == "table" and type(previous.Destroy) == "function" then
	pcall(previous.Destroy)
end

-- 1) Cargar Redzure si hace falta -----------------------------------------
local app = genv.Redzure
if type(app) ~= "table" or app._started ~= true then
	local HttpService = game:GetService("HttpService")
	local api = request({ Url = "https://api.github.com/repos/loxerblox401-star/redzure/commits/main", Method = "GET" })
	local sha = HttpService:JSONDecode(api.Body).sha
	genv.RedzureRepoRef = sha
	local res = request({ Url = REPO_BASE_URL .. "/" .. sha .. "/loader.lua", Method = "GET" })
	assert(type(res) == "table" and type(res.Body) == "string", "[Redzure/bridge] No se pudo descargar loader.lua")
	local chunk, compileErr = loadstring(res.Body, "@loader.lua")
	assert(chunk, "[Redzure/bridge] loader.lua no compila: " .. tostring(compileErr))
	chunk()
	app = genv.Redzure
	assert(type(app) == "table" and app._started == true, "[Redzure/bridge] Redzure no terminó de iniciar: " .. tostring(app and app._lastError))
end

-- La ventana propia de Redzure se oculta; sus módulos siguen activos.
if type(app.Toggle) == "function" then
	pcall(app.Toggle, app, false)
end

-- 2) Montar la subpestaña REDZURE en Night Hub ----------------------------
local sub = hub.Ui.Farm:AddSubTab("REDZURE")
local sec = sub:AddSection("REDZURE", "Tools")

local ctrl = {
	noclip = sec:AddToggle({
		Name = "NOCLIP",
		Desc = "Atraviesa paredes (Redzure)",
		Flag = "RZ_Noclip",
		Key = false,
	}),
	hitnear = sec:AddToggle({
		Name = "HIT NEAR",
		Desc = "Golpea mobs cercanos (Redzure)",
		Flag = "RZ_HitNear",
		Key = false,
	}),
	autofarm = sec:AddToggle({
		Name = "AUTO FARM",
		Desc = "Farmea el mob mas cercano (Redzure)",
		Flag = "RZ_AutoFarm",
		Key = false,
	}),
	autofruits = sec:AddToggle({
		Name = "AUTO FRUTAS",
		Desc = "Recoge frutas del suelo (Redzure)",
		Flag = "RZ_AutoFruits",
		Key = false,
	}),
	speed = sec:AddSlider({
		Name = "VELOCIDAD",
		Desc = "Velocidad al caminar (Redzure)",
		Flag = "RZ_Speed",
		Min = 16,
		Max = 500,
		Step = 1,
		Value = 16,
	}),
}

-- 3) Sincronización con los módulos --------------------------------------
local previousState = {
	noclip = false,
	hitnear = false,
	autofarm = false,
	autofruits = false,
	speed = 16,
}
local alive = true
local bridge = {}

function bridge.Destroy()
	if not alive then
		return
	end
	alive = false
	-- Apaga lo que el puente hubiera activado.
	for name, module in pairs({ noclip = app._movement, hitnear = app._hits, autofarm = app._farm, autofruits = app._fruits }) do
		if module and type(module.Toggle) == "function" then
			pcall(module.Toggle, module, false)
		end
	end
	if app._movement and type(app._movement.SetWalkSpeed) == "function" then
		pcall(app._movement.SetWalkSpeed, app._movement, 16)
	end
	for _, row in pairs(ctrl) do
		if type(row) == "table" and row.Row then
			pcall(function()
				row.Row:Destroy()
			end)
		end
	end
	if genv.__NightHubBridge == bridge then
		genv.__NightHubBridge = nil
	end
end

genv.__NightHubBridge = bridge
genv.__RZCtrl = ctrl

task.spawn(function()
	while alive and genv.Redzure == app do
		task.wait(0.2)
		local movement = app._movement
		local hits = app._hits
		local farm = app._farm
		local fruits = app._fruits

		if ctrl.noclip.Value ~= previousState.noclip then
			previousState.noclip = ctrl.noclip.Value
			if movement and type(movement.Toggle) == "function" then
				pcall(movement.Toggle, movement, previousState.noclip)
			end
		end
		if ctrl.hitnear.Value ~= previousState.hitnear then
			previousState.hitnear = ctrl.hitnear.Value
			if hits and type(hits.Toggle) == "function" then
				pcall(hits.Toggle, hits, previousState.hitnear)
			end
		end
		if ctrl.autofarm.Value ~= previousState.autofarm then
			previousState.autofarm = ctrl.autofarm.Value
			if farm and type(farm.Toggle) == "function" then
				pcall(farm.Toggle, farm, previousState.autofarm)
			end
		end
		if ctrl.autofruits.Value ~= previousState.autofruits then
			previousState.autofruits = ctrl.autofruits.Value
			if fruits and type(fruits.Toggle) == "function" then
				pcall(fruits.Toggle, fruits, previousState.autofruits)
			end
		end
		if ctrl.speed.Value ~= previousState.speed then
			previousState.speed = ctrl.speed.Value
			if movement and type(movement.SetWalkSpeed) == "function" then
				pcall(movement.SetWalkSpeed, movement, previousState.speed)
			end
		end
	end
end)

return bridge
