-- Gamepad Wheel settings page (Options > AddOns > Gamepad Wheel).
-- Setup is done with the mouse: drag spells, items, toys, macros and mounts
-- onto slices, or use "Set..." for smart slices, emotes and folders.

local GW = GamepadWheel
local MAX = GW.MAX

local function Print(msg)
	print("|cff33ccffGamepad Wheel:|r " .. msg)
end

local function EditBoxOf(dialog)
	return (dialog.GetEditBox and dialog:GetEditBox()) or dialog.editBox or dialog.EditBox
end

---------------------------------------------------------------------------
-- Popups
---------------------------------------------------------------------------
StaticPopupDialogs["GAMEPADWHEEL_RESET"] = {
	text = "Reset Gamepad Wheel?\n\nThe wheel button is cleared, your bar slot goes back the way it was, and its macro is deleted. Your slices are kept.",
	button1 = "Reset",
	button2 = CANCEL or "Cancel",
	OnAccept = function() GW.Reset() end,
	timeout = 0, whileDead = true, hideOnEscape = true,
}

StaticPopupDialogs["GAMEPADWHEEL_RESETLAYOUT"] = {
	text = "Put the wheel back to the default slices?\n\nEvery slice and folder you set up is replaced.",
	button1 = "Reset slices",
	button2 = CANCEL or "Cancel",
	OnAccept = function() GW.ResetLayout() end,
	timeout = 0, whileDead = true, hideOnEscape = true,
}

StaticPopupDialogs["GAMEPADWHEEL_CLEARFOLDER"] = {
	text = "Clear %s?\n\nEverything inside it is removed too.",
	button1 = "Clear",
	button2 = CANCEL or "Cancel",
	OnAccept = function(_, data) if data then GW.ClearNow(data) end end,
	timeout = 0, whileDead = true, hideOnEscape = true,
}

local function TextPopup(key, text, onAccept)
	StaticPopupDialogs[key] = {
		text = text,
		button1 = ACCEPT or "Accept",
		button2 = CANCEL or "Cancel",
		hasEditBox = true,
		maxLetters = 255,
		editBoxWidth = 280,
		OnShow = function(self, data)
			local eb = EditBoxOf(self)
			if eb then
				eb:SetText(data and data.text or "")
				eb:SetFocus()
				eb:HighlightText()
			end
		end,
		OnAccept = function(self, data)
			local eb = EditBoxOf(self)
			if eb and data then onAccept(data.slot, eb:GetText()) end
		end,
		EditBoxOnEnterPressed = function(self)
			local dialog = self:GetParent()
			if dialog.data then onAccept(dialog.data.slot, self:GetText()) end
			dialog:Hide()
		end,
		EditBoxOnEscapePressed = function(self) self:GetParent():Hide() end,
		timeout = 0, whileDead = true, hideOnEscape = true,
	}
end

TextPopup("GAMEPADWHEEL_COMMAND",
	"Emote or chat command for this slice.\nFor example: /wave   /cheer   /s Hello!   /e tips their hat",
	function(slot, text) GW.SetCommand(slot, text) end)
TextPopup("GAMEPADWHEEL_FOLDER",
	"Folder name:",
	function(slot, text) GW.SetFolder(slot, text) end)

local function ShowTextPopup(key, slot, text)
	local d = StaticPopup_Show(key, nil, nil, { slot = slot, text = text })
	if d then
		d.data = { slot = slot, text = text }
		local eb = EditBoxOf(d)
		if eb then eb:SetText(text or ""); eb:HighlightText() end
	end
end

---------------------------------------------------------------------------
-- "Set..." chooser: smart slices, emote / command, folder.
---------------------------------------------------------------------------
local chooser = CreateFrame("Frame", "GamepadWheelChooser", UIParent, "BackdropTemplate")
chooser:SetFrameStrata("FULLSCREEN_DIALOG")
chooser:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1 })
chooser:SetBackdropColor(0, 0, 0, 0.92)
chooser:SetBackdropBorderColor(0.3, 0.7, 1, 1)
chooser:EnableMouse(true)
chooser:Hide()
chooser.buttons = {}

