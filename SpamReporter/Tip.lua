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

local tip
local elapsed = 0
local glows = {}

local function MakeGlow()
	local g = CreateFrame("Frame", nil, UIParent, "BackdropTemplate")
	g:SetBackdrop({ edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", edgeSize = 16 })
	g:SetBackdropBorderColor(0.2, 1, 0.2, 1)
	g:SetFrameStrata("FULLSCREEN_DIALOG")
	local pulse = g:CreateAnimationGroup()
	pulse:SetLooping("BOUNCE")
	local fade = pulse:CreateAnimation("Alpha")
	fade:SetFromAlpha(0.25)
	fade:SetToAlpha(1)
	fade:SetDuration(0.5)
	g.pulse = pulse
	g:Hide()
	return g
end

-- Outline these frames (the rest of the outlines hide).
local function Glow(targets)
	for i = 1, math.max(#targets, #glows) do
		local target = targets[i]
		if target then
			local g = glows[i] or MakeGlow()
			glows[i] = g
			g:ClearAllPoints()
			g:SetPoint("TOPLEFT", target, "TOPLEFT", -5, 5)
			g:SetPoint("BOTTOMRIGHT", target, "BOTTOMRIGHT", 5, -5)
			if not g:IsShown() then
				g:Show()
				g.pulse:Play()
			end
		elseif glows[i] then
			glows[i].pulse:Stop()
			glows[i]:Hide()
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

local function Update()
	local rf = ReportFrame
	if not rf:IsShown() then
		tip:Hide()
		return
	end
	if rf.ThankYouText:IsShown() then
		Glow({})
		tip.text:SetText("|cff40ff40Sent.|r Thank you.")
		tip.copyLabel:Hide()
		tip.copy:Hide()
		local nextRow = ns.NextRow(tip.row.kind) or ns.NextRow()
		tip.next:SetShown(nextRow ~= nil)
		tip:SetHeight(70)
		return
	end
	tip.next:Hide()
	tip.copyLabel:Show()
	tip.copy:Show()
	local reasonDone = rf.selectedMajorType == Enum.ReportMajorCategory.InappropriateCommunication
	local flags = rf.minorCategoryFlags and rf.minorCategoryFlags:GetFlags() or 0
	local spamDone = bit.band(flags, SPAM_FLAG) ~= 0
	local adDone = not tip.ad or bit.band(flags, AD_FLAG) ~= 0
	local detailsDone = spamDone and adDone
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
	local lines = {
		Step(reasonDone, "1. Reason: Inappropriate Communication"),
		Step(detailsDone, "2. Details: " .. ns.ReportDetails(tip.row.kind)),
		Step(false, "3. Press Report"),
	}
	if not ns.CanStillReport(tip.row) then
		lines[#lines + 1] = "|cffaaaaaaThe chat line has expired: this reports the player.|r"
	end
	-- "Report next" keeps the window open, and Blizzard empties the details box only when it closes
	if tip.oldDetails and tip.oldDetails ~= "" and rf.Comment.EditBox:GetText() == tip.oldDetails then
		lines[#lines + 1] = "|cffff8040The details box still has your last report's text: clear or replace it.|r"
	end
	tip.text:SetText(table.concat(lines, "\n"))
	tip:SetHeight(tip.text:GetStringHeight() + tip.copyLabel:GetStringHeight() + 82)
end

local function Make()
	local f = CreateFrame("Frame", "SpamReporterTip", UIParent, "BackdropTemplate")
	f:SetBackdrop({ bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
		edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", tile = true, tileSize = 16, edgeSize = 16,
		insets = { left = 4, right = 4, top = 4, bottom = 4 } })
	f:SetBackdropColor(0, 0, 0, 0.9)
	f:SetFrameStrata("DIALOG")
	f:SetSize(300, 100)
	local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	title:SetPoint("TOPLEFT", 12, -10)
	title:SetText("SpamReporter")
	f.text = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	f.text:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -6)
	f.text:SetWidth(276)
	f.text:SetJustifyH("LEFT")
	f.text:SetSpacing(3)
	f.copyLabel = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	f.copyLabel:SetPoint("TOPLEFT", f.text, "BOTTOMLEFT", 0, -10)
	f.copyLabel:SetWidth(276)
	f.copyLabel:SetJustifyH("LEFT")
	f.copyLabel:SetText("Optional, the message for the details box: click below, Ctrl+C, click Blizzard's details "
		.. "box, Ctrl+V.")
	-- read-only: typing puts the message back; a click selects all of it for Ctrl+C
	f.copy = CreateFrame("EditBox", nil, f, "InputBoxTemplate")
	f.copy:SetSize(270, 20)
	f.copy:SetPoint("TOPLEFT", f.copyLabel, "BOTTOMLEFT", 6, -4)
	f.copy:SetAutoFocus(false)
	f.copy:SetScript("OnEditFocusGained", function(self)
		self:HighlightText()
	end)
	f.copy:SetScript("OnMouseUp", function(self)
		self:HighlightText()
	end)
	f.copy:SetScript("OnTextChanged", function(self, userInput)
		if userInput then
			self:SetText(self.message or "")
			self:HighlightText()
		end
	end)
	f.copy:SetScript("OnEscapePressed", f.copy.ClearFocus)
	f.copy:SetScript("OnEnterPressed", f.copy.ClearFocus)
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
	end)
	f:Hide()
	tip = f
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
	tip.copy:SetText(tip.copy.message)
	tip.copy:SetCursorPosition(0)
	tip:ClearAllPoints()
	tip:SetPoint("TOPLEFT", ReportFrame, "TOPRIGHT", 6, 0)
	tip:Show()
	Update()
end
