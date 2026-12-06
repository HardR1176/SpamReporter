-- SpamReporter: a small box beside Blizzard's report window saying what to pick, ticking each step as the player
-- does it, and a pulsing outline on the very thing to click next (the reason dropdown, then Spam / Advertisement,
-- then Report). It only reads Blizzard's window and draws on top of it (reading and anchoring taint nothing); every
-- pick and the Report click stay the player's, as Blizzard requires: a reason or detail set by an add-on would block
-- the report. That includes the details box: the message is offered here to copy, and the player pastes it.
local _, ns = ...

local READY = "|TInterface\\RaidFrame\\ReadyCheck-Ready:14|t "
local WAITING = "|TInterface\\RaidFrame\\ReadyCheck-Waiting:14|t "
local AD_FLAG = Enum.ReportMinorCategory.Advertisement
local SPAM_FLAG = Enum.ReportMinorCategory.Spam
local WIDTH = 330
local PANEL_W = WIDTH - 20   -- the copy panel
local SELECT_W = 96          -- its Copy button

local tip
local elapsed = 0
local glows = {}

local function MakeGlow(r, g, b)
	local f = CreateFrame("Frame", nil, UIParent, "BackdropTemplate")
	f:SetBackdrop({ edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", edgeSize = 16 })
	f:SetBackdropBorderColor(r, g, b, 1)
	f:SetFrameStrata("FULLSCREEN_DIALOG")
	local pulse = f:CreateAnimationGroup()
	pulse:SetLooping("BOUNCE")
	local fade = pulse:CreateAnimation("Alpha")
	fade:SetFromAlpha(0.25)
	fade:SetToAlpha(1)
	fade:SetDuration(0.5)
	f.pulse = pulse
	f:Hide()
	return f
end

local function ShowGlow(g, target)
	g:ClearAllPoints()
	g:SetPoint("TOPLEFT", target, "TOPLEFT", -5, 5)
	g:SetPoint("BOTTOMRIGHT", target, "BOTTOMRIGHT", 5, -5)
	if not g:IsShown() then
		g:Show()
		g.pulse:Play()
	end
end

local function HideGlow(g)
	if g:IsShown() then
		g.pulse:Stop()
		g:Hide()
	end
end

-- Outline these frames (the rest of the outlines hide).
local function Glow(targets)
	for i = 1, math.max(#targets, #glows) do
		if targets[i] then
			glows[i] = glows[i] or MakeGlow(0.2, 1, 0.2)
			ShowGlow(glows[i], targets[i])
		elseif glows[i] then
			HideGlow(glows[i])
		end
	end
end

-- Blizzard's detail button for one flag, when it is showing (the buttons are ReportFrame's own children).
local function DetailButton(flag)
	for _, child in ipairs({ ReportFrame:GetChildren() }) do
		if child.minorCategory == flag and child:IsShown() then
			return child
		end
	end
end

local function Step(done, text)
	return (done and READY or WAITING) .. (done and "|cff40ff40" or "|cffffffff") .. text .. "|r"
end

local function SetCopyShown(shown)
	tip.copyPanel:SetShown(shown)
	if not shown then
		HideGlow(tip.copyGlow)
	end
end

local CopyKeys, PasteKeys   -- the game's copy and paste keys (below)

local function Update()
	local rf = ReportFrame
	if not rf:IsShown() then
		tip:Hide()
		return
	end
	local row = tip.row
	if rf.ThankYouText:IsShown() then
		Glow({})
		SetCopyShown(false)
		local lines = { "|cff40ff40Sent.|r Thank you." }
		if row.ignoredOnReport then
			lines[#lines + 1] = Ambiguate(row.sender, "none") .. " is now on your ignore list."
		end
		if ns.streak >= 2 then
			lines[#lines + 1] = "|cffffd100" .. ns.Callout(ns.streak) .. "|r " .. ns.streak .. " in a row."
		end
		lines[#lines + 1] = "|cffaaaaaaReported today: " .. ns.Day().r .. ". In all: " .. ns.db.stats.reported .. ".|r"
		tip.text:SetText(table.concat(lines, "\n"))
		tip.text2:SetText("")
		local nextRow = ns.NextRow(row.kind) or ns.NextRow()
		tip.next:SetShown(nextRow ~= nil)
		tip:SetHeight(tip.text:GetStringHeight() + 70)
		return
	end
	tip.next:Hide()
	SetCopyShown(true)
	local reasonDone = rf.selectedMajorType == Enum.ReportMajorCategory.InappropriateCommunication
	local flags = rf.minorCategoryFlags and rf.minorCategoryFlags:GetFlags() or 0
	local spamDone = bit.band(flags, SPAM_FLAG) ~= 0
	local adDone = not tip.ad or bit.band(flags, AD_FLAG) ~= 0
	local detailsDone = spamDone and adDone
	local details = rf.Comment.EditBox:GetText() or ""
	local pasted = details ~= "" and details:find(tip.copy.message, 1, true) ~= nil
	local targets = {}
	if not reasonDone then
		targets[1] = rf.ReportingMajorCategoryDropdown
	elseif not detailsDone then
		targets[#targets + 1] = not spamDone and DetailButton(SPAM_FLAG) or nil
		targets[#targets + 1] = not adDone and DetailButton(AD_FLAG) or nil
	else
		targets[1] = rf.ReportButton
	end
	Glow(targets)
	tip.text:SetText(table.concat({
		Step(reasonDone, "1. Reason: Inappropriate Communication"),
		Step(detailsDone, "2. Details: " .. ns.ReportDetails(row.kind)),
	}, "\n"))

	-- 3: the message to paste into Blizzard's details box (optional)
	tip.copyTitle:SetText(Step(pasted, "3. Optional: paste the message"))
	if pasted then
		tip.copyHint:SetText("|cff40ff40Pasted.|r")
		HideGlow(tip.copyGlow)
	else
		if tip.copied then
			tip.copyHint:SetText("|cff40ff40Copied.|r Click in Blizzard's details box (it shows once you pick the "
				.. "reason) and press " .. PasteKeys() .. ".")
		elseif tip.copy:HasFocus() then
			tip.copyHint:SetText("|cffffd100Press " .. CopyKeys() .. " to copy it.|r")
		else
			tip.copyHint:SetText("Press |cffffd100Copy|r, then " .. CopyKeys() .. ". Then click in Blizzard's details "
				.. "box and press " .. PasteKeys() .. ".")
		end
		if reasonDone then   -- Blizzard's details box shows once the reason is picked: now pasting works
			ShowGlow(tip.copyGlow, tip.copyPanel)
		else
			HideGlow(tip.copyGlow)
		end
	end
	-- 9 above the title, 6 + the copy box (20) + 6, the hint, 10 clear of the border below
	tip.copyPanel:SetHeight(tip.copyTitle:GetStringHeight() + tip.copyHint:GetStringHeight() + 51)

	local lines = { Step(false, "4. Press Report") }
	if not ns.CanStillReport(row) then
		lines[#lines + 1] = "|cffaaaaaaThe chat line has expired: this reports the player.|r"
	end
	-- "Report next" keeps the window open, and Blizzard empties the details box only when it closes
	if tip.oldDetails and tip.oldDetails ~= "" and details == tip.oldDetails then
		lines[#lines + 1] = "|cffff8040The details box still has your last report's text: clear or replace it.|r"
	end
	if ns.settings.ignoreOnReport and not ns.IsIgnored(row.sender) then
		lines[#lines + 1] = "|cffaaaaaaOnce Blizzard takes the report, they go on your ignore list.|r"
	end
	tip.text2:SetText(table.concat(lines, "\n"))
	tip:SetHeight(tip.text:GetStringHeight() + tip.copyPanel:GetHeight() + tip.text2:GetStringHeight() + 64)
end

-- The game's own copy and paste keys. (No add-on may write the clipboard: CopyToClipboard is protected. So Copy
-- does what Endless Map's Copy buttons do: the message, all selected, under the keyboard; the box sees the player's
-- Ctrl+C, says it is copied and gives the keyboard back.)
local function Mac()
	return IsMacClient and IsMacClient()
end
function CopyKeys()
	return Mac() and "Cmd+C" or "Ctrl+C"
end
function PasteKeys()
	return Mac() and "Cmd+V" or "Ctrl+V"
end
local function CopyDown()
	return (IsControlKeyDown and IsControlKeyDown()) or (IsMetaKeyDown and IsMetaKeyDown())
end

local function MakeCopyPanel(f)
	local p = CreateFrame("Frame", nil, f, "BackdropTemplate")
	p:SetBackdrop({ bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
		edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", tile = true, tileSize = 16, edgeSize = 12,
		insets = { left = 3, right = 3, top = 3, bottom = 3 } })
	p:SetBackdropColor(0.25, 0.2, 0, 0.6)
	p:SetBackdropBorderColor(1, 0.82, 0, 1)
	-- 10 px from both sides of the helper; inside, 10 px clear of the panel's 12 px border on both sides:
	-- the copy box (its end caps reach 5 px past it) and the button end at the same line as the text
	p:SetPoint("TOPLEFT", f.text, "BOTTOMLEFT", -2, -8)
	p:SetSize(PANEL_W, 90)
	f.copyTitle = p:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	f.copyTitle:SetPoint("TOPLEFT", 10, -9)
	f.copyTitle:SetWidth(PANEL_W - 20)   -- inside the panel: a long line wraps
	f.copyTitle:SetJustifyH("LEFT")
	-- read-only: typing puts the message back; a click selects all of it for Ctrl+C
	local copy = CreateFrame("EditBox", nil, p, "InputBoxTemplate")
	copy:SetSize(PANEL_W - 20 - 6 - SELECT_W - 13, 20)
	copy:SetPoint("TOPLEFT", f.copyTitle, "BOTTOMLEFT", 6, -6)
	copy:SetAutoFocus(false)
	copy:SetScript("OnEditFocusGained", function(self)
		self:HighlightText()
		Update()
	end)
	copy:SetScript("OnEditFocusLost", function()
		Update()
	end)
	copy:SetScript("OnMouseUp", function(self)
		self:HighlightText()
	end)
	copy:SetScript("OnTextChanged", function(self, userInput)
		if userInput then
			self:SetText(self.message or "")
			self:HighlightText()
		end
	end)
	copy:SetScript("OnKeyDown", function(self, key)
		if key == "C" and CopyDown() then
			self.copying = true
		end
	end)
	copy:SetScript("OnKeyUp", function(self, key)
		if key == "C" and self.copying then   -- the game copied the selected message
			self.copying = nil
			f.copied = true
			self:ClearFocus()
			Update()
		end
	end)
	copy:SetScript("OnEscapePressed", copy.ClearFocus)
	copy:SetScript("OnEnterPressed", copy.ClearFocus)
	f.copy = copy
	local selectButton = CreateFrame("Button", nil, p, "UIPanelButtonTemplate")
	selectButton:SetSize(SELECT_W, 22)
	selectButton:SetPoint("LEFT", copy, "RIGHT", 13, 0)
	selectButton:SetText("Copy")
	selectButton:SetScript("OnClick", function()
		copy:SetFocus()
		copy:HighlightText()
	end)
	f.copyHint = p:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	f.copyHint:SetPoint("TOPLEFT", copy, "BOTTOMLEFT", -6, -6)
	f.copyHint:SetWidth(PANEL_W - 20)
	f.copyHint:SetJustifyH("LEFT")
	f.copyPanel = p
	f.copyGlow = MakeGlow(1, 0.82, 0)
end

local function Make()
	local f = CreateFrame("Frame", "SpamReporterTip", UIParent, "BackdropTemplate")
	f:SetBackdrop({ bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
		edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", tile = true, tileSize = 16, edgeSize = 16,
		insets = { left = 4, right = 4, top = 4, bottom = 4 } })
	f:SetBackdropColor(0, 0, 0, 0.9)
	f:SetFrameStrata("DIALOG")
	f:SetSize(WIDTH, 100)
	local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	title:SetPoint("TOPLEFT", 12, -10)
	title:SetText("SpamReporter")
	f.text = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	f.text:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -6)
	f.text:SetWidth(WIDTH - 24)
	f.text:SetJustifyH("LEFT")
	f.text:SetSpacing(3)
	tip = f
	MakeCopyPanel(f)
	f.text2 = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	f.text2:SetPoint("TOPLEFT", f.copyPanel, "BOTTOMLEFT", 2, -8)
	f.text2:SetWidth(WIDTH - 24)
	f.text2:SetJustifyH("LEFT")
	f.text2:SetSpacing(3)
	f.next = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
	f.next:SetSize(120, 22)
	f.next:SetPoint("BOTTOMRIGHT", -10, 10)
	f.next:SetText("Report next")
	f.next:SetScript("OnClick", function()
		ns.ReportNext(f.row.kind)
	end)
	f:SetScript("OnUpdate", function(_, dt)
		elapsed = elapsed + dt
		if elapsed >= 0.2 then
			elapsed = 0
			Update()
		end
	end)
	f:SetScript("OnHide", function()
		Glow({})
		HideGlow(f.copyGlow)
		f.copy:ClearFocus()
	end)
	f:Hide()
end

local AD = { gold = true, rmt = true, boost = true, craft = true, guild = true, group = true }

function ns.ShowTip(row)
	if not tip then
		Make()
	end
	tip.row = row
	tip.ad = AD[row.kind]
	tip.oldDetails = ReportFrame.Comment.EditBox:GetText()
	tip.copy.message = ns.DetailsText(row)
	tip.copied = nil
	tip.copy:SetText(tip.copy.message)
	tip.copy:SetCursorPosition(0)
	tip:ClearAllPoints()
	tip:SetPoint("TOPLEFT", ReportFrame, "TOPRIGHT", 6, 0)
	tip:Show()
	Update()
end
