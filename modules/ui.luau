--[[
	Redzure — modules/ui.luau

	Ventana flotante arrastrable (ScreenGui) con la identidad visual Redzure:
		fondo oscuro mate #121216, rojo carmesí #E63946, azul eléctrico #00B4D8.

	Contenido:
		- Botón Noclip ON/OFF  -> movement:Toggle(state)
		- Slider de velocidad  -> movement:SetWalkSpeed(100..500)
		- Botón Hit Near ON/OFF -> hits:Toggle(state)
		- Slider de rango      -> hits:SetRange(5..100)
		- Slider de delay      -> hits:SetDelay(0.4..2)
		- Botón INICIAR/TERMINAR REGISTRO -> logger:Start()/Stop()
		- Botón COPIAR LOG     -> copia el registro (o lo guarda en redzure_log.txt)
		- Botón X               -> UI:Destroy() y callback onClosed

	Ciclo de vida (AGENTS.md):
		Init(deps)      Crea la interfaz. deps.movement es obligatorio; deps.hits, deps.logger y deps.onClosed son opcionales.
		Toggle(state)   Muestra u oculta la ventana (nil = invertir).
		Destroy()       Desconecta input/eventos y elimina el ScreenGui.
]]

local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")

local PALETTE = {
	background = Color3.fromRGB(18, 18, 22), -- #121216
	surface = Color3.fromRGB(25, 26, 33),
	elevated = Color3.fromRGB(32, 33, 42),
	control = Color3.fromRGB(39, 40, 50),
	controlHover = Color3.fromRGB(49, 51, 62),
	line = Color3.fromRGB(58, 60, 72),
	text = Color3.fromRGB(244, 245, 248),
	muted = Color3.fromRGB(143, 147, 160),
	crimson = Color3.fromRGB(230, 57, 70), -- #E63946
	electric = Color3.fromRGB(0, 180, 216), -- #00B4D8
	green = Color3.fromRGB(94, 214, 162),
}

local MIN_SPEED = 100
local MAX_SPEED = 500
local DEFAULT_SPEED = 16

local UI = {}
UI.__index = UI

local function create(className: string, props: { [string]: any }?, children: { Instance }?): any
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

local function isPointerDown(input: InputObject): boolean
	local inputType = input.UserInputType
	return inputType == Enum.UserInputType.MouseButton1 or inputType == Enum.UserInputType.Touch
end

local function isPointerMove(input: InputObject): boolean
	local inputType = input.UserInputType
	return inputType == Enum.UserInputType.MouseMovement or inputType == Enum.UserInputType.Touch
end

-- ---------------------------------------------------------------------------
-- Ciclo de vida
-- ---------------------------------------------------------------------------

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
	self._recording = false
	self._screenGui = nil
	self._connections = {}
	self._dragMoveConnection = nil
	self._dragEndConnection = nil
	self._dragOnChanged = nil
	self._speed = MIN_SPEED
	self._noclip = false
	self._hitNear = false
	self._visible = true
	self._destroyed = false

	-- Panel TRAVEL
	self._travelWindow = nil
	self._travelVisible = false

	-- Panel FARM
	self._farmWindow = nil
	self._farmVisible = false
	self._farmGoButton = nil
	self._farmGoStroke = nil
	self._farmStatusLabel = nil
	self._farmWeaponSelector = nil
	self._farmBringButton = nil
	self._farmCastleButton = nil
	self._farmExpButton = nil
	self._farmMaterialsButton = nil
	self._farmFruitsButton = nil
	self._destSelector = nil
	self._travelWalkSlider = nil
	self._travelBoatSlider = nil
	self._travelStatusLabel = nil
	self._travelGoButton = nil
	self._travelGoStroke = nil
	self._travelButton = nil

	-- Minimizar / mover
	self._minimized = false
	self._minimizeButton = nil
	self._ball = nil
	self._ballMoved = false

	self:_build()
	self:_refreshNoclipButton()
	self:_refreshHitButton()
	self:_refreshRecordButton()
	-- Al entrar: velocidad por defecto del juego (16); el slider parte en 100
	-- y solo aplica cuando el usuario lo mueve.
	if self._movement then
		self._movement:SetWalkSpeed(DEFAULT_SPEED)
	end
	self:_applySpeedVisual(self._speed)
	if self._hits then
		self._hits:SetRange(if self._rangeSlider then self._rangeSlider.value else 25)
		self._hits:SetDelay(if self._delaySlider then self._delaySlider.value else 0.4)
	end
	if self._travel then
		self._travel:SetStatusListener(function(text: string)
			self:_onTravelStatus(text)
		end)
		self:_refreshTravelControls()
	end
	if self._farm then
		self._farm:SetStatusListener(function(text: string)
			self:_onFarmStatus(text)
		end)
		self:_refreshFarmControls()
	end
	if self._fruits then
		self._fruits:SetStatusListener(function(text: string)
			self:_onFarmStatus(text)
		end)
	end

	return self
end

-- state == nil invierte la visibilidad de la ventana.
function UI:Toggle(state: any)
	if self._destroyed or not self._screenGui then
		return
	end

	if state == nil then
		self._visible = not self._visible
	else
		self._visible = state == true
	end
	self._screenGui.Enabled = self._visible
end

function UI:Destroy()
	if self._destroyed then
		return
	end
	self._destroyed = true

	self:_stopPointerDrag()

	for _, connection in ipairs(self._connections) do
		disconnect(connection)
	end
	table.clear(self._connections)

	if self._screenGui then
		self._screenGui:Destroy()
		self._screenGui = nil
	end

	local deps = self._deps
	self._deps = nil
	self._movement = nil
	self._hits = nil
	self._logger = nil
	self._travel = nil
	self._farm = nil
	self._travelWindow = nil
	self._farmWindow = nil
	self._destSelector = nil
	self._travelWalkSlider = nil
	self._travelBoatSlider = nil
	self._travelStatusLabel = nil
	self._travelGoButton = nil
	self._travelGoStroke = nil
	self._recordButton = nil
	self._recordStroke = nil
	self._copyButton = nil
	self._main = nil
	self._titleBar = nil
	self._toggleButton = nil
	self._toggleStroke = nil
	self._hitButton = nil
	self._hitStroke = nil
	self._rangeSlider = nil
	self._delaySlider = nil
	self._closeButton = nil
	self._speedLabel = nil
	self._sliderArea = nil
	self._sliderFill = nil
	self._sliderKnob = nil
	self._minimizeButton = nil
	self._ball = nil
	self._minimized = false
	self._ballMoved = false

	local onClosed = deps and deps.onClosed
	if type(onClosed) == "function" then
		local ok, err = pcall(onClosed)
		if not ok then
			warn("[Redzure/ui] onClosed falló: " .. tostring(err))
		end
	end
end

-- ---------------------------------------------------------------------------
-- Construcción de la interfaz
-- ---------------------------------------------------------------------------

function UI:_resolveParent(): Instance?
	-- 1) Adaptador inyectado: deps.getGuiParent()
	local getGuiParent = self._deps.getGuiParent
	if type(getGuiParent) == "function" then
		local ok, result = pcall(getGuiParent)
		if ok and result then
			return result
		end
	end

	-- 2) Parent explícito en deps (útil en pruebas)
	local parent = self._deps.parent
	if parent then
		return parent
	end

	-- 3) Respaldo: PlayerGui del jugador local
	local player = Players.LocalPlayer
	if not player then
		return nil
	end
	local playerGui = player:FindFirstChildOfClass("PlayerGui")
	if not playerGui then
		local ok, result = pcall(function()
			return player:WaitForChild("PlayerGui", 5)
		end)
		playerGui = if ok then result else nil
	end
	return playerGui
end

function UI:_track(connection: any): any
	table.insert(self._connections, connection)
	return connection
