--[[
	Redzure — loader.lua (punto de entrada único)

	Inyecta las dependencias del entorno e inicia Redzure descargando init.luau
	desde un repositorio de GitHub.

	Configura REPO_BASE_URL con la URL base "raw" de tu repositorio, por ejemplo:
		"https://raw.githubusercontent.com/usuario/redzure/main"
	Los archivos deben estar en la raíz del repo: init.luau y modules/*.luau.
]]

local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")

-- Configuración -------------------------------------------------------------
local REPO_BASE_URL = "https://raw.githubusercontent.com/loxerblox401-star/redzure"
local REPO_REF = "main" -- rama, etiqueta o commit (ej. "ef25aa0") a descargar
local BYPASS_AUTH = true -- true = omite la validación de Work.ink (pruebas locales)
local KILL_KEY = Enum.KeyCode.RightControl -- tecla para cerrar Redzure sin rejoin

-- Estado global -------------------------------------------------------------
-- getgenv() existe en ejecutores; en otros entornos se usa _G.
local function getGlobalEnv(): any
	local ok, env = pcall(getgenv)
	if ok and type(env) == "table" then
		return env
	end
	return _G
end
local GLOBAL_ENV = getGlobalEnv()
local requestedRef = GLOBAL_ENV.RedzureRepoRef
if type(requestedRef) == "string" and requestedRef ~= "" then
	REPO_REF = requestedRef
end

-- Adaptadores del entorno ---------------------------------------------------

local function joinUrl(baseUrl: string, path: string): string
	baseUrl = string.gsub(baseUrl, "/+$", "")
	path = string.gsub(path, "^/+", "")
	-- ?v= evita que GitHub raw o el ejecutor devuelvan una copia en caché.
	return baseUrl .. "/" .. path .. "?v=" .. tostring(os.time())
end

-- Extrae el cuerpo de una respuesta tipo { Body = "...", StatusCode = 200 }.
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

-- Un código 2xx (o desconocido) se considera correcto.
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

-- Detecta respuestas de error que algunos métodos devuelven como texto
-- (por ejemplo "404: Not Found" de GitHub raw).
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

-- Un intento de GET: prueba las funciones del ejecutor y, de ultimo, las de Roblox.
local function httpGetOnce(url: string): (string?, string?)
	local errors = {}
	local options = { Url = url, Method = "GET" }

	-- 1) request({ Url = ..., Method = "GET" }) — ejecutores modernos
	local requests = {}
	if type(request) == "function" then
		table.insert(requests, request)
	end
	if type(http_request) == "function" then
		table.insert(requests, http_request)
	end
	local okSyn = pcall(function()
		if type(syn) == "table" and type(syn.request) == "function" then
			table.insert(requests, syn.request)
		end
	end)
	if not okSyn then
		table.insert(errors, "syn.request: no accesible")
	end

	if #requests == 0 then
		table.insert(errors, "request no disponible")
	end
	for i, fn in ipairs(requests) do
		local ok, res = pcall(fn, options)
		if ok then
			local status = if type(res) == "table"
				then (res.StatusCode or res.status or res.Status)
				else nil
			local body = extractBody(res)
			if body and isHttpOk(status) and not looksLikeErrorBody(body) then
				return body
			end
			local detail = if type(res) == "table"
				then tostring(res.StatusCode or res.StatusMessage or "respuesta sin cuerpo")
				else type(res)
			table.insert(errors, "request #" .. i .. ": " .. detail)
		else
			table.insert(errors, "request #" .. i .. ": " .. tostring(res))
		end
	end

	-- 2) game:HttpGet
	local okGet, resGet = pcall(function()
		return game:HttpGet(url)
	end)
	if okGet and type(resGet) == "string" and resGet ~= "" and not looksLikeErrorBody(resGet) then
		return resGet
	end
	table.insert(errors, "game:HttpGet: " .. tostring(resGet))

	-- 3) HttpService:GetAsync
	local okHttp, resHttp = pcall(function()
		return HttpService:GetAsync(url, true)
	end)
	if okHttp and type(resHttp) == "string" and resHttp ~= "" and not looksLikeErrorBody(resHttp) then
		return resHttp
	end
	table.insert(errors, "HttpService: " .. tostring(resHttp))

	return nil, table.concat(errors, " | ")
end

-- GET HTTP con reintentos. Devuelve el cuerpo (string) o (nil, error).
-- GitHub raw puede devolver 404 un momento despues de un push mientras se propaga.
local ATTEMPTS = 4
local RETRY_WAIT = 0.6

local function httpGet(url: string): (string?, string?)
	local lastErr = nil
	for attempt = 1, ATTEMPTS do
		local body, err = httpGetOnce(url)
		if body then
			return body
		end
		lastErr = err
		if attempt < ATTEMPTS then
			pcall(function()
				task.wait(RETRY_WAIT * attempt)
			end)
		end
	end
	return nil, lastErr
end

-- Lectura local. Usa la función `readfile` del entorno si existe.
local function readFile(path: string): (string?, string?)
	if type(readfile) ~= "function" then
		return nil, "readfile no disponible en este entorno"
	end
	local ok, content = pcall(readfile, path)
	if not ok then
		return nil, tostring(content)
	end
	return content
end

-- Escritura local. Usa la función `writefile` del entorno si existe.
local function writeFile(path: string, data: string): (boolean, string?)
	if type(writefile) ~= "function" then
		return false, "writefile no disponible en este entorno"
	end
	local ok, err = pcall(writefile, path, data)
	if not ok then
		return false, tostring(err)
	end
	return true
end

-- Contenedor de la interfaz (PlayerGui del jugador local).
local function getGuiParent(): Instance?
	local player = Players.LocalPlayer
	if not player then
		return nil
	end
	return player:WaitForChild("PlayerGui")
end

-- Descarga y compila un archivo del repositorio ------------------------------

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

-- Inicio ---------------------------------------------------------------------

-- Si ya había una instancia (por ejemplo, al re-ejecutar el cargador), se destruye
-- primero para no dejar ventanas ni conexiones duplicadas.
local previous = GLOBAL_ENV.Redzure
if type(previous) == "table" and type(previous.Destroy) == "function" then
	pcall(previous.Destroy, previous)
end
GLOBAL_ENV.Redzure = nil

local deps = {
	httpGet = httpGet,
	readFile = readFile,
	writeFile = writeFile,
	getGuiParent = getGuiParent,
	repoBaseUrl = REPO_BASE_URL .. "/" .. REPO_REF,
	bypassAuth = BYPASS_AUTH,
}

local Redzure, loadErr = loadRemoteModule("init.luau")
if not Redzure then
	warn("[Redzure] No se pudo cargar init.luau: " .. tostring(loadErr))
	return nil
end

local app = Redzure.Init(deps)
GLOBAL_ENV.Redzure = app

-- Tecla de cierre: destruye UI, movimiento y auth sin salir de la partida.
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
	if type(app) == "table" and type(app.Destroy) == "function" then
		app:Destroy()
	end
	GLOBAL_ENV.Redzure = nil
end)

if type(app) == "table" and app._started == false then
	warn("[Redzure] Inicio incompleto: " .. tostring(app._lastError or "error desconocido"))
else
	print("[Redzure] Listo. Cierra con " .. KILL_KEY.Name .. " o con el boton X.")
end
return app
