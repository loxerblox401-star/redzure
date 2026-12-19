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

-- Configuración -------------------------------------------------------------
local REPO_BASE_URL = "https://raw.githubusercontent.com/loxerblox401-star/redzure"
local REPO_REF = "main" -- rama, etiqueta o commit (ej. "ef25aa0") a descargar
local BYPASS_AUTH = true -- true = omite la validación de Work.ink (pruebas locales)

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

-- GET HTTP. Devuelve el cuerpo (string) o (nil, error con el detalle de cada método).
-- Prueba las funciones del ejecutor y, de ultimo, las de Roblox.
local function httpGet(url: string): (string?, string?)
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
			local body = extractBody(res)
			if body then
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
	if okGet and type(resGet) == "string" and resGet ~= "" then
		return resGet
	end
	table.insert(errors, "game:HttpGet: " .. tostring(resGet))

	-- 3) HttpService:GetAsync
	local okHttp, resHttp = pcall(function()
		return HttpService:GetAsync(url, true)
	end)
	if okHttp and type(resHttp) == "string" and resHttp ~= "" then
		return resHttp
	end
	table.insert(errors, "HttpService: " .. tostring(resHttp))

	return nil, table.concat(errors, " | ")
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

local deps = {
	httpGet = httpGet,
	readFile = readFile,
	writeFile = writeFile,
	getGuiParent = getGuiParent,
	repoBaseUrl = REPO_BASE_URL,
	bypassAuth = BYPASS_AUTH,
}

local Redzure, loadErr = loadRemoteModule("init.luau")
if not Redzure then
	warn("[Redzure] No se pudo cargar init.luau: " .. tostring(loadErr))
	return nil
end

local app = Redzure.Init(deps)
return app