end

function UI:_styleButton(button: TextButton)
	button.AutoButtonColor = false
	local idleColor = button.BackgroundColor3
	local stroke = button:FindFirstChildOfClass("UIStroke")
	if stroke and stroke.Color == PALETTE.electric then
		stroke.Color = PALETTE.line
	end
	self:_track(button.MouseEnter:Connect(function()
		if not self._destroyed and button.BackgroundColor3 ~= PALETTE.crimson then
			button.BackgroundColor3 = PALETTE.controlHover
			if stroke then
				stroke.Color = PALETTE.electric
			end
		end
	end))
	self:_track(button.MouseLeave:Connect(function()
		if not self._destroyed and button.BackgroundColor3 == PALETTE.controlHover then
			button.BackgroundColor3 = idleColor
			if stroke then
				stroke.Color = PALETTE.line
			end
		end
	end))
end

function UI:_build()
	local parent = self:_resolveParent()
	if not parent then
		warn("[Redzure/ui] No se encontró PlayerGui; la interfaz no se creó.")
		return
	end

	local screenGui = create("ScreenGui", {
		Name = "RedzureUI",
		ResetOnSpawn = false,
		IgnoreGuiInset = true,
		DisplayOrder = 100,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		Enabled = true,
	})
	screenGui.Parent = parent
	self._screenGui = screenGui

	-- Ventana principal -----------------------------------------------------
	local main = create("Frame", {
		Name = "Window",
		Size = UDim2.fromOffset(320, 398),
		Position = UDim2.fromOffset(60, 60),
		BackgroundColor3 = PALETTE.background,
		BorderSizePixel = 0,
		ClipsDescendants = true,
		Active = true,
	})
	create("UICorner", { CornerRadius = UDim.new(0, 14), Parent = main })
	create("UIStroke", {
		Color = PALETTE.line,
		Thickness = 1,
		Transparency = 0.12,
		Parent = main,
	})
	create("UIGradient", {
		Color = ColorSequence.new(PALETTE.surface, PALETTE.background),
		Rotation = 90,
		Parent = main,
	})
	main.Parent = screenGui
	self._main = main

	-- Barra de título (zona de arrastre) ------------------------------------
	local titleBar = create("Frame", {
		Name = "TitleBar",
		Size = UDim2.new(1, 0, 0, 50),
		Position = UDim2.fromOffset(0, 0),
		BackgroundColor3 = PALETTE.surface,
		BorderSizePixel = 0,
		Active = true,
		Parent = main,
	})
	create("Frame", {
		Name = "BrandMark",
		Size = UDim2.fromOffset(28, 28),
		Position = UDim2.fromOffset(14, 10),
		BackgroundColor3 = PALETTE.crimson,
		BorderSizePixel = 0,
		Parent = titleBar,
	})
	local brandMark = titleBar:FindFirstChild("BrandMark")
	create("UICorner", { CornerRadius = UDim.new(0, 8), Parent = brandMark })
	create("TextLabel", {
		Name = "BrandLetter",
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		Text = "R",
		TextColor3 = PALETTE.text,
		TextSize = 17,
		Font = Enum.Font.GothamBlack,
		Parent = brandMark,
	})
	create("TextLabel", {
		Name = "Title",
		Size = UDim2.new(1, -164, 0, 22),
		Position = UDim2.fromOffset(52, 5),
		BackgroundTransparency = 1,
		Text = "REDZURE",
		TextColor3 = PALETTE.text,
		TextSize = 16,
		Font = Enum.Font.GothamBlack,
		TextXAlignment = Enum.TextXAlignment.Left,
		Parent = titleBar,
	})
	create("TextLabel", {
		Name = "Subtitle",
		Size = UDim2.new(1, -164, 0, 14),
		Position = UDim2.fromOffset(53, 27),
		BackgroundTransparency = 1,
		Text = "CLIENT  /  FIELD CONSOLE",
		TextColor3 = PALETTE.muted,
		TextSize = 9,
		Font = Enum.Font.Code,
		TextXAlignment = Enum.TextXAlignment.Left,
		Parent = titleBar,
	})
	local livePill = create("Frame", {
		Name = "LivePill",
		Size = UDim2.fromOffset(42, 20),
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -72, 0.5, 0),
		BackgroundColor3 = PALETTE.elevated,
		BorderSizePixel = 0,
		Parent = titleBar,
	})
	create("UICorner", { CornerRadius = UDim.new(1, 0), Parent = livePill })
	create("Frame", {
		Name = "LiveDot",
		Size = UDim2.fromOffset(6, 6),
		Position = UDim2.fromOffset(7, 7),
		BackgroundColor3 = PALETTE.green,
		BorderSizePixel = 0,
		Parent = livePill,
	})
	create("UICorner", { CornerRadius = UDim.new(1, 0), Parent = livePill.LiveDot })
	create("TextLabel", {
		Name = "LiveText",
		Size = UDim2.fromOffset(25, 20),
		Position = UDim2.fromOffset(15, 0),
		BackgroundTransparency = 1,
		Text = "LIVE",
		TextColor3 = PALETTE.green,
		TextSize = 9,
		Font = Enum.Font.Code,
		Parent = livePill,
	})
	create("Frame", {
		Name = "Divider",
		Size = UDim2.new(1, 0, 0, 2),
		Position = UDim2.new(0, 0, 1, -1),
		BackgroundColor3 = Color3.new(1, 1, 1),
		BorderSizePixel = 0,
		Parent = titleBar,
	})
	create("UIGradient", {
		Color = ColorSequence.new({
			ColorSequenceKeypoint.new(0, PALETTE.crimson),
			ColorSequenceKeypoint.new(0.42, PALETTE.electric),
			ColorSequenceKeypoint.new(1, PALETTE.electric),
		}),
		Parent = titleBar.Divider,
	})
	self._titleBar = titleBar

	local closeButton = create("TextButton", {
		Name = "CloseButton",
		Size = UDim2.fromOffset(28, 30),
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -6, 0.5, 0),
		BackgroundTransparency = 1,
		Text = "×",
		TextColor3 = PALETTE.muted,
		TextSize = 16,
		Font = Enum.Font.GothamBold,
		AutoButtonColor = false,
		Parent = titleBar,
	})
	self._closeButton = closeButton

	local minimizeButton = create("TextButton", {
		Name = "MinimizeButton",
		Size = UDim2.fromOffset(28, 30),
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -40, 0.5, 0),
		BackgroundTransparency = 1,
		Text = "-",
		TextColor3 = PALETTE.muted,
		TextSize = 16,
		Font = Enum.Font.GothamBold,
		AutoButtonColor = false,
		Parent = titleBar,
	})
	self._minimizeButton = minimizeButton

	-- Botón Noclip ----------------------------------------------------------
	local toggleButton = create("TextButton", {
		Name = "NoclipToggle",
		Size = UDim2.new(1, -28, 0, 32),
		Position = UDim2.fromOffset(14, 60),
		BackgroundColor3 = PALETTE.elevated,
		BorderSizePixel = 0,
		Text = "NOCLIP: OFF",
		TextColor3 = PALETTE.text,
		TextSize = 13,
		Font = Enum.Font.GothamBold,
		AutoButtonColor = false,
		Parent = main,
	})
	create("UICorner", { CornerRadius = UDim.new(0, 9), Parent = toggleButton })
	local toggleStroke = create("UIStroke", {
		Color = PALETTE.line,
		Thickness = 1,
		Parent = toggleButton,
	})
	self._toggleButton = toggleButton
	self._toggleStroke = toggleStroke

	-- Cabecera de velocidad -------------------------------------------------
	create("TextLabel", {
		Name = "SpeedTitle",
		Size = UDim2.fromOffset(180, 16),
		Position = UDim2.fromOffset(14, 104),
		BackgroundTransparency = 1,
		Text = string.format("VELOCIDAD (%d-%d)", MIN_SPEED, MAX_SPEED),
		TextColor3 = PALETTE.muted,
		TextSize = 12,
		Font = Enum.Font.GothamBold,
		TextXAlignment = Enum.TextXAlignment.Left,
		Parent = main,
	})
	local speedLabel = create("TextLabel", {
		Name = "SpeedValue",
		Size = UDim2.fromOffset(90, 20),
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -14, 0, 102),
		BackgroundTransparency = 1,
		Text = tostring(DEFAULT_SPEED),
		TextColor3 = PALETTE.electric,
		TextSize = 16,
		Font = Enum.Font.Code,
		TextXAlignment = Enum.TextXAlignment.Right,
		Parent = main,
	})
	self._speedLabel = speedLabel

	-- Slider de velocidad ---------------------------------------------------
	local sliderArea = create("Frame", {
		Name = "SpeedSlider",
		Size = UDim2.new(1, -28, 0, 22),
		Position = UDim2.fromOffset(14, 126),
		BackgroundTransparency = 1,
		Active = true,
		Parent = main,
	})
	local track = create("Frame", {
		Name = "Track",
		Size = UDim2.new(1, 0, 0, 6),
		Position = UDim2.new(0, 0, 0.5, -3),
		BackgroundColor3 = PALETTE.control,
		BorderSizePixel = 0,
		Parent = sliderArea,
	})
	create("UICorner", { CornerRadius = UDim.new(1, 0), Parent = track })
	local fill = create("Frame", {
		Name = "Fill",
		Size = UDim2.fromScale(0, 1),
		Position = UDim2.fromOffset(0, 0),
		BackgroundColor3 = PALETTE.electric,
		BorderSizePixel = 0,
		Parent = track,
	})
	create("UICorner", { CornerRadius = UDim.new(1, 0), Parent = fill })
	local knob = create("Frame", {
		Name = "Knob",
		Size = UDim2.fromOffset(16, 16),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.new(0, 0, 0.5, 0),
		BackgroundColor3 = PALETTE.text,
		BorderSizePixel = 0,
		Active = false,
		Parent = sliderArea,
	})
	create("UICorner", { CornerRadius = UDim.new(1, 0), Parent = knob })
	create("UIStroke", { Color = PALETTE.electric, Thickness = 2, Parent = knob })
	self._sliderArea = sliderArea
	self._sliderFill = fill
	self._sliderKnob = knob

	-- Botón Hit Near Mobs ---------------------------------------------------
	local hitButton = create("TextButton", {
		Name = "HitNearToggle",
		Size = UDim2.new(1, -28, 0, 32),
		Position = UDim2.fromOffset(14, 160),
		BackgroundColor3 = PALETTE.elevated,
		BorderSizePixel = 0,
		Text = "HIT NEAR: OFF",
		TextColor3 = PALETTE.text,
		TextSize = 13,
		Font = Enum.Font.GothamBold,
		AutoButtonColor = false,
		Parent = main,
	})
	create("UICorner", { CornerRadius = UDim.new(0, 9), Parent = hitButton })
	local hitStroke = create("UIStroke", {
		Color = PALETTE.line,
		Thickness = 1,
		Parent = hitButton,
	})
	self._hitButton = hitButton
	self._hitStroke = hitStroke

	-- Sliders de Hit Near Mobs -----------------------------------------------
	self._rangeSlider = self:_addSlider(main, {
		name = "HitRange",
		y = 203,
		title = "RANGO DE GOLPE (STUDS)",
		min = 5,
		max = 100,
		value = 25,
		format = function(v: number): string
			return string.format("%d studs", math.floor(v + 0.5))
		end,
		onChange = function(v: number)
			if self._hits then
				self._hits:SetRange(v)
			end
		end,
	})

	self._delaySlider = self:_addSlider(main, {
		name = "HitDelay",
		y = 258,
		title = "DELAY MINIMO ENTRE GOLPES",
		min = 0.4,
		max = 2,
		value = 0.4,
		format = function(v: number): string
			return string.format("%.2f s", v)
		end,
		onChange = function(v: number)
			if self._hits then
				self._hits:SetDelay(v)
			end
		end,
	})

	-- Botones del grabador -------------------------------------------------
	local recordButton = create("TextButton", {
		Name = "RecordButton",
		Size = UDim2.new(0.5, -21, 0, 30),
		Position = UDim2.fromOffset(14, 314),
		BackgroundColor3 = PALETTE.elevated,
		BorderSizePixel = 0,
		Text = "INICIAR REGISTRO",
		TextColor3 = PALETTE.text,
		TextSize = 11,
		Font = Enum.Font.GothamBold,
		AutoButtonColor = false,
		Parent = main,
	})
	create("UICorner", { CornerRadius = UDim.new(0, 8), Parent = recordButton })
	local recordStroke = create("UIStroke", {
		Color = PALETTE.line,
		Thickness = 1,
		Parent = recordButton,
	})
	self._recordButton = recordButton
	self._recordStroke = recordStroke

	local copyButton = create("TextButton", {
		Name = "CopyLogButton",
		Size = UDim2.new(0.5, -21, 0, 30),
		Position = UDim2.new(0.5, 7, 0, 314),
		BackgroundColor3 = PALETTE.elevated,
		BorderSizePixel = 0,
		Text = "COPIAR LOG",
		TextColor3 = PALETTE.text,
		TextSize = 11,
		Font = Enum.Font.GothamBold,
		AutoButtonColor = false,
		Parent = main,
	})
	create("UICorner", { CornerRadius = UDim.new(0, 8), Parent = copyButton })
	create("UIStroke", {
		Color = PALETTE.line,
		Thickness = 1,
		Parent = copyButton,
	})
	self._copyButton = copyButton

	-- Botones TRAVEL y FARM ------------------------------------------------
	local travelButton = create("TextButton", {
		Name = "TravelOpen",
		Size = UDim2.new(0.5, -21, 0, 34),
		Position = UDim2.fromOffset(14, 354),
		BackgroundColor3 = PALETTE.elevated,
		BorderSizePixel = 0,
		Text = "TRAVEL   →",
		TextColor3 = PALETTE.text,
		TextSize = 12,
		Font = Enum.Font.GothamBold,
		AutoButtonColor = false,
		Parent = main,
	})
	create("UICorner", { CornerRadius = UDim.new(0, 9), Parent = travelButton })
	create("UIStroke", {
		Color = PALETTE.line,
		Thickness = 1,
		Parent = travelButton,
	})
	self._travelButton = travelButton

	local farmButton = create("TextButton", {
		Name = "FarmOpen",
		Size = UDim2.new(0.5, -21, 0, 34),
		Position = UDim2.new(0.5, 7, 0, 354),
		BackgroundColor3 = PALETTE.elevated,
		BorderSizePixel = 0,
		Text = "FARM   ◇",
		TextColor3 = PALETTE.text,
		TextSize = 12,
		Font = Enum.Font.GothamBold,
		AutoButtonColor = false,
		Parent = main,
	})
	create("UICorner", { CornerRadius = UDim.new(0, 9), Parent = farmButton })
	create("UIStroke", {
		Color = PALETTE.line,
		Thickness = 1,
		Parent = farmButton,
	})
	self._farmButton = farmButton

	self:_buildTravel(screenGui)
	self:_buildFarm(screenGui)
	self:_buildBall(screenGui)
	for _, descendant in ipairs(screenGui:GetDescendants()) do
		if descendant:IsA("TextButton") then
			self:_styleButton(descendant)
		end
	end

	-- Eventos ----------------------------------------------------------------
	self:_track(travelButton.MouseButton1Click:Connect(function()
		self:_onTravelButtonClicked()
	end))

	self:_track(farmButton.MouseButton1Click:Connect(function()
		self:_onFarmButtonClicked()
	end))
	self:_track(recordButton.MouseButton1Click:Connect(function()
		self:_onRecordClicked()
	end))

	self:_track(copyButton.MouseButton1Click:Connect(function()
		self:_onCopyClicked()
	end))

	self:_track(closeButton.MouseButton1Click:Connect(function()
		self:Destroy()
	end))

	self:_track(minimizeButton.MouseButton1Click:Connect(function()
		self:_setMinimized(true)
	end))

	self:_track(toggleButton.MouseButton1Click:Connect(function()
		self:_onToggleClicked()
	end))

	self:_track(hitButton.MouseButton1Click:Connect(function()
		self:_onHitClicked()
	end))

	-- Nota: el segundo argumento de GuiObject.InputBegan es un booleano
	-- (gameProcessedEvent), no un InputObject. Se usa el primer argumento.
	self:_track(titleBar.InputBegan:Connect(function(input)
		if not isPointerDown(input) then
			return
		end
		self:_startWindowDrag(input.Position)
	end))

	self:_track(sliderArea.InputBegan:Connect(function(input)
		if not isPointerDown(input) then
			return
		end
		self:_updateSliderFromX(input.Position.X)
		self:_startPointerDrag(function(moveInput)
			if isPointerMove(moveInput) then
				self:_updateSliderFromX(moveInput.Position.X)
			end
		end)
	end))

	-- Pequeño realce del botón de cierre.
	self:_track(closeButton.MouseEnter:Connect(function()
		if not self._destroyed then
			closeButton.TextColor3 = PALETTE.crimson
		end
	end))
	self:_track(closeButton.MouseLeave:Connect(function()
		if not self._destroyed then
			closeButton.TextColor3 = PALETTE.muted
		end
	end))
