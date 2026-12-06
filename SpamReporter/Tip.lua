-- SpamReporter: a small box beside Blizzard's report window saying what to pick, ticking each step as the player
-- does it. It only reads Blizzard's window (reading taints nothing); every pick and the Report click stay the
-- player's, as Blizzard requires: a reason or detail set by an add-on would block the report.
local _, ns = ...

local READY = "|TInterface\\RaidFrame\\ReadyCheck-Ready:14|t "
local WAITING = "|TInterface\\RaidFrame\\ReadyCheck-Waiting:14|t "
local AD_FLAG = Enum.ReportMinorCategory.Advertisement
local SPAM_FLAG = Enum.ReportMinorCategory.Spam

local tip
local elapsed = 0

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
		tip.text:SetText("|cff40ff40Sent.|r Thank you.")
		local nextRow = ns.NextRow(tip.row.kind) or ns.NextRow()
		tip.next:SetShown(nextRow ~= nil)
		tip:SetHeight(70)
		return
	end
	tip.next:Hide()
	local reasonDone = rf.selectedMajorType == Enum.ReportMajorCategory.InappropriateCommunication
	local flags = rf.minorCategoryFlags and rf.minorCategoryFlags:GetFlags() or 0
	local detailsDone = bit.band(flags, SPAM_FLAG) ~= 0 and (not tip.ad or bit.band(flags, AD_FLAG) ~= 0)
	local lines = {
		Step(reasonDone, "1. Reason: Inappropriate Communication"),
		Step(detailsDone, "2. Details: " .. ns.ReportDetails(tip.row.kind)),
		Step(false, "3. Press Report"),
	}
	if not ns.CanStillReport(tip.row) then
		lines[#lines + 1] = "|cffaaaaaaThe chat line has expired: this reports the player.|r"
	end
	tip.text:SetText(table.concat(lines, "\n"))
	tip:SetHeight(tip.text:GetStringHeight() + 40)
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
	tip:ClearAllPoints()
	tip:SetPoint("TOPLEFT", ReportFrame, "TOPRIGHT", 6, 0)
	tip:Show()
	Update()
end
