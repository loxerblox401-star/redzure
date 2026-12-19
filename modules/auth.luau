--[[
	Redzure — modules/auth.luau

	Gestiona la validación de acceso mediante una API REST compatible con
	Work.ink (https://work.ink{token}).

	Ciclo de vida (AGENTS.md):
		Init(deps)        Prepara el módulo, carga la sesión guardada y valida el token.
		Toggle(state)     Activa o desactiva la validación (nil = invertir estado).
		Destroy()         Detiene el módulo y desconecta todas las conexiones.

	Métodos públicos:
		auth:ValidateToken(token)  Valida un token contra la API y lo guarda si es válido.
		auth:GetKeyUrl(baseUrl)    Devuelve la URL de la clave y fija la URL base.

	Dependencias inyectadas en Init(deps):
		httpGet(url)            -> cuerpo de la respuesta (string) o (nil, error)
		readFile(filePath)      -> contenido del archivo (string) o (nil, error)
		writeFile(filePath, s)  -> guarda el contenido
		filePath                -> opcional, por defecto "redzure_session.json"
		onSuccess()             -> callback al validar un token correctamente
		baseUrl                 -> opcional, por defecto "https://work.ink"
]]

local HttpService = game:GetService("HttpService")

local DEFAULT_FILE_PATH = "redzure_session.json"
local DEFAULT_BASE_URL = "https://work.ink"

local Auth = {}
Auth.__index = Auth

-- ---------------------------------------------------------------------------
-- Utilidades internas
-- ---------------------------------------------------------------------------

local function decodeJson(payload: string): any
	return HttpService:JSONDecode(payload)
end

local function encodeJson(value: any): string
	return HttpService:JSONEncode(value)
end

local function normalizeBaseUrl(baseUrl: any): string
	if type(baseUrl) ~= "string" or baseUrl == "" then
		baseUrl = DEFAULT_BASE_URL
	end
	baseUrl = string.gsub(baseUrl, "/+$", "")
	if not string.match(baseUrl, "^https?://") then
		baseUrl = "https://" .. baseUrl
	end
	return baseUrl
end

-- Quita espacios y rechaza tokens vacíos o con espacios/caracteres de control.
local function cleanToken(token: any): string?
	if type(token) ~= "string" then
		return nil
	end
	local trimmed = string.match(token, "^%s*(.-)%s*$")
	if trimmed == "" or string.find(trimmed, "%s") or string.find(trimmed, "%c") then
		return nil
	end
	return trimmed
end

local function joinUrl(baseUrl: string, token: string): string
	if token == "" then
		return baseUrl
	end
	if string.sub(token, 1, 1) == "/" then
		return baseUrl .. token
	end
	return baseUrl .. "/" .. token
end

-- ---------------------------------------------------------------------------
-- Ciclo de vida
-- ---------------------------------------------------------------------------

function Auth.Init(deps: any)
	local self = setmetatable({}, Auth)
	deps = deps or {}

	self._deps = deps
	self._filePath = if type(deps.filePath) == "string" and deps.filePath ~= ""
		then deps.filePath
		else DEFAULT_FILE_PATH
	self._onSuccess = if type(deps.onSuccess) == "function" then deps.onSuccess else nil
	self._baseUrl = normalizeBaseUrl(deps.baseUrl)
	self._connections = {}
	self._active = true
	self._destroyed = false
	self._token = nil
	self._validatedToken = nil
	self._generation = 0

	self:_loadSession()

	return self
end

function Auth:Toggle(state: any)
	if self._destroyed then
		return
	end

	if state == nil then
		self._active = not self._active
	else
		self._active = state == true
	end

	if not self._active then
		-- Invalida cualquier validación en curso.
		self._generation += 1
		return
	end

	-- Reintenta la validación de un token guardado que aún no fue validado.
	if self._token and self._validatedToken ~= self._token then
		local token = self._token
		task.spawn(function()
			self:ValidateToken(token)
		end)
	end
end

function Auth:Destroy()
	if self._destroyed then
		return
	end

	self._destroyed = true
	self._active = false
	self._generation += 1
	self._token = nil
	self._validatedToken = nil

	for _, connection in ipairs(self._connections) do
		if connection and connection.Disconnect then
			pcall(connection.Disconnect, connection)
		end
	end
	table.clear(self._connections)

	self._deps = nil
	self._onSuccess = nil
end

-- ---------------------------------------------------------------------------
-- Métodos públicos
-- ---------------------------------------------------------------------------

-- Guarda la URL base (si se entrega) y devuelve la URL de la clave actual.
function Auth:GetKeyUrl(baseUrl: any): string
	if self._destroyed then
		return ""
	end

	if type(baseUrl) == "string" and baseUrl ~= "" then
		self._baseUrl = normalizeBaseUrl(baseUrl)
	end

	return joinUrl(self._baseUrl, self._token or "")
end

-- Valida un token contra la API REST. Devuelve (true, data) si es válido.
-- Si no es válido, devuelve (false, motivo).
function Auth:ValidateToken(token: any): (boolean, any)
	if self._destroyed then
		return false, "destroyed"
	end
	if not self._active then
		return false, "inactive"
	end

	local deps = self._deps
	if type(deps.httpGet) ~= "function" then
		return false, "no_httpGet"
	end

	local clean = cleanToken(token)
	if not clean then
		return false, "invalid_token"
	end

	self._generation += 1
	local generation = self._generation

	local url = joinUrl(self._baseUrl, clean)
	local ok, response = pcall(deps.httpGet, url)
	if not ok then
		return false, "request_failed"
	end

	local data = response
	if type(response) == "string" then
		local decodedOk, decoded = pcall(decodeJson, response)
		if not decodedOk or type(decoded) ~= "table" then
			return false, "invalid_response"
		end
		data = decoded
	elseif type(response) ~= "table" then
		return false, "invalid_response"
	end

	-- Descarta el resultado si el módulo cambió mientras la petición estaba en curso.
	if self._destroyed or not self._active or self._generation ~= generation then
		return false, "stale"
	end

	if data.valid ~= true then
		return false, if type(data.message) == "string" then data.message else "invalid"
	end

	self._token = clean
	self:_persistToken(clean)

	if self._validatedToken ~= clean then
		self._validatedToken = clean
		self:_emitSuccess()
	end

	return true, data
end

-- ---------------------------------------------------------------------------
-- Internos
-- ---------------------------------------------------------------------------

function Auth:_loadSession()
	local deps = self._deps
	if type(deps.readFile) ~= "function" then
		return
	end

	local ok, raw = pcall(deps.readFile, self._filePath)
	if not ok or type(raw) ~= "string" or raw == "" then
		return
	end

	local decodedOk, decoded = pcall(decodeJson, raw)
	if not decodedOk or type(decoded) ~= "table" then
		return
	end

	local stored = cleanToken(decoded.token or decoded.key)
	if not stored then
		return
	end

	self._token = stored

	-- Valida en segundo plano para no bloquear Init mientras dura la petición.
	task.spawn(function()
		self:ValidateToken(stored)
	end)
end

function Auth:_persistToken(token: string)
	local deps = self._deps
	if type(deps.writeFile) ~= "function" then
		return false
	end

	local encodedOk, payload = pcall(encodeJson, { token = token })
	if not encodedOk then
		return false
	end

	local ok = pcall(deps.writeFile, self._filePath, payload)
	return ok
end

function Auth:_emitSuccess()
	local callback = self._onSuccess
	if type(callback) ~= "function" then
		return
	end
	local ok, err = pcall(callback)
	if not ok then
		warn("[Redzure/auth] onSuccess falló: " .. tostring(err))
	end
end

return Auth