end

-- ---------------------------------------------------------------------------
-- Lógica de controles
-- ---------------------------------------------------------------------------

-- Crea una etiqueta de título/valor y un slider para `onChange`. Devuelve el slider
-- con los campos: value, setValue(n) y updateFromX(x).
function UI:_addSlider(parent: Instance, opts: any): any
	local titleY = opts.y

	create("TextLabel", {
		Name = opts.name .. "Title",
		Size = UDim2.fromOffset(200, 16),
		Position = UDim2.fromOffset(14, titleY),
		BackgroundTransparency = 1,
		Text = opts.title,
		TextColor3 = PALETTE.muted,
		TextSize = 12,
		Font = Enum.Font.GothamBold,
		TextXAlignment = Enum.TextXAlignment.Left,
		Parent = parent,
	})
	local valueLabel = create("TextLabel", {
		Name = opts.name .. "Value",
		Size = UDim2.fromOffset(110, 20),
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -14, 0, titleY - 2),
		BackgroundTransparency = 1,
		Text = "",
		TextColor3 = PALETTE.electric,
		TextSize = 15,
		Font = Enum.Font.Code,
		TextXAlignment = Enum.TextXAlignment.Right,
		Parent = parent,
	})

	local area = create("Frame", {
		Name = opts.name .. "Slider",
		Size = UDim2.new(1, -28, 0, 22),
		Position = UDim2.fromOffset(14, titleY + 24),
		BackgroundTransparency = 1,
		Active = true,
		Parent = parent,
	})
	local track = create("Frame", {
		Name = "Track",
		Size = UDim2.new(1, 0, 0, 6),
		Position = UDim2.new(0, 0, 0.5, -3),
		BackgroundColor3 = PALETTE.line,
		BorderSizePixel = 0,
		Parent = area,
	})
	create("UICorner", { CornerRadius = UDim.new(1, 0), Parent = track })
	local fill = create("Frame", {
		Name = "Fill",
		Size = UDim2.fromScale(0, 1),
		BackgroundColor3 = PALETTE.electric,
		BorderSizePixel = 0,
		Parent = track,
	})
	create("UICorner", { CornerRadius = UDim.new(1, 0), Parent = fill })
	local knob = create("Frame", {
		Name = "Knob",
		Size = UDim2.fromOffset(16, 16),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.new(0, 0, 0.5, 0),
		BackgroundColor3 = PALETTE.text,
		BorderSizePixel = 0,
		Active = false,
		Parent = area,
	})
	create("UICorner", { CornerRadius = UDim.new(1, 0), Parent = knob })
	create("UIStroke", { Color = PALETTE.electric, Thickness = 2, Parent = knob })

	local slider = {
		area = area,
		fill = fill,
		knob = knob,
		valueLabel = valueLabel,
		min = opts.min,
		max = opts.max,
		value = opts.value,
		format = opts.format,
		onChange = opts.onChange,
	}

	function slider:setValue(raw: number)
		local value = math.clamp(raw, self.min, self.max)
		self.value = value
		local ratio = (value - self.min) / (self.max - self.min)
		self.fill.Size = UDim2.fromScale(ratio, 1)
		self.knob.Position = UDim2.new(ratio, 0, 0.5, 0)
		self.valueLabel.Text = self.format(value)
	end

	function slider:updateFromX(x: number)
		local width = self.area.AbsoluteSize.X
		if width <= 0 then
			return
		end
		local ratio = math.clamp((x - self.area.AbsolutePosition.X) / width, 0, 1)
		self:setValue(self.min + ratio * (self.max - self.min))
		if self.onChange then
			self.onChange(self.value)
		end
	end

	self:_track(area.InputBegan:Connect(function(input)
		if not isPointerDown(input) then
			return
		end
		slider:updateFromX(input.Position.X)
		self:_startPointerDrag(function(moveInput)
			if isPointerMove(moveInput) then
				slider:updateFromX(moveInput.Position.X)
			end
		end)
	end))

	slider:setValue(opts.value)
	return slider
