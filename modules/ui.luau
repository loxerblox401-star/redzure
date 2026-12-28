--[[
	Redzure — modules/ui.luau

	Interfaz propia con estilo tipo hub (barra lateral, inicio con accesos
	rapidos y paginas) y la paleta de Redzure:
		fondo #121216, rojo #E63946, azul #00B4D8.

	Paginas: HOME, FARM, FRUITS, MOVEMENT, COMBAT, TRAVEL, LOGGER.

	Ciclo de vida (AGENTS.md):
		Init(deps)      movement, hits, logger, travel, farm, fruits, getGuiParent, onClosed.
		Toggle(state)   Muestra u oculta la ventana (nil = invertir).
		Destroy()       Desconecta y elimina el ScreenGui.
]]

local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")

local PALETTE = {
	background = Color3.fromRGB(18, 18, 22),
	surface = Color3.fromRGB(25, 26, 33),
	elevated = Color3.fromRGB(32, 33, 42),
	control = Color3.fromRGB(39, 40, 50),
	line = Color3.fromRGB(58, 60, 72),
	text = Color3.fromRGB(244, 245, 248),
	muted = Color3.fromRGB(143, 147, 160),
	crimson = Color3.fromRGB(230, 57, 70),
	electric = Color3.fromRGB(0, 180, 216),
	green = Color3.fromRGB(94, 214, 162),
}

local DEFAULT_SPEED = 16

local UI = {}
UI.__index = UI

local function create(className: string, props: any?, children: { Instance }?): any
	local instance = Instance.new(className)
	local parent = nil
	if props then
		parent = props.Parent
		for key, value in pairs(props) do
			if key ~= "Parent" then
				(instance :: any)[key] = value
			end
		end
		if parent then
			instance.Parent = parent
		end
	end
	if children then
		for _, child in ipairs(children) do
			child.Parent = instance
		end
	end
	return instance
end

local function disconnect(connection: any)
	if connection then
		pcall(function()
			connection:Disconnect()
		end)
	end
end

local function label(parent: Instance, text: string, size: UDim2, pos: UDim2, color: Color3?, textSize: number?): TextLabel
	return create("TextLabel", {
		Size = size,
		Position = pos,
		BackgroundTransparency = 1,
		Text = text,
		TextColor3 = color or PALETTE.text,
		TextSize = textSize or 12,
		Font = Enum.Font.GothamBold,
		TextXAlignment = Enum.TextXAlignment.Left,
		Parent = parent,
	})
end

function UI.Init(deps: any)
	local self = setmetatable({}, UI)
	deps = deps or {}

	self._deps = deps
	self._movement = deps.movement
	self._hits = deps.hits
	self._logger = deps.logger
	self._travel = deps.travel
	self._farm = deps.farm
	self._fruits = deps.fruits
	self._screenGui = nil
	self._connections = {}
	self._pages = {}
	self._buttons = {}
	self._currentPage = "HOME"
	self._destroyed = false
	self._visible = true
	self._noclip = false
	self._hitNear = false
	self._speed = DEFAULT_SPEED
	self._jump = 50
	self._dragMove = nil
	self._dragEnd = nil
	self._dragHandler = nil

	self:_build()
	if self._movement then
		self._movement:SetWalkSpeed(DEFAULT_SPEED)
	end
	if self._hits then
		self._hits:SetRange(25)
		self._hits:SetDelay(0.4)
	end
	if self._travel then
		self._travel:SetStatusListener(function(text: string)
			self:_setStatus(self._travelStatus, text)
			self:_refreshTravel()
		end)
	end
	if self._farm then
		self._farm:SetStatusListener(function(text: string)
			self:_setStatus(self._farmStatus, text)
		end)
	end
	if self._fruits then
		self._fruits:SetStatusListener(function(text: string)
			self:_setStatus(self._fruitStatus, text)
		end)
	end
	self:_showPage("HOME")
	return self
end

function UI:_track(connection: any)
	table.insert(self._connections, connection)
	return connection
end

