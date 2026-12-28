--[[
	Redzure — init.luau (punto de entrada remoto)

	Descarga sus módulos desde un repositorio usando deps.httpGet y los compila
	con loadstring. No usa require(script.modules...).

	Uso (normalmente lo hace loader.lua):
		local init = loadstring(codigoDe("init.luau"))()
		local app = init.Init({
			httpGet = function(url) ... end,
			readFile = function(path) ... end,
			writeFile = function(path, data) ... end,
			getGuiParent = function() ... end,      -- opcional, se pasa a ui
			repoBaseUrl = "https://raw.githubusercontent.com/usuario/repo/main",
			bypassAuth = false,                      -- true = omite auth (pruebas)
			filePath = "redzure_session.json",       -- opcional (auth)
			baseUrl = "https://work.ink",            -- opcional (auth)
		})

	Flujo:
		- bypassAuth == true  -> inicia movement y ui directamente.
		- bypassAuth == false -> valida con modules/auth y abre la UI en onSuccess.

	Ciclo de vida: Init(deps), Toggle(state) (muestra/oculta la UI), Destroy().
]]

local Players = game:GetService("Players")

local Redzure = {}
Redzure.__index = Redzure

local function joinUrl(baseUrl: string, path: string): string
	baseUrl = string.gsub(baseUrl, "/+$", "")
	path = string.gsub(path, "^/+", "")
	-- ?v= evita respuestas viejas en caché de GitHub raw o del ejecutor.
	return baseUrl .. "/" .. path .. "?v=" .. tostring(os.time())
end

-- Descarga `path` desde repoBaseUrl, lo compila y devuelve la tabla del módulo.
local function fetchModule(httpGet: any, repoBaseUrl: string, path: string): (any, string?)
	if type(httpGet) ~= "function" then
		return nil, "no_httpGet"
	end
	if type(repoBaseUrl) ~= "string" or repoBaseUrl == "" then
		return nil, "no_repoBaseUrl"
	end

	local url = joinUrl(repoBaseUrl, path)
	local ok, code, requestErr = pcall(httpGet, url)
	if not ok then
		return nil, "http_failed: " .. tostring(code)
	end
	if type(code) ~= "string" or code == "" then
		return nil, "empty_response: " .. tostring(requestErr or url)
	end

	local chunk, compileErr = loadstring(code, "@" .. path)
	if not chunk then
		return nil, "compile_failed: " .. tostring(compileErr)
	end

	local ran, result = pcall(chunk)
	if not ran then
		return nil, "runtime_failed: " .. tostring(result)
	end
	if type(result) ~= "table" then
		return nil, "invalid_module: " .. path
	end

	return result, nil
end

function Redzure.Init(deps: any)
	local self = setmetatable({}, Redzure)
	deps = deps or {}

	self._deps = deps
	self._repoBaseUrl = if type(deps.repoBaseUrl) == "string" then deps.repoBaseUrl else ""
	self._destroyed = false
	self._started = false
	self._auth = nil
	self._movement = nil
	self._hits = nil
	self._logger = nil
	self._travel = nil
	self._farm = nil
	self._fruits = nil
	self._netwatch = nil
	self._ui = nil
	self._lastError = nil

	-- Función interna de carga remota: loadRemoteModule(path).
	local function loadRemoteModule(path: string): (any, string?)
		return fetchModule(deps.httpGet, self._repoBaseUrl, path)
	end
	self._loadRemoteModule = loadRemoteModule

	if deps.bypassAuth == true then
		self:_startCore()
	else
		local Auth, authErr = loadRemoteModule("modules/auth.luau")
		if not Auth then
			self._lastError = "auth: " .. tostring(authErr)
			warn("[Redzure] No se pudo cargar modules/auth.luau: " .. tostring(authErr))
			return self
		end

		self._auth = Auth.Init({
			httpGet = deps.httpGet,
			readFile = deps.readFile,
			writeFile = deps.writeFile,
			filePath = deps.filePath,
			baseUrl = deps.baseUrl,
			onSuccess = function()
				self:_startCore()
			end,
		})
	end

	return self
end