end

function UI:_refreshRecordButton()
	local button = self._recordButton
	local stroke = self._recordStroke
	if not button then
		return
	end

	if self._recording then
		button.Text = "TERMINAR REGISTRO"
		button.BackgroundColor3 = PALETTE.crimson
		if stroke then
			stroke.Color = PALETTE.crimson
		end
	else
		button.Text = "INICIAR REGISTRO"
		button.BackgroundColor3 = PALETTE.elevated
		if stroke then
			stroke.Color = PALETTE.line
		end
	end
	button.TextColor3 = PALETTE.text
end

function UI:_onRecordClicked()
	if self._destroyed or not self._logger then
		return
	end

	if self._logger:IsRecording() then
		self._logger:Stop()
		self._recording = false
	else
		self._logger:Start()
		self._recording = true
	end
	self:_refreshRecordButton()
end

function UI:_onCopyClicked()
	if self._destroyed or not self._logger then
		return
	end

	local text = self._logger:GetLog()
	if text == "" then
		print("[Redzure/ui] No hay nada registrado todavia.")
		return
	end

	local copied = false
	if type(setclipboard) == "function" then
		local ok = pcall(setclipboard, text)
		copied = ok
	end
	if copied then
		print(string.format("[Redzure/ui] Log copiado al portapapeles (%d caracteres).", #text))
		return
	end

	if type(writefile) == "function" then
		local ok = pcall(writefile, "redzure_log.txt", text)
		if ok then
			print("[Redzure/ui] No se pudo copiar; log guardado en redzure_log.txt")
			return
		end
	end

	print("[Redzure/ui] No se pudo copiar. Log:\n" .. text)
end

function UI:_refreshHitButton()
	local button = self._hitButton
	local stroke = self._hitStroke
	if not button then
		return
	end

	if self._hitNear then
		button.Text = "HIT NEAR: ON"
		button.BackgroundColor3 = PALETTE.crimson
		if stroke then
			stroke.Color = PALETTE.crimson
		end
	else
		button.Text = "HIT NEAR: OFF"
		button.BackgroundColor3 = PALETTE.elevated
		if stroke then
			stroke.Color = PALETTE.line
		end
	end
	button.TextColor3 = PALETTE.text
end

function UI:_onHitClicked()
	if self._destroyed then
		return
	end
	self._hitNear = not self._hitNear
	if self._hits then
		self._hits:Toggle(self._hitNear)
	end
	self:_refreshHitButton()
end

function UI:_refreshNoclipButton()
	local button = self._toggleButton
	local stroke = self._toggleStroke
	if not button then
		return
	end

	if self._noclip then
		button.Text = "NOCLIP: ON"
		button.BackgroundColor3 = PALETTE.crimson
		if stroke then
			stroke.Color = PALETTE.crimson
		end
	else
		button.Text = "NOCLIP: OFF"
		button.BackgroundColor3 = PALETTE.elevated
		if stroke then
			stroke.Color = PALETTE.line
		end
	end
	button.TextColor3 = PALETTE.text
end

function UI:_onToggleClicked()
	if self._destroyed then
		return
	end
	self._noclip = not self._noclip
	if self._movement then
		self._movement:Toggle(self._noclip)
	end
	self:_refreshNoclipButton()
end

function UI:_applySpeedVisual(value: number)
	value = math.clamp(math.floor(value + 0.5), MIN_SPEED, MAX_SPEED)
	self._speed = value

	if self._speedLabel then
		self._speedLabel.Text = tostring(value)
	end

	local ratio = (value - MIN_SPEED) / (MAX_SPEED - MIN_SPEED)
	if self._sliderFill then
		self._sliderFill.Size = UDim2.fromScale(ratio, 1)
	end
	if self._sliderKnob then
		self._sliderKnob.Position = UDim2.new(ratio, 0, 0.5, 0)
	end
end

function UI:_applySpeed(value: number)
	self:_applySpeedVisual(value)
	if self._movement then
		self._movement:SetWalkSpeed(self._speed)
	end
end

function UI:_updateSliderFromX(x: number)
	local area = self._sliderArea
	if not area then
		return
	end

	local width = area.AbsoluteSize.X
	if width <= 0 then
		return
	end

	local ratio = math.clamp((x - area.AbsolutePosition.X) / width, 0, 1)
	self:_applySpeed(MIN_SPEED + ratio * (MAX_SPEED - MIN_SPEED))
end

-- ---------------------------------------------------------------------------
-- Arrastre (ventana y slider)
-- ---------------------------------------------------------------------------

function UI:_startWindowDrag(pointerStart: Vector2)
	self:_startFrameDrag(self._main, pointerStart)
end

-- Arrastre generico de una ventana (ventana principal o panel TRAVEL).
-- InputBegan entrega la posicion como Vector3; AbsolutePosition es Vector2.
function UI:_startFrameDrag(frame: any, pointerStart: any)
	if not frame or pointerStart == nil then
		return
	end

	local start = pointerStart
	if typeof(start) == "Vector3" then
		start = Vector2.new(start.X, start.Y)
	end
	local offset = frame.AbsolutePosition - start
	self:_startPointerDrag(function(moveInput)
		if not frame or not frame.Parent then
			return
		end
		if isPointerMove(moveInput) then
			frame.Position = UDim2.fromOffset(moveInput.Position.X + offset.X, moveInput.Position.Y + offset.Y)
		end
	end)
end

function UI:_startPointerDrag(onChanged: (InputObject) -> ())
	self:_stopPointerDrag()
	if self._destroyed then
		return
	end

	self._dragOnChanged = function(input: InputObject)
		if self._destroyed or not self._dragOnChanged then
			return
		end
		if isPointerMove(input) then
			onChanged(input)
		end
	end

	self._dragMoveConnection = UserInputService.InputChanged:Connect(function(input)
		local handler = self._dragOnChanged
		if handler then
			handler(input)
		end
	end)

	self._dragEndConnection = UserInputService.InputEnded:Connect(function(input)
		if isPointerDown(input) then
			self:_stopPointerDrag()
		end
	end)
end

function UI:_stopPointerDrag()
	disconnect(self._dragMoveConnection)
	self._dragMoveConnection = nil
	disconnect(self._dragEndConnection)
	self._dragEndConnection = nil
	self._dragOnChanged = nil
end

-- ---------------------------------------------------------------------------
-- Panel TRAVEL
-- ---------------------------------------------------------------------------

-- Boton simple de ancho completo con texto.
function UI:_addSimpleButton(parent: Instance, opts: any): (any, any)
	local button = create("TextButton", {
		Name = opts.name,
		Size = UDim2.new(1, -28, 0, opts.height or 28),
		Position = UDim2.fromOffset(14, opts.y),
		BackgroundColor3 = PALETTE.elevated,
		BorderSizePixel = 0,
		Text = opts.text or "",
		TextColor3 = PALETTE.text,
		TextSize = opts.textSize or 12,
		Font = Enum.Font.GothamBold,
		AutoButtonColor = false,
		Parent = parent,
	})
	create("UICorner", { CornerRadius = UDim.new(0, 9), Parent = button })
	local stroke = create("UIStroke", { Color = PALETTE.line, Thickness = 1, Parent = button })
	if opts.onClick then
		self:_track(button.MouseButton1Click:Connect(opts.onClick))
	end
	return button, stroke
end

-- Selector con flechas < etiqueta >; las flechas y la etiqueta avanzan en ciclo.
function UI:_addSelector(parent: Instance, opts: any): any
	local leftButton = create("TextButton", {
		Name = opts.name .. "Prev",
		Size = UDim2.fromOffset(28, 28),
		Position = UDim2.fromOffset(14, opts.y),
		BackgroundColor3 = PALETTE.elevated,
		BorderSizePixel = 0,
		Text = "<",
		TextColor3 = PALETTE.electric,
		TextSize = 15,
		Font = Enum.Font.GothamBold,
		AutoButtonColor = false,
		Parent = parent,
	})
	create("UICorner", { CornerRadius = UDim.new(0, 8), Parent = leftButton })
	create("UIStroke", { Color = PALETTE.line, Thickness = 1, Parent = leftButton })

	local label = create("TextButton", {
		Name = opts.name .. "Label",
		Size = UDim2.new(1, -76, 0, 28),
		Position = UDim2.fromOffset(46, opts.y),
		BackgroundColor3 = PALETTE.elevated,
		BorderSizePixel = 0,
		Text = "",
		TextColor3 = PALETTE.text,
		TextSize = 12,
		Font = Enum.Font.GothamBold,
		AutoButtonColor = false,
		Parent = parent,
	})
	create("UICorner", { CornerRadius = UDim.new(0, 8), Parent = label })
	create("UIStroke", { Color = PALETTE.line, Thickness = 1, Parent = label })

	local rightButton = create("TextButton", {
		Name = opts.name .. "Next",
		Size = UDim2.fromOffset(28, 28),
		Position = UDim2.new(1, -42, 0, opts.y),
		BackgroundColor3 = PALETTE.elevated,
		BorderSizePixel = 0,
		Text = ">",
		TextColor3 = PALETTE.electric,
		TextSize = 15,
		Font = Enum.Font.GothamBold,
		AutoButtonColor = false,
		Parent = parent,
	})
	create("UICorner", { CornerRadius = UDim.new(0, 8), Parent = rightButton })
	create("UIStroke", { Color = PALETTE.line, Thickness = 1, Parent = rightButton })

	local selector = {
		values = opts.values or {},
		index = opts.index or 1,
		format = opts.format,
		onChange = opts.onChange,
		label = label,
	}

	function selector:refresh()
		local value = self.values[self.index]
		if value == nil then
			self.label.Text = ""
			return
		end
		if self.format then
			self.label.Text = self.format(value)
		else
			self.label.Text = tostring(value)
		end
	end

	function selector:setIndex(index: number, fire: boolean?)
		if #self.values == 0 then
			return
		end
		self.index = ((index - 1) % #self.values) + 1
		self:refresh()
		if fire ~= false and self.onChange then
			self.onChange(self.values[self.index], self.index)
		end
	end

	function selector:setValues(values: { any }, index: number?)
		self.values = values or {}
		self.index = math.clamp(index or 1, 1, math.max(#self.values, 1))
		self:refresh()
	end

	self:_track(leftButton.MouseButton1Click:Connect(function()
		selector:setIndex(selector.index - 1)
	end))
	self:_track(rightButton.MouseButton1Click:Connect(function()
		selector:setIndex(selector.index + 1)
	end))
	self:_track(label.MouseButton1Click:Connect(function()
		selector:setIndex(selector.index + 1)
	end))

	selector:refresh()
	return selector
end

-- ---------------------------------------------------------------------------
-- Panel FARM
-- ---------------------------------------------------------------------------

function UI:_buildFarm(parent: Instance)
	local frame = create("Frame", {
		Name = "FarmWindow",
		Size = UDim2.fromOffset(320, 404),
		Position = UDim2.fromOffset(700, 60),
		BackgroundColor3 = PALETTE.background,
		BorderSizePixel = 0,
		ClipsDescendants = true,
		Active = true,
		Visible = false,
	})
	create("UICorner", { CornerRadius = UDim.new(0, 14), Parent = frame })
	create("UIStroke", {
		Color = PALETTE.line,
		Thickness = 1,
		Transparency = 0.12,
		Parent = frame,
	})
	create("UIGradient", {
		Color = ColorSequence.new(PALETTE.surface, PALETTE.background),
		Rotation = 90,
		Parent = frame,
	})
	frame.Parent = parent
	self._farmWindow = frame

	local titleBar = create("Frame", {
		Name = "TitleBar",
		Size = UDim2.new(1, 0, 0, 46),
		Position = UDim2.fromOffset(0, 0),
		BackgroundColor3 = PALETTE.surface,
		BorderSizePixel = 0,
		Active = true,
		Parent = frame,
	})
	create("TextLabel", {
		Name = "Title",
		Size = UDim2.new(1, -60, 0, 21),
		Position = UDim2.fromOffset(14, 3),
		BackgroundTransparency = 1,
		Text = "REDZURE — FARM",
		TextColor3 = PALETTE.text,
		TextSize = 14,
		Font = Enum.Font.GothamBlack,
		TextXAlignment = Enum.TextXAlignment.Left,
		Parent = titleBar,
	})
	create("TextLabel", {
		Name = "Subtitle",
		Size = UDim2.new(1, -60, 0, 12),
		Position = UDim2.fromOffset(15, 24),
		BackgroundTransparency = 1,
		Text = "TARGETING  /  ENCOUNTERS",
		TextColor3 = PALETTE.muted,
		TextSize = 9,
		Font = Enum.Font.Code,
		TextXAlignment = Enum.TextXAlignment.Left,
		Parent = titleBar,
	})
	create("Frame", {
		Name = "Divider",
		Size = UDim2.new(1, 0, 0, 2),
		Position = UDim2.new(0, 0, 1, -1),
		BackgroundColor3 = PALETTE.electric,
		BackgroundTransparency = 0,
		BorderSizePixel = 0,
		Parent = titleBar,
	})
	create("UIGradient", {
		Color = ColorSequence.new(PALETTE.crimson, PALETTE.electric),
		Parent = titleBar.Divider,
	})
	local closeButton = create("TextButton", {
		Name = "CloseButton",
		Size = UDim2.fromOffset(28, 30),
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -6, 0.5, 0),
		BackgroundTransparency = 1,
		Text = "×",
		TextColor3 = PALETTE.muted,
		TextSize = 16,
		Font = Enum.Font.GothamBold,
		AutoButtonColor = false,
		Parent = titleBar,
	})
	self:_track(titleBar.InputBegan:Connect(function(input)
		if not isPointerDown(input) then
			return
		end
		self:_startFrameDrag(frame, input.Position)
	end))
	self:_track(closeButton.MouseButton1Click:Connect(function()
		self:_setFarmVisible(false)
	end))

	-- Boton auto farm -------------------------------------------------------
	self._farmGoButton, self._farmGoStroke = self:_addSimpleButton(frame, {
		name = "FarmGo",
		y = 56,
		height = 36,
		text = "AUTO FARM: OFF",
		textSize = 13,
		onClick = function()
			self:_onFarmGoClicked()
		end,
	})

	-- Selector de arma ------------------------------------------------------
	self._farmWeaponSelector = self:_addSelector(frame, {
		name = "FarmWeapon",
		y = 101,
		values = { "style", "sword", "gun" },
		index = 1,
		format = function(value: string): string
			return "ARMA: " .. string.upper(value)
		end,
		onChange = function(value: string)
			if self._farm then
				self._farm:SetWeaponMode(value)
			end
			self:_refreshFarmPreview()
		end,
	})

	-- Bring fruit toggle ----------------------------------------------------
	self._farmBringButton, _ = self:_addSimpleButton(frame, {
		name = "FarmBring",
		y = 140,
		height = 28,
		text = "BRING FRUIT: OFF",
		textSize = 12,
		onClick = function()
			if self._farm then
				local next = not self._farm:GetBringFruit()
				self._farm:SetBringFruit(next)
				self:_refreshFarmToggles()
			end
		end,
	})

	-- Castle toggle ---------------------------------------------------------
	self._farmCastleButton, _ = self:_addSimpleButton(frame, {
		name = "FarmCastle",
		y = 177,
		height = 28,
		text = "CASTLE: OFF",
		textSize = 12,
		onClick = function()
			if self._farm then
				local next = not self._farm:GetCastle()
				self._farm:SetCastle(next)
				self:_refreshFarmToggles()
			end
		end,
	})

	-- Exp toggle ------------------------------------------------------------
	self._farmExpButton, _ = self:_addSimpleButton(frame, {
		name = "FarmExp",
		y = 214,
		height = 28,
		text = "EXP: OFF",
		textSize = 12,
		onClick = function()
			if self._farm then
				local next = not self._farm:GetExp()
				self._farm:SetExp(next)
				self:_refreshFarmToggles()
			end
		end,
	})

	-- Materials toggle -----------------------------------------------------
	self._farmMaterialsButton, _ = self:_addSimpleButton(frame, {
		name = "FarmMaterials",
		y = 251,
		height = 28,
		text = "MATERIALS: OFF",
		textSize = 12,
		onClick = function()
			if self._farm then
				local next = not self._farm:GetMaterials()
				self._farm:SetMaterials(next)
				self:_refreshFarmToggles()
			end
		end,
	})

	-- Fruits toggle ---------------------------------------------------------
	self._farmFruitsButton, _ = self:_addSimpleButton(frame, {
		name = "FarmFruits",
		y = 288,
		height = 28,
		text = "AUTO FRUTAS: OFF",
		textSize = 12,
		onClick = function()
			if self._fruits then
				self._fruits:Toggle()
				self:_refreshFarmToggles()
			end
		end,
	})

	-- Estado ---------------------------------------------------------------
	self._farmStatusLabel = create("TextLabel", {
		Name = "FarmStatus",
		Size = UDim2.new(1, -28, 0, 56),
		Position = UDim2.fromOffset(14, 328),
		BackgroundTransparency = 1,
		Text = "",
		TextColor3 = PALETTE.muted,
		TextSize = 11,
		Font = Enum.Font.Gotham,
		TextWrapped = true,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextYAlignment = Enum.TextYAlignment.Top,
		Parent = frame,
	})
end

-- Bola flotante que aparece al minimizar la ventana.
function UI:_buildBall(parent: Instance)
	local ball = create("TextButton", {
		Name = "RedzureBall",
		Size = UDim2.fromOffset(46, 46),
		Position = UDim2.fromOffset(60, 60),
		BackgroundColor3 = PALETTE.crimson,
		BorderSizePixel = 0,
		Text = "R",
		TextColor3 = PALETTE.text,
		TextSize = 20,
		Font = Enum.Font.GothamBold,
		AutoButtonColor = false,
		Visible = false,
		Active = true,
		Parent = parent,
	})
	create("UICorner", { CornerRadius = UDim.new(1, 0), Parent = ball })
	create("UIStroke", { Color = PALETTE.electric, Thickness = 1.5, Parent = ball })
	self._ball = ball

	self:_track(ball.InputBegan:Connect(function(input)
		if not isPointerDown(input) then
			return
		end
		self._ballMoved = false
		local startPos = ball.AbsolutePosition
		local pointerStart = input.Position
		self:_startPointerDrag(function(moveInput)
			if not isPointerMove(moveInput) then
				return
			end
			local dx = moveInput.Position.X - pointerStart.X
			local dy = moveInput.Position.Y - pointerStart.Y
			if math.abs(dx) + math.abs(dy) > 4 then
				self._ballMoved = true
			end
			if self._ballMoved then
				ball.Position = UDim2.fromOffset(startPos.X + dx, startPos.Y + dy)
			end
		end)
	end))
	self:_track(ball.MouseButton1Click:Connect(function()
		if self._ballMoved then
			self._ballMoved = false
			return
		end
		self:_setMinimized(false)
	end))
end

-- Minimiza la UI a una bolita (true) o la restaura (false).
function UI:_setMinimized(minimized: boolean)
	if self._destroyed or not self._main then
		return
	end
	minimized = minimized == true
	self._minimized = minimized
	if minimized then
		if self._travelWindow then
			self._travelWindow.Visible = false
		end
		if self._farmWindow then
			self._farmWindow.Visible = false
		end
		if self._ball then
			local pos = self._main.AbsolutePosition
			self._ball.Position = UDim2.fromOffset(pos.X, pos.Y)
			self._ball.Visible = true
		end
		self._main.Visible = false
	else
		self._main.Visible = true
		if self._ball then
			self._ball.Visible = false
		end
		if self._travelWindow and self._travelVisible then
			self._travelWindow.Visible = true
		end
		if self._farmWindow and self._farmVisible then
			self._farmWindow.Visible = true
		end
	end
end

function UI:_buildTravel(parent: Instance)
	local frame = create("Frame", {
		Name = "TravelWindow",
		Size = UDim2.fromOffset(320, 360),
		Position = UDim2.fromOffset(380, 60),
		BackgroundColor3 = PALETTE.background,
		BorderSizePixel = 0,
		ClipsDescendants = true,
		Active = true,
		Visible = false,
	})
	create("UICorner", { CornerRadius = UDim.new(0, 14), Parent = frame })
	create("UIStroke", {
		Color = PALETTE.line,
		Thickness = 1,
		Transparency = 0.12,
		Parent = frame,
	})
	create("UIGradient", {
		Color = ColorSequence.new(PALETTE.surface, PALETTE.background),
		Rotation = 90,
		Parent = frame,
	})
	frame.Parent = parent
	self._travelWindow = frame

	-- Barra de titulo (zona de arrastre) ------------------------------------
	local titleBar = create("Frame", {
		Name = "TitleBar",
		Size = UDim2.new(1, 0, 0, 46),
		Position = UDim2.fromOffset(0, 0),
		BackgroundColor3 = PALETTE.surface,
		BorderSizePixel = 0,
		Active = true,
		Parent = frame,
	})
	create("TextLabel", {
		Name = "Title",
		Size = UDim2.new(1, -60, 0, 21),
		Position = UDim2.fromOffset(14, 3),
		BackgroundTransparency = 1,
		Text = "REDZURE — TRAVEL",
		TextColor3 = PALETTE.text,
		TextSize = 14,
		Font = Enum.Font.GothamBlack,
		TextXAlignment = Enum.TextXAlignment.Left,
		Parent = titleBar,
	})
	create("TextLabel", {
		Name = "Subtitle",
		Size = UDim2.new(1, -60, 0, 12),
		Position = UDim2.fromOffset(15, 24),
		BackgroundTransparency = 1,
		Text = "ROUTE PLANNER  /  SEA TRAVEL",
		TextColor3 = PALETTE.muted,
		TextSize = 9,
		Font = Enum.Font.Code,
		TextXAlignment = Enum.TextXAlignment.Left,
		Parent = titleBar,
	})
	create("Frame", {
		Name = "Divider",
		Size = UDim2.new(1, 0, 0, 2),
		Position = UDim2.new(0, 0, 1, -1),
		BackgroundColor3 = PALETTE.electric,
		BackgroundTransparency = 0,
		BorderSizePixel = 0,
		Parent = titleBar,
	})
	create("UIGradient", {
		Color = ColorSequence.new(PALETTE.crimson, PALETTE.electric),
		Parent = titleBar.Divider,
	})
	local closeButton = create("TextButton", {
		Name = "CloseButton",
		Size = UDim2.fromOffset(28, 30),
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -6, 0.5, 0),
		BackgroundTransparency = 1,
		Text = "×",
		TextColor3 = PALETTE.muted,
		TextSize = 16,
		Font = Enum.Font.GothamBold,
		AutoButtonColor = false,
		Parent = titleBar,
	})
	self:_track(titleBar.InputBegan:Connect(function(input)
		if not isPointerDown(input) then
			return
		end
		self:_startFrameDrag(frame, input.Position)
	end))
	self:_track(closeButton.MouseButton1Click:Connect(function()
		self:_setTravelVisible(false)
	end))

	-- Destino ---------------------------------------------------------------
	self._destSelector = self:_addSelector(frame, {
		name = "TravelDest",
		y = 54,
		values = {},
		index = 1,
		format = function(value: string): string
			return "DESTINO: " .. self:_travelIslandName(value)
		end,
		onChange = function(value: string)
			if self._travel then
				self._travel:SetDestination(value)
			end
			self:_refreshTravelPreview()
		end,
	})

	-- Sliders de velocidad --------------------------------------------------
	local initialWalk = if self._travel then self._travel:GetWalkSpeed() else 300
	self._travelWalkSlider = self:_addSlider(frame, {
		name = "TravelWalkSpeed",
		y = 104,
		title = "VELOCIDAD A PIE (100-500)",
		min = 100,
		max = 500,
		value = initialWalk,
		format = function(v: number): string
			return string.format("%d studs/s", math.floor(v + 0.5))
		end,
		onChange = function(v: number)
			if self._travel then
				self._travel:SetWalkSpeed(v)
			end
			self:_refreshTravelPreview()
		end,
	})

	local initialBoat = if self._travel then self._travel:GetBoatSpeed() else 500
	self._travelBoatSlider = self:_addSlider(frame, {
		name = "TravelBoatSpeed",
		y = 164,
		title = "VELOCIDAD EN BARCO (100-500)",
		min = 100,
		max = 500,
		value = initialBoat,
		format = function(v: number): string
			return string.format("%d studs/s", math.floor(v + 0.5))
		end,
		onChange = function(v: number)
			if self._travel then
				self._travel:SetBoatSpeed(v)
			end
			self:_refreshTravelPreview()
		end,
	})

	-- Estado / vista previa de la ruta -------------------------------------
	self._travelStatusLabel = create("TextLabel", {
		Name = "TravelStatus",
		Size = UDim2.new(1, -28, 0, 42),
		Position = UDim2.fromOffset(14, 226),
		BackgroundTransparency = 1,
		Text = "",
		TextColor3 = PALETTE.muted,
		TextSize = 11,
		Font = Enum.Font.Gotham,
		TextWrapped = true,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextYAlignment = Enum.TextYAlignment.Top,
		Parent = frame,
	})

	-- Boton VIAJAR / DETENER ------------------------------------------------
	self._travelGoButton, self._travelGoStroke = self:_addSimpleButton(frame, {
		name = "TravelGo",
		y = 294,
		height = 34,
		text = "VIAJAR",
		textSize = 13,
		onClick = function()
			self:_onTravelGoClicked()
		end,
	})
end

function UI:_travelIslandName(id: string): string
	local travel = self._travel
	if not travel then
		return id
	end
	for _, island in ipairs(travel:GetIslands()) do
		if island.id == id then
			return island.name
		end
	end
	return id
end

function UI:_onTravelButtonClicked()
	if self._destroyed then
		return
	end
	self:_setTravelVisible(not self._travelVisible)
end

function UI:_setTravelVisible(visible: boolean)
	self._travelVisible = visible
	if self._travelButton then
		self._travelButton.BackgroundColor3 = if visible then PALETTE.electric else PALETTE.control
		self._travelButton.TextColor3 = if visible then PALETTE.background else PALETTE.text
	end
	if self._travelWindow then
		self._travelWindow.Visible = visible and not self._minimized
	end
	if visible then
		self:_refreshTravelControls()
	end
end

function UI:_refreshTravelControls()
	if not self._travel then
		return
	end
	self._travel:Refresh()
	self:_refreshTravelSelectors()
	self:_refreshTravelGoButton()
	self:_refreshTravelPreview()
end

function UI:_refreshTravelSelectors()
	local travel = self._travel
	if not travel then
		return
	end

	local ids = {}
	for _, island in ipairs(travel:GetIslands()) do
		table.insert(ids, island.id)
	end

	-- Destino.
	local destIndex = 1
	local destination = travel:GetDestination()
	for i, id in ipairs(ids) do
		if id == destination then
			destIndex = i
			break
		end
	end
	if self._destSelector then
		self._destSelector:setValues(ids, destIndex)
	end
end

function UI:_refreshTravelGoButton()
	if not self._travel or not self._travelGoButton then
		return
	end
	local running = self._travel:IsRunning()
	self._travelGoButton.Text = if running then "DETENER VIAJE" else "VIAJAR"
	self._travelGoButton.BackgroundColor3 = if running then PALETTE.crimson else PALETTE.elevated
	if self._travelGoStroke then
		self._travelGoStroke.Color = if running then PALETTE.crimson else PALETTE.line
	end
end

function UI:_refreshTravelPreview()
	if not self._travel or not self._travelStatusLabel then
		return
	end
	if self._travel:IsRunning() then
		return
	end
	self._travelStatusLabel.Text = self._travel:PlanPreview()
	self._travelStatusLabel.TextColor3 = PALETTE.muted
end

function UI:_onTravelStatus(text: string)
	if self._destroyed then
		return
	end
	if self._travelStatusLabel then
		self._travelStatusLabel.Text = text
		self._travelStatusLabel.TextColor3 = if self._travel and self._travel:IsRunning() then PALETTE.electric else PALETTE.muted
	end
	self:_refreshTravelGoButton()
	if self._travel and not self._travel:IsRunning() then
		self:_refreshTravelSelectors()
	end
end

function UI:_onTravelGoClicked()
	if self._destroyed or not self._travel then
		return
	end
	if self._travel:IsRunning() then
		self._travel:Toggle(false)
	else
		self._travel:Refresh()
		self:_refreshTravelSelectors()
		self._travel:Toggle(true)
	end
	self:_refreshTravelGoButton()
end

function UI:_onFarmButtonClicked()
	if self._destroyed then
		return
	end
	self:_setFarmVisible(not self._farmVisible)
end

function UI:_setFarmVisible(visible: boolean)
	self._farmVisible = visible
	if self._farmButton then
		self._farmButton.BackgroundColor3 = if visible then PALETTE.electric else PALETTE.control
		self._farmButton.TextColor3 = if visible then PALETTE.background else PALETTE.text
	end
	if self._farmWindow then
		self._farmWindow.Visible = visible and not self._minimized
	end
	if visible then
		self:_refreshFarmControls()
	end
end

function UI:_refreshFarmControls()
	if not self._farm then
		return
	end
	self:_refreshFarmGoButton()
	self:_refreshFarmToggles()
	self:_refreshFarmWeapon()
end

function UI:_refreshFarmGoButton()
	if not self._farm or not self._farmGoButton then
		return
	end
	local running = self._farm:IsRunning()
	self._farmGoButton.Text = if running then "AUTO FARM: ON" else "AUTO FARM: OFF"
	self._farmGoButton.BackgroundColor3 = if running then PALETTE.crimson else PALETTE.elevated
	if self._farmGoStroke then
		self._farmGoStroke.Color = if running then PALETTE.crimson else PALETTE.line
	end
end

function UI:_refreshFarmToggles()
	if not self._farm then
		return
	end
	if self._farmBringButton then
		self._farmBringButton.Text = if self._farm:GetBringFruit() then "BRING FRUIT: ON" else "BRING FRUIT: OFF"
		self._farmBringButton.BackgroundColor3 = if self._farm:GetBringFruit() then PALETTE.crimson else PALETTE.elevated
	end
	if self._farmCastleButton then
		self._farmCastleButton.Text = if self._farm:GetCastle() then "CASTLE: ON" else "CASTLE: OFF"
		self._farmCastleButton.BackgroundColor3 = if self._farm:GetCastle() then PALETTE.crimson else PALETTE.elevated
	end
	if self._farmExpButton then
		self._farmExpButton.Text = if self._farm:GetExp() then "EXP: ON" else "EXP: OFF"
		self._farmExpButton.BackgroundColor3 = if self._farm:GetExp() then PALETTE.crimson else PALETTE.elevated
	end
	if self._farmMaterialsButton then
		self._farmMaterialsButton.Text = if self._farm:GetMaterials() then "MATERIALS: ON" else "MATERIALS: OFF"
		self._farmMaterialsButton.BackgroundColor3 = if self._farm:GetMaterials() then PALETTE.crimson else PALETTE.elevated
	end
	if self._farmFruitsButton and self._fruits then
		local on = self._fruits:IsRunning()
		self._farmFruitsButton.Text = if on then "AUTO FRUTAS: ON" else "AUTO FRUTAS: OFF"
		self._farmFruitsButton.BackgroundColor3 = if on then PALETTE.crimson else PALETTE.elevated
	end
end

function UI:_refreshFarmWeapon()
	if not self._farm or not self._farmWeaponSelector then
		return
	end
	local mode = self._farm:GetWeaponMode()
	local idx = 1
	for i, v in ipairs(self._farmWeaponSelector.values) do
		if v == mode then
			idx = i
			break
		end
	end
	self._farmWeaponSelector:setIndex(idx, false)
end

function UI:_refreshFarmPreview()
	-- no-op for now
end

function UI:_onFarmStatus(text: string)
	if self._destroyed then
		return
	end
	if self._farmStatusLabel then
		self._farmStatusLabel.Text = text
		self._farmStatusLabel.TextColor3 = if self._farm and self._farm:IsRunning() then PALETTE.electric else PALETTE.muted
	end
	self:_refreshFarmGoButton()
end

function UI:_onFarmGoClicked()
	if self._destroyed or not self._farm then
		return
	end
	if self._farm:IsRunning() then
		self._farm:Toggle(false)
	else
		self._farm:Toggle(true)
	end
	self:_refreshFarmGoButton()
	self:_refreshFarmToggles()
end

return UI