function UI:Toggle(state: any)
	if self._destroyed or not self._screenGui then
		return
	end
	local visible
	if state == nil then
		visible = not self._visible
	else
		visible = state == true
	end
	self._visible = visible
	self._screenGui.Enabled = visible
end

function UI:Destroy()
	if self._destroyed then
		return
	end
	self._destroyed = true
	for _, connection in ipairs(self._connections) do
		disconnect(connection)
	end
	table.clear(self._connections)
	disconnect(self._dragMove)
	disconnect(self._dragEnd)
	self._dragMove, self._dragEnd, self._dragHandler = nil, nil, nil
	local logger = self._logger
	if logger and type(logger.IsRecording) == "function" and logger:IsRecording() then
		pcall(function()
			logger:Stop()
		end)
	end
	if self._screenGui then
		pcall(function()
			self._screenGui:Destroy()
		end)
		self._screenGui = nil
	end
	local onClosed = self._deps.onClosed
	self._deps = nil
	if type(onClosed) == "function" then
		pcall(onClosed)
	end
end

function UI:_resolveParent(): Instance?
	if self._deps and type(self._deps.getGuiParent) == "function" then
		local ok, parent = pcall(self._deps.getGuiParent)
		if ok and parent then
			return parent
		end
	end
	local player = Players.LocalPlayer
	return player and player:FindFirstChildOfClass("PlayerGui")
end

-- ---------------------------------------------------------------------------
-- Arrastre de ventana
-- ---------------------------------------------------------------------------

function UI:_startDrag(pointer: any)
	local start = pointer
	if typeof(start) == "Vector3" then
		start = Vector2.new(start.X, start.Y)
	end
	local window = self._window
	local offset = window.AbsolutePosition - start
	disconnect(self._dragMove)
	disconnect(self._dragEnd)
	self._dragHandler = function(input: InputObject)
		if input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch then
			window.Position = UDim2.fromOffset(input.Position.X + offset.X, input.Position.Y + offset.Y)
		end
	end
	self._dragMove = UserInputService.InputChanged:Connect(function(input)
		if self._dragHandler then
			self._dragHandler(input)
		end
	end)
	self._dragEnd = UserInputService.InputEnded:Connect(function(input)
		local t = input.UserInputType
		if t == Enum.UserInputType.MouseButton1 or t == Enum.UserInputType.Touch then
			self:_stopDrag()
		end
	end)
end

function UI:_stopDrag()
	disconnect(self._dragMove)
	disconnect(self._dragEnd)
	self._dragMove, self._dragEnd, self._dragHandler = nil, nil, nil
end

-- ---------------------------------------------------------------------------
-- Controles
-- ---------------------------------------------------------------------------

function UI:_toggle(parent: Instance, y: number, text: string, getter: () -> boolean, setter: (boolean) -> ()): any
	local button = create("TextButton", {
		Name = text,
		Size = UDim2.new(1, -28, 0, 32),
		Position = UDim2.fromOffset(14, y),
		BackgroundColor3 = PALETTE.elevated,
		BorderSizePixel = 0,
		Text = text .. ": OFF",
		TextColor3 = PALETTE.text,
		TextSize = 12,
		Font = Enum.Font.GothamBold,
		AutoButtonColor = false,
		Parent = parent,
	})
	create("UICorner", { CornerRadius = UDim.new(0, 8), Parent = button })
	create("UIStroke", { Color = PALETTE.line, Thickness = 1, Parent = button })
	local handle = {
		button = button,
		refresh = function()
			local on = getter()
			button.Text = text .. (if on then ": ON" else ": OFF")
			button.BackgroundColor3 = if on then PALETTE.crimson else PALETTE.elevated
		end,
	}
	self:_track(button.MouseButton1Click:Connect(function()
		setter(not getter())
		handle.refresh()
	end))
	handle.refresh()
	return handle
end

