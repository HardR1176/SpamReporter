-- SpamReporter: the minimap button. It shows how many players wait to be reported and glows while some are new
-- (caught since the window was last open). Left-click: the window. Right-click: settings. Drag: move it.
local _, ns = ...

local button

local function Position()
	local angle = math.rad(ns.settings.minimap.angle)
	local radius = Minimap:GetWidth() / 2 + 10
	button:ClearAllPoints()
	button:SetPoint("CENTER", Minimap, "CENTER", math.cos(angle) * radius, math.sin(angle) * radius)
end

local function Drag()
	local mx, my = Minimap:GetCenter()
	local px, py = GetCursorPosition()
	local scale = Minimap:GetEffectiveScale()
	ns.settings.minimap.angle = math.deg(math.atan2(py / scale - my, px / scale - mx)) % 360
	Position()
end

local function Update()
	if not button then
		return
	end
	button:SetShown(ns.settings.minimap.shown)
	local waiting = #ns.db.rows
	button.count:SetText(waiting > 0 and waiting or "")
	if ns.CountNew() > 0 then
		button.glow:Show()
		button.pulse:Play()
	else
		button.pulse:Stop()
		button.glow:Hide()
	end
end

local function ShowTooltip(self)
	GameTooltip:SetOwner(self, "ANCHOR_LEFT")
	GameTooltip:SetText("SpamReporter")
	local any = false
	for _, k in ipairs(ns.KINDS) do
		local n = #ns.RowsOfKind(k.key)
		if n > 0 then
			GameTooltip:AddDoubleLine(k.name, n, 1, 1, 1, 1, 0.82, 0)
			any = true
		end
	end
	if not any then
		GameTooltip:AddLine("Nobody is waiting to be reported.", 1, 1, 1)
	end
	local earned, total = ns.AchievementCount()
	GameTooltip:AddLine(" ")
	GameTooltip:AddDoubleLine("Reported", ("%s (today %s)"):format(ns.Num(ns.db.stats.reported), ns.Day().r),
		1, 0.82, 0, 1, 1, 1)
	GameTooltip:AddDoubleLine("Achievement stars", earned .. " / " .. total, 1, 0.82, 0, 1, 1, 1)
	GameTooltip:AddLine(" ")
	GameTooltip:AddLine("Left-click: the window. Right-click: settings. Drag: move.", 0.6, 0.6, 0.6)
	GameTooltip:Show()
end

local function Make()
	local b = CreateFrame("Button", "SpamReporterMinimapButton", Minimap)
	b:SetSize(31, 31)
	b:SetFrameStrata("MEDIUM")
	b:SetFrameLevel(8)
	b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	b:RegisterForDrag("LeftButton")
	b:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
	local bg = b:CreateTexture(nil, "BACKGROUND")
	bg:SetSize(20, 20)
	bg:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
	bg:SetPoint("TOPLEFT", 7, -5)
	local icon = b:CreateTexture(nil, "ARTWORK")
	icon:SetSize(18, 18)
	icon:SetTexture("Interface\\Icons\\INV_Misc_Note_02")
	icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
	icon:SetPoint("TOPLEFT", 7, -6)
	local border = b:CreateTexture(nil, "OVERLAY")
	border:SetSize(53, 53)
	border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
	border:SetPoint("TOPLEFT")
	local glow = b:CreateTexture(nil, "OVERLAY", nil, 7)
	glow:SetTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
	glow:SetBlendMode("ADD")
	glow:SetVertexColor(1, 0.4, 0.1)
	glow:SetSize(48, 48)
	glow:SetPoint("CENTER", icon, "CENTER")
	glow:Hide()
	local pulse = glow:CreateAnimationGroup()
	pulse:SetLooping("BOUNCE")
	local fade = pulse:CreateAnimation("Alpha")
	fade:SetFromAlpha(0.2)
	fade:SetToAlpha(1)
	fade:SetDuration(0.6)
	b.glow, b.pulse = glow, pulse
	local count = b:CreateFontString(nil, "OVERLAY", "NumberFontNormal")
	count:SetPoint("BOTTOMRIGHT", icon, "BOTTOMRIGHT", 6, -4)
	b.count = count
	b:SetScript("OnClick", function(_, mouse)
		if mouse == "RightButton" then
			ns.ShowWindow("settings")
		else
			ns.ToggleWindow()
		end
	end)
	b:SetScript("OnDragStart", function(self)
		self:SetScript("OnUpdate", Drag)
	end)
	b:SetScript("OnDragStop", function(self)
		self:SetScript("OnUpdate", nil)
	end)
	b:SetScript("OnEnter", ShowTooltip)
	b:SetScript("OnLeave", GameTooltip_Hide)
	button = b
	Position()
	Update()
end

ns.On("LOADED", Make)
ns.On("ROWS_CHANGED", Update)
ns.On("SEEN", Update)
ns.On("SETTINGS_CHANGED", Update)
