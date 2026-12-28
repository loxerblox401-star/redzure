--[[
	Redzure — redzure_brand.luau

	Cambia la marca de la interfaz de Night Hub por la de Redzure:
		- "NIGHT HUB", "NIGHTZ", "NIGHT" y "Night" -> "REDZURE"
		- "nighthub.site" -> "REDZURE"
		- Boton de Discord oculto y sustituido por una tarjeta "loxer estuvo aqui"
		- "Z 1.0" -> "v1.0"

	No toca la VM, el key system ni la logica del hub. Solo cambia textos y
	oculta el boton de Discord. Se reaplica solo cada 1 s por si la interfaz
	se reconstruye (cambio de idioma, abrir/cerrar).

	Uso: loadstring(game:HttpGet("https://raw.githubusercontent.com/loxerblox401-star/redzure/main/redzure_brand.luau?v=" .. os.time()))()

	Control: getgenv().__RedzureBrand (Destroy()).
]]

local TITLE = "REDZURE"
local CREDIT = "loxer estuvo aqui"

local TEXT_MAP = {
	["NIGHT HUB"] = TITLE,
	["NIGHTZ"] = TITLE,
	["NIGHT"] = TITLE,
	["Night"] = TITLE,
	["D I S C O R D"] = CREDIT,
	["discord.gg/VnHnDCTVCE"] = CREDIT,
	["nighthub.site"] = TITLE,
	["Z 1.0"] = "v1.0",
}

local genv = getgenv()
local previous = genv.__RedzureBrand
if type(previous) == "table" and type(previous.Destroy) == "function" then
	pcall(previous.Destroy)
end

local alive = true
local brand = { _credit = nil, _gui = nil }

-- Busca la ScreenGui del hub en gethui() o CoreGui.
local function findHubGui(): Instance?
	if type(gethui) == "function" then
		local ok, hui = pcall(gethui)
		if ok and hui then
			local gui = hui:FindFirstChild("CItNboykc")
			if gui then
				return gui
			end
		end
	end
	local ok, core = pcall(function()
		return game:GetService("CoreGui")
	end)
	if ok and core then
		return core:FindFirstChild("CItNboykc")
	end
	return nil
end

local function makeCredit(button: TextButton): Frame
	local card = Instance.new("Frame")
	card.Name = "RedzureCredit"
	card.Size = button.Size
	card.Position = button.Position
	card.AnchorPoint = button.AnchorPoint
	card.BackgroundColor3 = Color3.fromRGB(18, 18, 22) -- #121216
	card.BorderSizePixel = 0
	card.ZIndex = button.ZIndex + 1

	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 10)
	corner.Parent = card

	local stroke = Instance.new("UIStroke")
	stroke.Color = Color3.fromRGB(230, 57, 70) -- #E63946
	stroke.Thickness = 1
	stroke.Parent = card

	local label = Instance.new("TextLabel")
	label.Name = "CreditText"
	label.Size = UDim2.fromScale(1, 1)
	label.BackgroundTransparency = 1
	label.Text = CREDIT
	label.TextColor3 = Color3.fromRGB(244, 245, 248)
	label.TextSize = 15
	label.Font = Enum.Font.GothamBlack
	label.TextScaled = false
	label.Parent = card

	card.Parent = button.Parent
	return card
end

local function patch(gui: Instance)
	local discordButton: TextButton? = nil

	for _, d in ipairs(gui:GetDescendants()) do
		if d:IsA("TextLabel") or d:IsA("TextButton") or d:IsA("TextBox") then
			local text = d.Text
			local mapped = TEXT_MAP[text]
			if mapped ~= nil and mapped ~= text then
				d.Text = mapped
			end
			-- La "Z" suelta del logo de Home se queda vacia.
			if d:IsA("TextLabel") and text == "Z" and d.Parent and d.Parent.Name == "Home" then
				d.Text = ""
			end
			-- Busca el TextButton que contiene el texto de Discord.
			if text == "D I S C O R D" or string.find(text, "discord.gg") then
				local p: Instance? = d.Parent
				while p and p ~= gui and not p:IsA("TextButton") do
					p = p.Parent
				end
				if p and p:IsA("TextButton") then
					discordButton = p
				end
			end
		end
	end

	if discordButton then
		discordButton.Visible = false
		if not brand._credit or not brand._credit.Parent then
			brand._credit = makeCredit(discordButton)
		end
	end
end

brand.Destroy = function()
	if not alive then
		return
	end
	alive = false
	if brand._credit then
		pcall(function()
			brand._credit:Destroy()
		end)
		brand._credit = nil
	end
	if genv.__RedzureBrand == brand then
		genv.__RedzureBrand = nil
	end
end

genv.__RedzureBrand = brand

-- Aplica ya y luego revisa cada segundo por si la GUI cambia.
task.spawn(function()
	while alive do
		local gui = brand._gui
		if not gui or not gui.Parent then
			gui = findHubGui()
			brand._gui = gui
		end
		if gui then
			local ok, err = pcall(patch, gui)
			if not ok then
				warn("[Redzure/brand] " .. tostring(err))
			end
		end
		task.wait(1)
	end
end)

return brand