function Redzure:_startCore()
	if self._destroyed or self._started then
		return
	end

	local Movement, movementErr = self._loadRemoteModule("modules/movement.luau")
	if not Movement then
		self._lastError = "movement: " .. tostring(movementErr)
		warn("[Redzure] No se pudo cargar modules/movement.luau: " .. tostring(movementErr))
		return
	end

	local NetWatch, netwatchErr = self._loadRemoteModule("modules/netwatch.luau")
	if not NetWatch then
		self._lastError = "netwatch: " .. tostring(netwatchErr)
		warn("[Redzure] No se pudo cargar modules/netwatch.luau: " .. tostring(netwatchErr))
		return
	end

	local Hits, hitsErr = self._loadRemoteModule("modules/hits.luau")
	if not Hits then
		self._lastError = "hits: " .. tostring(hitsErr)
		warn("[Redzure] No se pudo cargar modules/hits.luau: " .. tostring(hitsErr))
		return
	end

	local Logger, loggerErr = self._loadRemoteModule("modules/logger.luau")
	if not Logger then
		self._lastError = "logger: " .. tostring(loggerErr)
		warn("[Redzure] No se pudo cargar modules/logger.luau: " .. tostring(loggerErr))
		return
	end

	local Travel, travelErr = self._loadRemoteModule("modules/travel.luau")
	if not Travel then
		self._lastError = "travel: " .. tostring(travelErr)
		warn("[Redzure] No se pudo cargar modules/travel.luau: " .. tostring(travelErr))
		return
	end

	local Farm, farmErr = self._loadRemoteModule("modules/farm.luau")
	if not Farm then
		self._lastError = "farm: " .. tostring(farmErr)
		warn("[Redzure] No se pudo cargar modules/farm.luau: " .. tostring(farmErr))
		return
	end

	local Fruits, fruitsErr = self._loadRemoteModule("modules/fruits.luau")
	if not Fruits then
		self._lastError = "fruits: " .. tostring(fruitsErr)
		warn("[Redzure] No se pudo cargar modules/fruits.luau: " .. tostring(fruitsErr))
		return
	end

	local UIModule, uiErr = self._loadRemoteModule("modules/ui.luau")
	if not UIModule then
		self._lastError = "ui: " .. tostring(uiErr)
		warn("[Redzure] No se pudo cargar modules/ui.luau: " .. tostring(uiErr))
		return
	end

	self._started = true

	local movement = Movement.Init({ player = Players.LocalPlayer })
	self._movement = movement

	local netwatch = NetWatch.Init({})
	self._netwatch = netwatch

	local function getMobContainer()
		return workspace:FindFirstChild("Enemies")
	end
	local hits = Hits.Init({
		player = Players.LocalPlayer,
		netwatch = netwatch,
		getMobContainer = getMobContainer,
	})
	self._hits = hits

	local logger = Logger.Init({ player = Players.LocalPlayer, netwatch = netwatch })
	self._logger = logger
	hits:SetLogger(logger)

	local travel = Travel.Init({ player = Players.LocalPlayer, logger = logger, movement = movement })
	self._travel = travel

	local farm = Farm.Init({
		player = Players.LocalPlayer,
		movement = movement,
		hits = hits,
		logger = logger,
		getMobContainer = getMobContainer,
	})
	self._farm = farm

	local fruits = Fruits.Init({ player = Players.LocalPlayer, logger = logger })
	self._fruits = fruits

	local ui = UIModule.Init({
		movement = movement,
		hits = hits,
		logger = logger,
		travel = travel,
		farm = farm,
		fruits = fruits,
		getGuiParent = self._deps.getGuiParent,
		onClosed = function()
			self:Destroy()
		end,
	})
	self._ui = ui
end

-- state == nil invierte la visibilidad de la ventana.
function Redzure:Toggle(state: any)
	if self._destroyed then
		return
	end
	if self._ui then
		self._ui:Toggle(state)
	end
end

function Redzure:Destroy()
	if self._destroyed then
		return
	end
	self._destroyed = true

	local ui = self._ui
	local movement = self._movement
	local hits = self._hits
	local logger = self._logger
	local travel = self._travel
	local farm = self._farm
	local fruits = self._fruits
	local netwatch = self._netwatch
	local auth = self._auth
	self._ui = nil
	self._movement = nil
	self._hits = nil
	self._logger = nil
	self._travel = nil
	self._farm = nil
	self._fruits = nil
	self._netwatch = nil
	self._auth = nil

	if ui then
		ui:Destroy()
	end
	if travel then
		travel:Destroy()
	end
	if farm then
		farm:Destroy()
	end
	if fruits then
		fruits:Destroy()
	end
	if logger then
		logger:Destroy()
	end
	if hits then
		hits:Destroy()
	end
	if netwatch then
		netwatch:Destroy()
	end
	if movement then
		movement:Destroy()
	end
	if auth then
		auth:Destroy()
	end

	self._deps = nil
	self._loadRemoteModule = nil
end

return Redzure