local function ChooserOptions(slot)
	local list = GW.EditList()
	local cur = list[slot]
	local opts = {}
	if cur and cur.kind == "folder" then
		opts[#opts + 1] = { "Rename folder...", function() ShowTextPopup("GAMEPADWHEEL_FOLDER", slot, cur.name) end }
		opts[#opts + 1] = { "Open folder", function() GW.editFolder = slot; GW.RefreshPanel() end }
		return opts
	end
	for _, key in ipairs(GW.SMART_ORDER) do
		opts[#opts + 1] = { GW.SMART[key].label .. " (smart)", function() GW.SetSlice(slot, { kind = "smart", smart = key }) end }
	end
	opts[#opts + 1] = { "Emote or command...", function()
		ShowTextPopup("GAMEPADWHEEL_COMMAND", slot, (cur and cur.kind == "command") and cur.text or "/")
	end }
	if not GW.editFolder then
		opts[#opts + 1] = { "Folder...", function() ShowTextPopup("GAMEPADWHEEL_FOLDER", slot, "") end }
	end
	return opts
end

local function ShowChooser(slot, anchor)
	if InCombatLockdown() then Print("Can't change the wheel in combat."); return end
	local opts = ChooserOptions(slot)
	opts[#opts + 1] = { CANCEL or "Cancel", function() end }
	for i, o in ipairs(opts) do
		local b = chooser.buttons[i]
		if not b then
			b = CreateFrame("Button", nil, chooser, "UIPanelButtonTemplate")
			b:SetSize(180, 22)
			b:SetPoint("TOPLEFT", 8, -8 - (i - 1) * 24)
			chooser.buttons[i] = b
		end
		b:SetText(o[1])
		b:SetScript("OnClick", function()
			chooser:Hide()
			o[2]()
		end)
		b:Show()
	end
	for i = #opts + 1, #chooser.buttons do chooser.buttons[i]:Hide() end
	chooser:SetSize(196, 16 + #opts * 24)
	chooser:ClearAllPoints()
	chooser:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -2)
	chooser:Show()
end

---------------------------------------------------------------------------
-- The page
---------------------------------------------------------------------------
local category
local refreshers

local function BuildSettings()
	local DB = GW.DB
	refreshers = {}

	local panel = CreateFrame("Frame")
	panel:Hide()
	panel.name = "Gamepad Wheel"
	panel:SetScript("OnHide", function() chooser:Hide() end)

	local title = panel:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
	title:SetPoint("TOPLEFT", 16, -16)
	title:SetText("Gamepad Wheel")

	local sub = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
	sub:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -6)
	sub:SetText("One button opens the wheel; the stick picks a slice, A uses it, B goes back. Out of combat only.")

	-- Wheel button
	local y = -64
	do
		local l = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
		l:SetPoint("TOPLEFT", 20, y - 6)
		l:SetText("Wheel button:")
		local b = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
		b:SetSize(240, 24)
		b:SetPoint("TOPLEFT", 140, y - 2)
		b:SetScript("OnClick", function() GW.StartPick() end)
		local clear = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
		clear:SetSize(70, 24)
		clear:SetPoint("LEFT", b, "RIGHT", 6, 0)
		clear:SetText("Clear")
		clear:SetScript("OnClick", function() GW.ClearButton() end)
		refreshers[#refreshers + 1] = function()
			b:SetText(GW.IsPicking() and "|cffffd100Press a button...|r" or GW.ButtonText())
		end
		y = y - 30

		local sl = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
		sl:SetPoint("TOPLEFT", 20, y - 6)
		sl:SetText("Choose with:")
		local sb = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
		sb:SetSize(240, 24)
		sb:SetPoint("TOPLEFT", 140, y - 2)
		sb:SetScript("OnClick", function()
			DB.stick = (DB.stick == "Left") and "Right" or "Left"
			GW.RefreshPanel()
		end)
		refreshers[#refreshers + 1] = function()
			sb:SetText((DB.stick == "Left" and "Left" or "Right") .. " stick (click to switch)")
		end
		y = y - 40
	end

	-- Slices
	local header = panel:CreateFontString(nil, "ARTWORK", "GameFontNormal")
	header:SetPoint("TOPLEFT", 16, y)
	local back = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
	back:SetSize(150, 22)
	back:SetPoint("LEFT", header, "RIGHT", 12, 0)
	back:SetText("< Back to main wheel")
	back:SetScript("OnClick", function() GW.editFolder = nil; chooser:Hide(); GW.RefreshPanel() end)
	refreshers[#refreshers + 1] = function()
		local f = GW.editFolder and GW.CDB.slices[GW.editFolder]
		header:SetText(f and ("Folder: " .. (f.name or "Folder")) or "Main wheel (slice 1 is at the top, then clockwise)")
		back:SetShown(f and true or false)
	end
	y = y - 26

	local ROW = 32
	for i = 1, MAX do
		local ry = y - (i - 1) * ROW
		local num = panel:CreateFontString(nil, "ARTWORK", "GameFontDisable")
		num:SetPoint("TOPLEFT", 18, ry - 8)
		num:SetText(i .. ".")

		local drop = CreateFrame("Button", nil, panel)
		drop:SetSize(28, 28)
		drop:SetPoint("TOPLEFT", 38, ry)
		drop:RegisterForClicks("LeftButtonUp")
		local bg = drop:CreateTexture(nil, "BACKGROUND")
		bg:SetPoint("TOPLEFT", -1, 1)
		bg:SetPoint("BOTTOMRIGHT", 1, -1)
		bg:SetColorTexture(0.3, 0.7, 1, 0.5)
		local icon = drop:CreateTexture(nil, "ARTWORK")
		icon:SetAllPoints()
		icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
		local plus = drop:CreateFontString(nil, "OVERLAY", "GameFontHighlightLarge")
		plus:SetPoint("CENTER")
		plus:SetText("+")
		drop:SetScript("OnReceiveDrag", function() GW.DropOn(i) end)
		drop:SetScript("OnClick", function() if GetCursorInfo() then GW.DropOn(i) end end)
		drop:SetScript("OnEnter", function(self)
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			GameTooltip:SetText("Slice " .. i)
			GameTooltip:AddLine("Drag a spell, item, toy, macro or mount here.", 1, 1, 1, true)
			GameTooltip:AddLine("Dropping on a folder adds it inside the folder.", 0.8, 0.8, 0.8, true)
			GameTooltip:Show()
		end)
		drop:SetScript("OnLeave", function() GameTooltip:Hide() end)

		local label = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
		label:SetPoint("TOPLEFT", 74, ry - 8)
		label:SetWidth(230)
		label:SetJustifyH("LEFT")
		label:SetWordWrap(false)

		local set = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
		set:SetSize(60, 22)
		set:SetPoint("TOPLEFT", 310, ry - 3)
		set:SetText("Set...")
		set:SetScript("OnClick", function(self) ShowChooser(i, self) end)

		local up = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
		up:SetSize(44, 22)
		up:SetPoint("LEFT", set, "RIGHT", 4, 0)
		up:SetText("Up")
		up:SetScript("OnClick", function() GW.Move(i, -1) end)

		local down = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
		down:SetSize(52, 22)
		down:SetPoint("LEFT", up, "RIGHT", 2, 0)
		down:SetText("Down")
		down:SetScript("OnClick", function() GW.Move(i, 1) end)

		local open = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
		open:SetSize(56, 22)
		open:SetPoint("LEFT", down, "RIGHT", 4, 0)
		open:SetText("Open")
		open:SetScript("OnClick", function() GW.editFolder = i; chooser:Hide(); GW.RefreshPanel() end)

		local clear = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
		clear:SetSize(56, 22)
		clear:SetPoint("TOPLEFT", set, "TOPLEFT", 226, 0)
		clear:SetText("Clear")
		clear:SetScript("OnClick", function() GW.Clear(i) end)

		refreshers[#refreshers + 1] = function()
			local s = GW.EditList()[i]
			label:SetText(GW.Describe(s))
			local tex = GW.IconFor(s)
			icon:SetTexture(tex)
			icon:SetShown(tex and true or false)
			plus:SetShown(not tex)
			up:SetEnabled(i > 1)
			down:SetEnabled(i < MAX)
			open:SetShown(s and s.kind == "folder" or false)
			clear:SetEnabled(s and true or false)
		end
	end
	y = y - MAX * ROW - 6

	local help = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
	help:SetPoint("TOPLEFT", 16, y)
	help:SetWidth(600)
	help:SetJustifyH("LEFT")
	help:SetText("Drag from your spellbook, bags, toy box, mount collection or macro window onto a slot. "
		.. "\"Set...\" adds a smart slice (picks from your bags each time), an emote or chat command, or a folder. "
		.. "Empty slots are skipped on the wheel.")
	y = y - 40

	local resetLayout = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
	resetLayout:SetSize(170, 24)
	resetLayout:SetPoint("TOPLEFT", 16, y)
	resetLayout:SetText("Default slices...")
	resetLayout:SetScript("OnClick", function() StaticPopup_Show("GAMEPADWHEEL_RESETLAYOUT") end)

	local reset = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
	reset:SetSize(200, 24)
	reset:SetPoint("LEFT", resetLayout, "RIGHT", 8, 0)
	reset:SetText("Reset Gamepad Wheel...")
	reset:SetScript("OnClick", function() StaticPopup_Show("GAMEPADWHEEL_RESET") end)

	local cmds = panel:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
	cmds:SetPoint("TOPLEFT", resetLayout, "BOTTOMLEFT", 0, -8)
	cmds:SetText("Slash commands: /gwheel (this page), /gwheel open, /gwheel bind, /gwheel reset, /gwheel debug")

	panel:SetScript("OnShow", function() GW.RefreshPanel() end)

	category = Settings.RegisterCanvasLayoutCategory(panel, "Gamepad Wheel")
	Settings.RegisterAddOnCategory(category)
end

GW.RefreshPanel = function()
	if refreshers then for _, f in ipairs(refreshers) do f() end end
end

function GW.OpenSettings()
	if category then Settings.OpenToCategory(category:GetID()) end
end

local loader = CreateFrame("Frame")
loader:RegisterEvent("PLAYER_LOGIN")
loader:SetScript("OnEvent", function() BuildSettings() end)