function UI:_slider(parent: Instance, opts: any): any
	label(parent, opts.title, UDim2.new(1, -90, 0, 16), UDim2.fromOffset(14, opts.y), PALETTE.muted, 10)
	local valueLabel = create("TextLabel", {
		Size = UDim2.fromOffset(80, 16),
		Position = UDim2.new(1, -94, 0, opts.y),
		BackgroundTransparency = 1,
		Text = tostring(opts.value),
		TextColor3 = PALETTE.electric,
		TextSize = 12,
		Font = Enum.Font.Code,
		TextXAlignment = Enum.TextXAlignment.Right,
		Parent = parent,
	})
	local area = create("Frame", {
		Size = UDim2.new(1, -28, 0, 20),
		Position = UDim2.fromOffset(14, opts.y + 18),
		BackgroundTransparency = 1,
		Active = true,
		Parent = parent,
	})
	local track = create("Frame", {
		Size = UDim2.new(1, 0, 0, 5),
		Position = UDim2.new(0, 0, 0.5, -2),
		BackgroundColor3 = PALETTE.control,
		BorderSizePixel = 0,
		Parent = area,
	})
	create("UICorner", { CornerRadius = UDim.new(1, 0), Parent = track })
	local fill = create("Frame", { Size = UDim2.fromScale(0, 1), BackgroundColor3 = PALETTE.electric, BorderSizePixel = 0, Parent = track })
	create("UICorner", { CornerRadius = UDim.new(1, 0), Parent = fill })
	local knob = create("Frame", {
		Size = UDim2.fromOffset(14, 14),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.new(0, 0, 0.5, 0),
		BackgroundColor3 = PALETTE.text,
		BorderSizePixel = 0,
		Parent = area,
	})
	create("UICorner", { CornerRadius = UDim.new(1, 0), Parent = knob })

	local slider = { value = opts.value }
	local function setValue(v: number, fire: boolean)
		v = math.clamp(v, opts.min, opts.max)
		if opts.step then
			v = math.floor(v / opts.step + 0.5) * opts.step
		end
		slider.value = v
		local alpha = (v - opts.min) / (opts.max - opts.min)
		fill.Size = UDim2.fromScale(alpha, 1)
		knob.Position = UDim2.new(alpha, 0, 0.5, 0)
		valueLabel.Text = if opts.format then opts.format(v) else tostring(v)
		if fire and opts.onChange then
			opts.onChange(v)
		end
	end
	slider.setValue = function(v: number)
		setValue(v, false)
	end

	local function fromX(x: number)
		local abs = area.AbsolutePosition
		local width = area.AbsoluteSize.X
		if width <= 0 then
			return
		end
		local alpha = math.clamp((x - abs.X) / width, 0, 1)
		setValue(opts.min + (opts.max - opts.min) * alpha, true)
	end
	self:_track(area.InputBegan:Connect(function(input)
		local t = input.UserInputType
		if t == Enum.UserInputType.MouseButton1 or t == Enum.UserInputType.Touch then
			fromX(input.Position.X)
			disconnect(self._dragMove)
			disconnect(self._dragEnd)
			self._dragMove = UserInputService.InputChanged:Connect(function(move)
				if move.UserInputType == Enum.UserInputType.MouseMovement or move.UserInputType == Enum.UserInputType.Touch then
					fromX(move.Position.X)
				end
			end)
			self._dragEnd = UserInputService.InputEnded:Connect(function(up)
				local ut = up.UserInputType
				if ut == Enum.UserInputType.MouseButton1 or ut == Enum.UserInputType.Touch then
					disconnect(self._dragMove)
					disconnect(self._dragEnd)
					self._dragMove, self._dragEnd = nil, nil
				end
			end)
		end
	end))
	setValue(opts.value, false)
	return slider
end

function UI:_button(parent: Instance, y: number, text: string, onClick: () -> ()): any
	local button = create("TextButton", {
		Size = UDim2.new(1, -28, 0, 32),
		Position = UDim2.fromOffset(14, y),
		BackgroundColor3 = PALETTE.elevated,
		BorderSizePixel = 0,
		Text = text,
		TextColor3 = PALETTE.text,
		TextSize = 12,
		Font = Enum.Font.GothamBold,
		AutoButtonColor = false,
		Parent = parent,
	})
	create("UICorner", { CornerRadius = UDim.new(0, 8), Parent = button })
	local stroke = create("UIStroke", { Color = PALETTE.line, Thickness = 1, Parent = button })
	self:_track(button.MouseButton1Click:Connect(onClick))
	return button, stroke
