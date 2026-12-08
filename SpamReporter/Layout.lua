-- SpamReporter: a layout check, run in the game with /srep layout. It shows each view of the window in turn (the
-- Waiting overview, the list, Settings, Log, Scorecard, Chat stats, your chart, Achievements), then the yes / cancel box, a sample pop-up,
-- and the report helper if Blizzard's report window is open. For each it measures what the game drew:
--   - text that runs into other text or into a button, box, bar or scrolling area;
--   - text of ours cut short ("..."), or wider than its button (players' messages and names may be cut short:
--     those are marked mayTruncate);
--   - text or a control past the side of its window or of its scrolling area, or past the window's bottom;
--   - anything inside a bordered panel (a backdrop) that crosses the panel's border.
-- It also checks that every achievement icon loads. The findings go to chat, and to SpamReporterDB.layout (written
-- at /reload or logout). It changes nothing but which view shows; the view you had comes back.
local _, ns = ...

local CONTROLS = { Button = true, CheckButton = true, EditBox = true, Slider = true, StatusBar = true,
	ScrollFrame = true }
local SLACK = 1.5   -- pixels of touching that do not count

-- The box the text itself takes (a FontString's frame can be wider or taller than its text).
local function TextBox(fs, l, r, t, b)
	local sw, sh = fs:GetStringWidth(), fs:GetStringHeight()
	if sw < r - l then
		local j = fs:GetJustifyH()
		if j == "RIGHT" then
			l = r - sw
		elseif j == "CENTER" then
			local c = (l + r) / 2
			l, r = c - sw / 2, c + sw / 2
		else
			r = l + sw
		end
	end
	if sh < t - b then
		local j = fs:GetJustifyV()
		if j == "TOP" then
			b = t - sh
		elseif j == "BOTTOM" then
			t = b + sh
		else
			local c = (t + b) / 2
			t, b = c + sh / 2, c - sh / 2
		end
	end
	return l, r, t, b
end

local function Box(region)
	local l, r, t, b = region:GetLeft(), region:GetRight(), region:GetTop(), region:GetBottom()
	if not (l and r and t and b) then
		return nil
	end
	if region:GetObjectType() == "FontString" then
		l, r, t, b = TextBox(region, l, r, t, b)
	end
	return { l = l, r = r, t = t, b = b }
end

local function Name(region)
	local text = region.GetText and region:GetText()
	if type(text) == "string" and text ~= "" then
		text = text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|T.-|t", ""):gsub("\n", " ")
		if #text > 40 then
			text = text:sub(1, 37) .. "..."
		end
		return '"' .. text .. '"'
	end
	return "a " .. region:GetObjectType():lower()
end

-- Inside a frame with a backdrop: clear of its border (its insets).
local function Inner(frame)
	local box = Box(frame)
	local ins = frame.backdropInfo and frame.backdropInfo.insets
	if box and ins then
		box.l, box.r, box.t, box.b = box.l + ins.left, box.r - ins.right, box.t - ins.top, box.b + ins.bottom
	end
	return box
end

local function Within(parents, frame)
	local p = { [frame] = true }
	return setmetatable(p, { __index = parents })
end

-- Every shown text and control under `frame`, into `items`. `area`: the box things must stay inside, `scrolls`:
-- whether that box scrolls (then only its sides count). A scrolling area's content is a group of its own: compared
-- within itself only. A frame marked `covers` (drawn over the rest, like a player's chart) is looked at alone while
-- it shows.
local function Collect(frame, ctx, items, parents)
	for _, child in ipairs({ frame:GetChildren() }) do
		if child.covers and child:IsVisible() then
			Collect(child, ctx, items, Within(parents, child))
			return
		end
	end
	for _, region in ipairs({ frame:GetRegions() }) do
		local text = region.GetText and region:GetText()
		if region:GetObjectType() == "FontString" and region:IsVisible() and type(text) == "string" and text ~= ""
			and region:GetAlpha() > 0 then
			items[#items + 1] = { region = region, text = true, ctx = ctx, owner = frame, parents = parents }
		end
	end
	for _, child in ipairs({ frame:GetChildren() }) do
		if child:IsVisible() then
			local kind = child:GetObjectType()
			local bordered = child.backdropInfo ~= nil
			if CONTROLS[kind] or bordered then
				items[#items + 1] = { region = child, ctx = ctx, owner = frame, parents = parents }
			end
			local content = kind == "ScrollFrame" and child:GetScrollChild()
			if content then
				-- the scroll bar stays in this group; the content is a group of its own, held to the area's sides
				for _, sub in ipairs({ child:GetChildren() }) do
					if sub ~= content and sub:IsVisible() then
						items[#items + 1] = { region = sub, ctx = ctx, owner = child,
							parents = Within(parents, child) }
						Collect(sub, ctx, items, Within(Within(parents, child), sub))
					end
				end
				if content:IsVisible() then
					Collect(content, { area = Box(child), scrolls = true }, items,
						Within(Within(parents, child), content))
				end
			elseif bordered then   -- what is inside stays inside its border
				Collect(child, { area = Inner(child), border = true }, items, Within(parents, child))
			else
				Collect(child, ctx, items, Within(parents, child))
			end
		end
	end
end

local function Check(where, root, out)
	local items = {}
	Collect(root, { area = Inner(root), border = root.backdropInfo ~= nil }, items, { [root] = true })
	local boxes = {}
	for i, item in ipairs(items) do
		boxes[i] = Box(item.region)
	end
	local function Say(fmt, ...)
		out[#out + 1] = where .. ": " .. fmt:format(...)
	end
	for i, a in ipairs(items) do
		local ba, region = boxes[i], a.region
		if ba and a.text and not region.mayTruncate then
			if region.IsTruncated and region:IsTruncated() then
				Say("%s is cut short", Name(region))
			end
			local owner = a.owner
			if owner:GetObjectType() == "Button" and owner.GetFontString and owner:GetFontString() == region then
				local l, r = owner:GetLeft(), owner:GetRight()
				if l and r and (ba.l < l - SLACK or ba.r > r + SLACK) then
					Say("%s is wider than its button", Name(region))
				end
			end
		end
		local area = a.ctx.area
		if ba and area and not region.overScroll then
			local past = math.max(area.l - ba.l, ba.r - area.r)
			if not a.ctx.scrolls then
				past = math.max(past, area.b - ba.b)
			end
			if past > SLACK then
				Say("%s goes past the %s (%d px)", Name(region), a.ctx.border and "border" or "edge",
					math.floor(past + 0.5))
			end
		end
		for j = i + 1, #items do
			local b, bb = items[j], boxes[j]
			if ba and bb and a.ctx == b.ctx and (a.text or b.text) and not a.parents[b.region]
				and not b.parents[a.region] and a.owner ~= b.region and b.owner ~= a.region
				and not (region.overScroll or b.region.overScroll) then
				local w = math.min(ba.r, bb.r) - math.max(ba.l, bb.l)
				local h = math.min(ba.t, bb.t) - math.max(ba.b, bb.b)
				if w > SLACK and h > SLACK then
					Say("%s runs into %s (%dx%d px)", Name(region), Name(b.region), math.floor(w + 0.5),
						math.floor(h + 0.5))
				end
			end
		end
	end
end

-- Every achievement's icon: a texture that does not load has no file ID.
local function CheckIcons(out)
	local probe = UIParent:CreateTexture()
	probe:Hide()
	for _, a in ipairs(ns.ACHIEVEMENTS) do
		probe:SetTexture(nil)
		probe:SetTexture(a.icon)
		local id = probe:GetTextureFileID()
		if not id or id == 0 then
			out[#out + 1] = ("Achievements: the icon of %s does not load (%s)"):format(a.name, a.icon)
		end
	end
end

local running

function ns.LayoutCheck()
	if running then
		return
	end
	running = true
	local out = {}
	local before = ns.WindowView()
	local steps = {
		{ "Waiting", function() ns.ShowWindow("waiting") end },
		{ "List", function() ns.ShowWindow("list") end },
		{ "Settings", function() ns.ShowWindow("settings") end },
		{ "Log", function() ns.ShowWindow("log") end },
		{ "Scorecard", function() ns.ShowWindow("score") end },
		{ "Chat stats", function() ns.ShowWindow("chat") end },
		{ "Your chart", function() ns.ViewFrame("chat").showYou() end },
		{ "Achievements", function() ns.ShowWindow("achievements") end },
		{ "Community", function() ns.ShowWindow("community") end },
		{ "Share box", function() ns.ShowShare() end, function() return SpamReporterShare end },
		{ "Yes / cancel box", function()
			ns.Confirm({ title = "Reset chat stats?", accept = "Reset chat stats", text = "This forgets the messages "
				.. "you sent and heard, and every player you have heard, on all your characters.",
				onAccept = function() end })
		end, function() return SpamReporterConfirm end },
		{ "Pop-up", function() ns.ToastPreview() end, function() return SpamReporterToast end },
	}
	local i = 0
	local checked = {}
	local function Finish()
		SpamReporterConfirm:Hide()
		SpamReporterShare:Hide()
		ns.ToastPreview(true)
		if SpamReporterTip and SpamReporterTip:IsVisible() then
			Check("Report helper", SpamReporterTip, out)
			checked[#checked + 1] = "Report helper"
		else
			checked[#checked + 1] = "(not the report helper: open a report first)"
		end
		checked[#checked + 1] = "icons"
		CheckIcons(out)
		local win = ns.WindowFrame()
		local w, h = win:GetSize()
		if before then
			ns.ShowWindow(before)
		else
			win:Hide()
		end
		ns.db.layout = { at = date("%Y-%m-%d %H:%M"), version = ns.VERSION, size = ("%dx%d"):format(w, h),
			problems = out, checked = checked }
		print(("|cffffd100%s|r layout check at %dx%d: %s"):format(ns.TITLE, w, h,
			#out == 0 and "|cff40ff40nothing overlaps, is cut off or goes past an edge.|r" or (#out .. " problems:")))
		print("  Checked: " .. table.concat(checked, ", ") .. ".")
		for n = 1, math.min(#out, 12) do
			print("  " .. out[n])
		end
		if #out > 12 then
			print(("  ... and %d more: all of them are saved at /reload"):format(#out - 12))
		end
		running = nil
	end
	local function Step()
		if i > 0 then   -- measure what the last step showed
			local s = steps[i]
			Check(s[1], s[3] and s[3]() or ns.WindowFrame(), out)
			checked[#checked + 1] = s[1]
		end
		i = i + 1
		if not steps[i] then
			Finish()
			return
		end
		steps[i][2]()
		C_Timer.After(0.3, Step)
	end
	Step()
end
