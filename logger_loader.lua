--[[
	Redzure — logger_loader.lua

	Loader solo para grabar lo que pasa en la partida y revisarlo despues:
	remotos enviados (FireServer / InvokeServer) y recibidos, teclas, mouse,
	herramientas, estados del Humanoid y posicion.

	Uso (una linea):
		loadstring(game:HttpGet("https://raw.githubusercontent.com/loxerblox401-star/redzure/main/logger_loader.lua?v=" .. os.time()))()

	Controles:
		RightControl  termina la grabacion, guarda redzure_log.txt y copia el
		              registro al portapapeles (si el ejecutor lo permite).
		Mientras graba, guarda solo cada 5 s en redzure_log.txt para no perder
		nada si se cierra el juego.

	API global: getgenv().RedzureLog (Stop, Save, GetLog, IsRecording, Destroy).
]]

local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")

local REPO_BASE_URL = "https://raw.githubusercontent.com/loxerblox401-star/redzure"
local REPO_REF = "main"
local KILL_KEY = Enum.KeyCode.RightControl
local SAVE_INTERVAL = 5
local LOG_FILE = "redzure_log.txt"

local function getGlobalEnv(): any
	local ok, env = pcall(getgenv)
	if ok and type(env) == "table" then
		return env
	end
	return _G
end
local GLOBAL_ENV = getGlobalEnv()

local function joinUrl(baseUrl: string, path: string): string
	baseUrl = string.gsub(baseUrl, "/+$", "")
	path = string.gsub(path, "^/+", "")
	return baseUrl .. "/" .. path .. "?v=" .. tostring(os.time())
end

local function extractBody(res: any): string?
	if type(res) == "string" and res ~= "" then
		return res
	end
	if type(res) == "table" then
		local body = res.Body or res.body
		if type(body) == "string" and body ~= "" then
			return body
		end
	end
	return nil
end

local function isHttpOk(status: any): boolean
	if status == nil then
		return true
	end
	local code = tonumber(status)
	if code == nil then
		return false
	end
	return code >= 200 and code < 300
end

local function looksLikeErrorBody(body: string): boolean
	local head = string.sub(body, 1, 64)
	if string.match(head, "^%s*[45]%d%d") then
		return true
	end
	if string.match(head, "^%s*<") then
		return true
	end
	return false
end

local function httpGetOnce(url: string): (string?, string?)
	local errors = {}
	local options = { Url = url, Method = "GET" }
	local requests = {}
	if type(request) == "function" then
		table.insert(requests, request)
	end
	if type(http_request) == "function" then
		table.insert(requests, http_request)
	end
	pcall(function()
		if type(syn) == "table" and type(syn.request) == "function" then
			table.insert(requests, syn.request)
		end
	end)

	for i, fn in ipairs(requests) do
		local ok, res = pcall(fn, options)
		if ok then
			local status = if type(res) == "table" then (res.StatusCode or res.status or res.Status) else nil
			local body = extractBody(res)
			if body and isHttpOk(status) and not looksLikeErrorBody(body) then
				return body
			end
			table.insert(errors, "request #" .. i .. ": " .. tostring(status or "sin cuerpo"))
		else
			table.insert(errors, "request #" .. i .. ": " .. tostring(res))
		end
	end

	local okGet, resGet = pcall(function()
		return game:HttpGet(url)
	end)
	if okGet and type(resGet) == "string" and resGet ~= "" and not looksLikeErrorBody(resGet) then
		return resGet
	end
	table.insert(errors, "game:HttpGet: " .. tostring(resGet))

	local okHttp, resHttp = pcall(function()
		return HttpService:GetAsync(url, true)
	end)
	if okHttp and type(resHttp) == "string" and resHttp ~= "" and not looksLikeErrorBody(resHttp) then
		return resHttp
	end
	table.insert(errors, "HttpService: " .. tostring(resHttp))

	return nil, table.concat(errors, " | ")
end

local function httpGet(url: string): (string?, string?)
	local lastErr = nil
	for attempt = 1, 4 do
		local body, err = httpGetOnce(url)
		if body then
			return body
		end
		lastErr = err
		if attempt < 4 then
			pcall(function()
				task.wait(0.6 * attempt)
			end)
		end
	end
	return nil, lastErr
end

local function loadRemoteModule(path: string): (any, string?)
	local url = joinUrl(REPO_BASE_URL .. "/" .. REPO_REF, path)
	local code, requestErr = httpGet(url)
	if not code then
		return nil, "http_failed: " .. tostring(requestErr)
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

-- Si ya habia un registro activo, se apaga antes de empezar otro.
local previous = GLOBAL_ENV.RedzureLog
if type(previous) == "table" and type(previous.Destroy) == "function" then
	pcall(previous.Destroy, previous)
end
GLOBAL_ENV.RedzureLog = nil

local NetWatch, netwatchErr = loadRemoteModule("modules/netwatch.luau")
if not NetWatch then
	warn("[Redzure/log] No se pudo cargar netwatch.luau: " .. tostring(netwatchErr))
	return nil
end
local Logger, loggerErr = loadRemoteModule("modules/logger.luau")
if not Logger then
	warn("[Redzure/log] No se pudo cargar logger.luau: " .. tostring(loggerErr))
	return nil
end

local netwatch = NetWatch.Init({})
local logger = Logger.Init({ player = Players.LocalPlayer, netwatch = netwatch })

local controller = {}
controller._logger = logger
controller._netwatch = netwatch
controller._stopped = false

function controller:IsRecording(): boolean
	return logger:IsRecording()
end

function controller:GetLog(): string
	return logger:GetLog()
end

-- Guarda el registro en LOG_FILE; announce = true tambien copia e imprime.
function controller:Save(announce: any): boolean
	local text = logger:GetLog()
	if text == "" then
		if announce then
			print("[Redzure/log] Todavia no hay nada registrado.")
		end
		return false
	end
	local saved = false
	if type(writefile) == "function" then
		local ok = pcall(writefile, LOG_FILE, text)
		saved = ok
	end
	if announce then
		local copied = false
		if type(setclipboard) == "function" then
			copied = pcall(setclipboard, text)
		end
		print(string.format(
			"[Redzure/log] %d lineas (%d caracteres). Archivo: %s | Portapapeles: %s",
			logger:LineCount(),
			#text,
			if saved then LOG_FILE else "no disponible",
			if copied then "copiado" else "no disponible"
		))
		if not saved and not copied then
			print(text)
		end
	end
	return saved
end

function controller:Stop()
	if self._stopped then
		return
	end
	self._stopped = true
	logger:Stop()
	self:Save(true)
end

function controller:Destroy()
	self:Stop()
	pcall(function()
		logger:Destroy()
	end)
	pcall(function()
		netwatch:Destroy()
	end)
	self._logger = nil
	self._netwatch = nil
	if GLOBAL_ENV.RedzureLog == self then
		GLOBAL_ENV.RedzureLog = nil
	end
end

logger:Start()
print("[Redzure/log] Grabando. RightControl = terminar y copiar el registro.")

-- Guardado automatico mientras graba.
task.spawn(function()
	while logger:IsRecording() do
		task.wait(SAVE_INTERVAL)
		if logger:IsRecording() then
			pcall(function()
				controller:Save(false)
			end)
		end
	end
end)

local killConnection = UserInputService.InputBegan:Connect(function(input, gameProcessed)
	if gameProcessed then
		return
	end
	if input.KeyCode ~= KILL_KEY then
		return
	end
	if killConnection then
		killConnection:Disconnect()
		killConnection = nil
	end
	controller:Stop()
end)

GLOBAL_ENV.RedzureLog = controller
return controller