end

function UI:_setStatus(statusLabel: any, text: string)
	if statusLabel and statusLabel.Parent then
		statusLabel.Text = text
	end
end

-- ---------------------------------------------------------------------------
-- Construccion
-- ---------------------------------------------------------------------------

function UI:_addPage(name: string, title: string, desc: string): Frame
	local page = create("Frame", {
		Name = "Page" .. name,
		Size = UDim2.new(1, 0, 1, 0),
		BackgroundTransparency = 1,
		Visible = false,
		Parent = self._content,
	})
	label(page, title, UDim2.new(1, -24, 0, 24), UDim2.fromOffset(12, 10), PALETTE.text, 16)
	label(page, desc, UDim2.new(1, -24, 0, 14), UDim2.fromOffset(13, 34), PALETTE.muted, 10)
	create("Frame", {
		Size = UDim2.new(1, -24, 0, 2),
		Position = UDim2.fromOffset(12, 54),
		BackgroundColor3 = PALETTE.crimson,
		BorderSizePixel = 0,
		Parent = page,
	})
	local body = create("ScrollingFrame", {
		Size = UDim2.new(1, 0, 1, -60),
		Position = UDim2.fromOffset(0, 60),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ScrollBarThickness = 3,
		ScrollBarImageColor3 = PALETTE.electric,
		CanvasSize = UDim2.new(0, 0, 0, 320),
		Parent = page,
	})
	self._pages[name] = page
	return body
end

function UI:_showPage(name: string)
	if not self._pages[name] then
		return
	end
	self._currentPage = name
	for key, page in pairs(self._pages) do
		page.Visible = key == name
	end
	for key, button in pairs(self._buttons) do
		button.BackgroundColor3 = if key == name then PALETTE.crimson else PALETTE.elevated
		button.TextColor3 = if key == name then PALETTE.text else PALETTE.muted
	end
	if name == "TRAVEL" and self._travel then
		pcall(function()
			self._travel:Refresh()
		end)
		self:_refreshTravel()
	end
	if name == "LOGGER" then
		self:_refreshLogger()
	end
end

