--[[
	Redzure — modules/netwatch.luau

	Un solo hook de __namecall compartido por todos los modulos. Algunos
	ejecutores solo permiten un hook por metodo; con esto, logger y hits
	escuchan FireServer/InvokeServer sin pisarse.

	Uso:
		local watch = netwatch:Watch(nil, function(remote, method, ...)
			-- ...
		end)
		watch.Disconnect()

	Ciclo de vida (AGENTS.md):
		Init(deps)   Sin dependencias obligatorias.
		Watch(remote, callback)  remote nil = todos los remotos.
		Destroy()    Desconecta todo, quita el hook y libera referencias.
]]

local NetWatch = {}
NetWatch.__index = NetWatch

function NetWatch.Init(deps: any)
	local self = setmetatable({}, NetWatch)
	deps = deps or {}

	self._watchers = {}
	self._hookInstalled = false
	self._original = nil
	self._destroyed = false
	self._available = type(hookmetamethod) == "function" and type(getnamecallmethod) == "function"

	return self
end

function NetWatch:IsAvailable(): boolean
	if self._destroyed then
		return false
	end
	return self._hookInstalled or self._available
end

function NetWatch:_dispatch(target: Instance, method: string, ...: any)
	local snapshot = table.clone(self._watchers)
	for _, entry in ipairs(snapshot) do
		if entry.connected and (entry.remote == nil or entry.remote == target) then
			pcall(entry.callback, target, method, ...)
		end
	end
end

function NetWatch:_ensureHook(): boolean
	if self._hookInstalled then
		return true
	end
	if self._destroyed or not self._available then
		return false
	end

	local netwatch = self
	local original
	local ok, result = pcall(function()
		original = hookmetamethod(game, "__namecall", function(target, ...)
			local method = getnamecallmethod()
			if method == "FireServer" or method == "InvokeServer" then
				netwatch:_dispatch(target, method, ...)
			end
			return original(target, ...)
		end)
	end)

	if ok and type(original) == "function" then
		self._original = original
		self._hookInstalled = true
		return true
	end
	return false
end

-- remote == nil escucha todos los remotos. Devuelve un objeto con Disconnect().
function NetWatch:Watch(remote: Instance?, callback: (Instance, string, ...any) -> ()): any
	if self._destroyed or type(callback) ~= "function" then
		return nil
	end
	if not self:_ensureHook() then
		return nil
	end

	local entry = { remote = remote, callback = callback, connected = true }
	table.insert(self._watchers, entry)
	local netwatch = self

	return {
		Disconnect = function()
			if not entry.connected then
				return
			end
			entry.connected = false
			for index, item in ipairs(netwatch._watchers) do
				if item == entry then
					table.remove(netwatch._watchers, index)
					break
				end
			end
		end,
	}
end

function NetWatch:Destroy()
	if self._destroyed then
		return
	end
	self._destroyed = true

	for _, entry in ipairs(self._watchers) do
		entry.connected = false
	end
	table.clear(self._watchers)

	if self._hookInstalled and self._original then
		local original = self._original
		self._original = nil
		self._hookInstalled = false
		pcall(function()
			hookmetamethod(game, "__namecall", original)
		end)
	end
end

return NetWatch
