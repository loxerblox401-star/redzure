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
local REPO_BASE_URL = "https://raw.githubusercontent.com/loxerblox401-star/redzure/main"
local BYPASS_AUTH = false -- true = omite la validación de Work.ink (pruebas locales)

-- Adaptadores del entorno ---------------------------------------------------

local function joinUrl(baseUrl: string, path: string): string
	baseUrl = string.gsub(baseUrl, "/+$", "")
	path = string.gsub(path, "^/+", "")
	return baseUrl .. "/" .. path
end

-- GET HTTP. Devuelve el cuerpo (string) o (nil, error).
-- Usa game:HttpGet (ejecutores) y si no existe, HttpService:GetAsync (Studio/servidor).
local function httpGet(url: string): (string?, string?)
	local ok, response = pcall(function()
		return game:HttpGet(url)
	end)
	if ok and type(response) == "string" then
		return response
	end

	local okHttp, responseHttp = pcall(function()
		return HttpService:GetAsync(url, true)
	end)
	if not okHttp then
		return nil, tostring(responseHttp)
	end
	if type(responseHttp) ~= "string" then
		return nil, "respuesta inválida"
	end
	return responseHttp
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
	local url = joinUrl(REPO_BASE_URL, path)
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