function UI:_build()
	local parent = self:_resolveParent()
	if not parent then
		warn("[Redzure/ui] No se encontro PlayerGui")
		return
	end

	local screenGui = create("ScreenGui", {
		Name = "RedzureUI",
		ResetOnSpawn = false,
		IgnoreGuiInset = true,
		DisplayOrder = 100,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		Enabled = true,
		Parent = parent,
	})
	self._screenGui = screenGui

	local window = create("Frame", {
		Name = "Window",
		Size = UDim2.fromOffset(780, 480),
		Position = UDim2.fromOffset(80, 60),
		BackgroundColor3 = PALETTE.background,
		BorderSizePixel = 0,
		Active = true,
		Parent = screenGui,
	})
	create("UICorner", { CornerRadius = UDim.new(0, 14), Parent = window })
	create("UIStroke", { Color = PALETTE.line, Thickness = 1, Transparency = 0.15, Parent = window })
	create("UIGradient", { Color = ColorSequence.new(PALETTE.surface, PALETTE.background), Rotation = 90, Parent = window })
	self._window = window

	-- Barra superior
	local top = create("Frame", {
		Name = "TopBar",
		Size = UDim2.new(1, 0, 0, 52),
		BackgroundColor3 = PALETTE.surface,
		BorderSizePixel = 0,
		Active = true,
		Parent = window,
	})
	local mark = create("Frame", {
		Size = UDim2.fromOffset(28, 28),
		Position = UDim2.fromOffset(14, 12),
		BackgroundColor3 = PALETTE.crimson,
		BorderSizePixel = 0,
		Parent = top,
	})
	create("UICorner", { CornerRadius = UDim.new(0, 8), Parent = mark })
	label(mark, "R", UDim2.fromScale(1, 1), UDim2.fromOffset(0, 0), PALETTE.text, 16).TextXAlignment = Enum.TextXAlignment.Center
	label(top, "REDZURE", UDim2.fromOffset(120, 20), UDim2.fromOffset(52, 7), PALETTE.text, 16)
	label(top, "BLOX FRUITS  /  OWN RECIPE", UDim2.fromOffset(260, 14), UDim2.fromOffset(53, 28), PALETTE.muted, 9)
	create("Frame", {
		Size = UDim2.new(1, 0, 0, 2),
		Position = UDim2.new(0, 0, 1, -1),
		BackgroundColor3 = PALETTE.crimson,
		BorderSizePixel = 0,
		Parent = top,
	})
	local close = create("TextButton", {
		Name = "CloseButton",
		Size = UDim2.fromOffset(30, 30),
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -8, 0.5, 0),
		BackgroundTransparency = 1,
		Text = "x",
		TextColor3 = PALETTE.muted,
		TextSize = 15,
		Font = Enum.Font.GothamBold,
		AutoButtonColor = false,
		Parent = top,
	})
	local minimize = create("TextButton", {
		Name = "MinimizeButton",
		Size = UDim2.fromOffset(30, 30),
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -40, 0.5, 0),
		BackgroundTransparency = 1,
		Text = "-",
		TextColor3 = PALETTE.muted,
		TextSize = 15,
		Font = Enum.Font.GothamBold,
		AutoButtonColor = false,
		Parent = top,
	})
	self:_track(top.InputBegan:Connect(function(input)
		local t = input.UserInputType
		if t == Enum.UserInputType.MouseButton1 or t == Enum.UserInputType.Touch then
			self:_startDrag(input.Position)
		end
	end))
	self:_track(close.MouseButton1Click:Connect(function()
		self:Destroy()
	end))
	self:_track(minimize.MouseButton1Click:Connect(function()
		self:Toggle(false)
	end))

	-- Barra lateral
	local sidebar = create("Frame", {
		Name = "Sidebar",
		Size = UDim2.new(0, 150, 1, -52),
		Position = UDim2.fromOffset(0, 52),
		BackgroundColor3 = PALETTE.surface,
		BackgroundTransparency = 0.35,
		BorderSizePixel = 0,
		Parent = window,
	})
	local pages = {
		{ key = "HOME", text = "HOME" },
		{ key = "FARM", text = "FARM" },
		{ key = "FRUITS", text = "FRUITS" },
		{ key = "MOVEMENT", text = "MOVEMENT" },
		{ key = "COMBAT", text = "COMBAT" },
		{ key = "TRAVEL", text = "TRAVEL" },
		{ key = "LOGGER", text = "LOGGER" },
	}
	for i, item in ipairs(pages) do
		local b = create("TextButton", {
			Name = "Nav" .. item.key,
			Size = UDim2.new(1, -20, 0, 34),
			Position = UDim2.fromOffset(10, 12 + (i - 1) * 40),
			BackgroundColor3 = PALETTE.elevated,
			BorderSizePixel = 0,
			Text = item.text,
			TextColor3 = PALETTE.muted,
			TextSize = 11,
			Font = Enum.Font.GothamBlack,
			AutoButtonColor = false,
			Parent = sidebar,
		})
		create("UICorner", { CornerRadius = UDim.new(0, 8), Parent = b })
		self._buttons[item.key] = b
		self:_track(b.MouseButton1Click:Connect(function()
			self:_showPage(item.key)
		end))
	end

	-- Contenido
	local content = create("Frame", {
		Name = "Content",
		Size = UDim2.new(1, -150, 1, -52),
		Position = UDim2.fromOffset(150, 52),
		BackgroundTransparency = 1,
		Parent = window,
	})
	self._content = content

	-- HOME ------------------------------------------------------------------
	local home = create("Frame", {
		Name = "PageHOME",
		Size = UDim2.new(1, 0, 1, 0),
		BackgroundTransparency = 1,
		Visible = false,
		Parent = content,
	})
	self._pages.HOME = home
	label(home, "WELCOME TO", UDim2.fromOffset(200, 14), UDim2.fromOffset(30, 34), PALETTE.muted, 10)
	label(home, "REDZURE", UDim2.fromOffset(400, 40), UDim2.fromOffset(28, 48), PALETTE.text, 34)
	label(home, "Everything. Own recipe.", UDim2.fromOffset(400, 16), UDim2.fromOffset(30, 92), PALETTE.electric, 12)
	label(home, "Farm  -  Travel  -  Fruits  -  Movement  -  Logger", UDim2.fromOffset(500, 14), UDim2.fromOffset(30, 112), PALETTE.muted, 10)
	label(home, "Q U I C K   T A B S", UDim2.fromOffset(200, 14), UDim2.fromOffset(30, 156), PALETTE.muted, 10)
	local quick = {
		{ key = "FARM", text = "FARM", desc = "Level, materials, items" },
		{ key = "FRUITS", text = "FRUITS", desc = "Pick up dropped fruits" },
		{ key = "MOVEMENT", text = "MOVEMENT", desc = "Noclip, speed, jump" },
		{ key = "COMBAT", text = "COMBAT", desc = "Hit near mobs" },
		{ key = "TRAVEL", text = "TRAVEL", desc = "Islands and boat" },
		{ key = "LOGGER", text = "LOGGER", desc = "Record remotes and log" },
	}
	for i, item in ipairs(quick) do
		local col = (i - 1) % 2
		local row = math.floor((i - 1) / 2)
		local card = create("TextButton", {
			Size = UDim2.fromOffset(270, 56),
			Position = UDim2.fromOffset(30 + col * 290, 180 + row * 68),
			BackgroundColor3 = PALETTE.elevated,
			BorderSizePixel = 0,
			Text = "",
			AutoButtonColor = false,
			Parent = home,
		})
		create("UICorner", { CornerRadius = UDim.new(0, 10), Parent = card })
		create("UIStroke", { Color = PALETTE.line, Thickness = 1, Parent = card })
		label(card, item.text, UDim2.new(1, -16, 0, 18), UDim2.fromOffset(12, 8), PALETTE.text, 13)
		label(card, item.desc, UDim2.new(1, -16, 0, 14), UDim2.fromOffset(12, 30), PALETTE.muted, 10)
		self:_track(card.MouseButton1Click:Connect(function()
			self:_showPage(item.key)
		end))
	end

	-- FARM ------------------------------------------------------------------
	local farm = self:_addPage("FARM", "FARM", "Level, material, mastery")
	if self._farm then
		self:_toggle(farm, 10, "AUTO FARM", function()
			return self._farm:IsRunning()
		end, function(v)
			self._farm:Toggle(v)
		end)
		self:_toggle(farm, 52, "BRING FRUIT", function()
			return self._farm:GetBringFruit()
		end, function(v)
			self._farm:SetBringFruit(v)
		end)
		self:_toggle(farm, 94, "CASTLE", function()
			return self._farm:GetCastle()
		end, function(v)
			self._farm:SetCastle(v)
		end)
		self:_toggle(farm, 136, "EXP", function()
			return self._farm:GetExp()
		end, function(v)
			self._farm:SetExp(v)
		end)
		self:_toggle(farm, 178, "MATERIALS", function()
			return self._farm:GetMaterials()
		end, function(v)
			self._farm:SetMaterials(v)
		end)
		local modes = { "style", "sword", "gun" }
		local modeButton, modeStroke = self:_button(farm, 220, "ARMA: STYLE", function() end)
		local modeIndex = 1
		for i, m in ipairs(modes) do
			if m == self._farm:GetWeaponMode() then
				modeIndex = i
			end
		end
		modeButton.Text = "ARMA: " .. string.upper(modes[modeIndex])
		self:_track(modeButton.MouseButton1Click:Connect(function()
			modeIndex = modeIndex % #modes + 1
			self._farm:SetWeaponMode(modes[modeIndex])
			modeButton.Text = "ARMA: " .. string.upper(modes[modeIndex])
		end))
		self._farmStatus = label(farm, "", UDim2.new(1, -28, 0, 30), UDim2.fromOffset(14, 262), PALETTE.muted, 10)
		farm.CanvasSize = UDim2.new(0, 0, 0, 310)
	end

	-- FRUITS ----------------------------------------------------------------
	local fruits = self:_addPage("FRUITS", "FRUITS", "Pick up dropped fruits")
	if self._fruits then
		self:_toggle(fruits, 10, "AUTO FRUTAS", function()
			return self._fruits:IsRunning()
		end, function(v)
			self._fruits:Toggle(v)
		end)
		self._fruitStatus = label(fruits, "Recoge frutas del suelo y vuelve a tu sitio.", UDim2.new(1, -28, 0, 30), UDim2.fromOffset(14, 54), PALETTE.muted, 10)
		fruits.CanvasSize = UDim2.new(0, 0, 0, 100)
	end

	-- MOVEMENT --------------------------------------------------------------
	local movement = self:_addPage("MOVEMENT", "MOVEMENT", "Noclip, speed, jump")
	if self._movement then
		self:_toggle(movement, 10, "NOCLIP", function()
			return self._noclip
		end, function(v)
			self._noclip = v
			self._movement:Toggle(v)
		end)
		self:_slider(movement, {
			title = "VELOCIDAD (16 o 100-500)",
			y = 54,
			min = 16,
			max = 500,
			step = 1,
			value = DEFAULT_SPEED,
			format = function(v: number): string
				return string.format("%d", math.floor(v + 0.5))
			end,
			onChange = function(v: number)
				self._movement:SetWalkSpeed(v)
			end,
		})
		self:_slider(movement, {
			title = "SALTO (50-500)",
			y = 104,
			min = 50,
			max = 500,
			step = 5,
			value = 50,
			format = function(v: number): string
				return string.format("%d", math.floor(v + 0.5))
			end,
			onChange = function(v: number)
				self._movement:SetJumpPower(v)
			end,
		})
	end

	-- COMBAT ----------------------------------------------------------------
	local combat = self:_addPage("COMBAT", "COMBAT", "Hit near mobs")
	if self._hits then
		self:_toggle(combat, 10, "HIT NEAR", function()
			return self._hitNear
		end, function(v)
			self._hitNear = v
			self._hits:Toggle(v)
		end)
		self:_slider(combat, {
			title = "RANGO DE GOLPE (5-100)",
			y = 54,
			min = 5,
			max = 100,
			step = 1,
			value = 25,
			format = function(v: number): string
				return string.format("%d studs", math.floor(v + 0.5))
			end,
			onChange = function(v: number)
				self._hits:SetRange(v)
			end,
		})
		self:_slider(combat, {
			title = "DELAY MINIMO (0.4-2 s)",
			y = 104,
			min = 0.4,
			max = 2,
			step = 0.05,
			value = 0.4,
			format = function(v: number): string
				return string.format("%.2f s", v)
			end,
			onChange = function(v: number)
				self._hits:SetDelay(v)
			end,
		})
	end

	-- TRAVEL ----------------------------------------------------------------
	local travel = self:_addPage("TRAVEL", "TRAVEL", "Islands and boat")
	if self._travel then
		local ids = {}
		local islands = self._travel:GetIslands()
		for _, island in ipairs(islands) do
			table.insert(ids, island.id)
		end
		if #ids == 0 then
			ids = { "Default" }
		end
		local destIndex = 1
		local function findIndex(id: any): number
			for i, v in ipairs(ids) do
				if v == id then
					return i
				end
			end
			return 1
		end
		destIndex = findIndex(self._travel:GetDestination())
		local function islandName(id: string): string
			for _, island in ipairs(self._travel:GetIslands()) do
				if island.id == id then
					return island.name
				end
			end
			return id
		end
		local destButton = self:_button(travel, 10, "DESTINO: " .. islandName(ids[destIndex]), function() end)
		destButton.Text = "DESTINO: " .. islandName(ids[destIndex])
		self:_track(destButton.MouseButton1Click:Connect(function()
			destIndex = destIndex % #ids + 1
			self._travel:SetDestination(ids[destIndex])
			destButton.Text = "DESTINO: " .. islandName(ids[destIndex])
		end))
		self:_slider(travel, {
			title = "VELOCIDAD A PIE (100-500)",
			y = 52,
			min = 100,
			max = 500,
			step = 5,
			value = self._travel:GetWalkSpeed(),
			format = function(v: number): string
				return string.format("%d", math.floor(v + 0.5))
			end,
			onChange = function(v: number)
				self._travel:SetWalkSpeed(v)
			end,
		})
		self:_slider(travel, {
			title = "VELOCIDAD EN BARCO (100-500)",
			y = 102,
			min = 100,
			max = 500,
			step = 5,
			value = self._travel:GetBoatSpeed(),
			format = function(v: number): string
				return string.format("%d", math.floor(v + 0.5))
			end,
			onChange = function(v: number)
				self._travel:SetBoatSpeed(v)
			end,
		})
		local goButton, goStroke = self:_button(travel, 154, "VIAJAR", function() end)
		self._travelGo = goButton
		self._travelGoStroke = goStroke
		self:_track(goButton.MouseButton1Click:Connect(function()
			if self._travel:IsRunning() then
				self._travel:Toggle(false)
			else
				pcall(function()
					self._travel:Refresh()
				end)
				self._travel:Toggle(true)
			end
			self:_refreshTravel()
		end))
		self._travelStatus = label(travel, "", UDim2.new(1, -28, 0, 40), UDim2.fromOffset(14, 196), PALETTE.muted, 10)
		self._travelStatus.TextWrapped = true
		self._travelStatus.TextYAlignment = Enum.TextYAlignment.Top
		travel.CanvasSize = UDim2.new(0, 0, 0, 250)
		pcall(function()
			self._travelStatus.Text = self._travel:PlanPreview()
		end)
	end

	-- LOGGER ----------------------------------------------------------------
	local loggerPage = self:_addPage("LOGGER", "LOGGER", "Record remotes and log")
	if self._logger then
		self._loggerButton, self._loggerStroke = self:_button(loggerPage, 10, "INICIAR REGISTRO", function()
			if self._logger:IsRecording() then
				self._logger:Stop()
			else
				self._logger:Start()
			end
			self:_refreshLogger()
		end)
		self:_button(loggerPage, 52, "COPIAR LOG", function()
			local ok = pcall(function()
				setclipboard(self._logger:GetLog())
			end)
			if self._loggerStatus then
				self._loggerStatus.Text = if ok then "Log copiado al portapapeles." else "No se pudo copiar el log."
			end
		end)
		self._loggerStatus = label(loggerPage, "", UDim2.new(1, -28, 0, 30), UDim2.fromOffset(14, 96), PALETTE.muted, 10)
		loggerPage.CanvasSize = UDim2.new(0, 0, 0, 140)
		self:_refreshLogger()
	end
end

function UI:_refreshTravel()
	if not self._travelGo then
		return
	end
	local running = self._travel and self._travel:IsRunning()
	self._travelGo.Text = if running then "DETENER VIAJE" else "VIAJAR"
	self._travelGo.BackgroundColor3 = if running then PALETTE.crimson else PALETTE.elevated
	if self._travelGoStroke then
		self._travelGoStroke.Color = if running then PALETTE.crimson else PALETTE.line
	end
	if self._travelStatus and self._travel and not running then
		self._travelStatus.Text = self._travel:PlanPreview()
	end
end

function UI:_refreshLogger()
	if not self._loggerButton or not self._logger then
		return
	end
	local recording = self._logger:IsRecording()
	self._loggerButton.Text = if recording then "DETENER REGISTRO" else "INICIAR REGISTRO"
	self._loggerButton.BackgroundColor3 = if recording then PALETTE.crimson else PALETTE.elevated
end

return UI
