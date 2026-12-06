-- Gamepad Wheel settings page (Options > AddOns > Gamepad Wheel).
-- Setup is done with the mouse. Everything can be added from inside this
-- page with the picker, so no other window needs to be open; dragging from
-- your spellbook or bags works too.

local GW = GamepadWheel
local MAX = GW.MAX

local function Print(msg)
	print("|cff33ccffGamepad Wheel:|r " .. msg)
end

local function EditBoxOf(dialog)
	return (dialog.GetEditBox and dialog:GetEditBox()) or dialog.editBox or dialog.EditBox
end

-- Row i on the current editing page -> slot number.
local function Abs(i)
	return ((GW.editPage or 1) - 1) * MAX + i
end

local function EditFolder(index)
	GW.editFolder, GW.editPage = index, 1
	GW.RefreshPanel()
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

TextPopup("GAMEPADWHEEL_ADDWHEEL",
	"Name for the new wheel:",
	function(_, text) GW.AddWheel(text) end)
TextPopup("GAMEPADWHEEL_RENAMEWHEEL",
	"Wheel name:",
	function(_, text) GW.RenameWheel(text) end)
StaticPopupDialogs["GAMEPADWHEEL_DELETEWHEEL"] = {
	text = "Delete the wheel \"%s\" and everything on it?",
	button1 = DELETE or "Delete",
	button2 = CANCEL or "Cancel",
	OnAccept = function() GW.DeleteWheel() end,
	timeout = 0, whileDead = true, hideOnEscape = true,
}

local function ShowTextPopup(key, slot, text)
	local d = StaticPopup_Show(key, nil, nil, { slot = slot, text = text })
	if d then
		d.data = { slot = slot, text = text }
		local eb = EditBoxOf(d)
		if eb then eb:SetText(text or ""); eb:HighlightText() end
	end
end

---------------------------------------------------------------------------
-- Picker: lists of your profession spells, bag items, toys, mounts, pets,
-- macros and emotes, read from the game. Click one to add it.
---------------------------------------------------------------------------
local PICK_ROWS = 10
local picker = CreateFrame("Frame", "GamepadWheelPicker", UIParent, "BackdropTemplate")
picker:SetSize(380, 470)
picker:SetFrameStrata("FULLSCREEN_DIALOG")
picker:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1 })
picker:SetBackdropColor(0.03, 0.05, 0.08, 0.96)
picker:SetBackdropBorderColor(0.3, 0.7, 1, 1)
picker:EnableMouse(true)
picker:EnableMouseWheel(true)
picker:Hide()

picker.title = picker:CreateFontString(nil, "ARTWORK", "GameFontNormal")
picker.title:SetPoint("TOPLEFT", 12, -10)
picker.title:SetPoint("RIGHT", -40, 0)
picker.title:SetJustifyH("LEFT")

local pickClose = CreateFrame("Button", nil, picker, "UIPanelCloseButton")
pickClose:SetPoint("TOPRIGHT", 2, 2)
pickClose:SetScript("OnClick", function() picker:Hide() end)

picker.status = picker:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
picker.status:SetPoint("BOTTOMLEFT", 12, 12)
picker.status:SetPoint("RIGHT", -12, 0)
picker.status:SetJustifyH("LEFT")

local tabs = {}
local pickState = { kind = "toys", list = {}, filtered = {}, offset = 0, slot = nil }

local search = CreateFrame("EditBox", nil, picker, "InputBoxTemplate")
search:SetSize(240, 20)
search:SetPoint("TOPLEFT", 18, -88)
search:SetAutoFocus(false)
local searchLabel = picker:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
searchLabel:SetPoint("LEFT", search, "RIGHT", 8, 0)
searchLabel:SetText("search")

local pickRows = {}
local function ApplyFilter()
	local q = (search:GetText() or ""):lower()
	wipe(pickState.filtered)
	for _, e in ipairs(pickState.list) do
		if q == "" or (e.name or ""):lower():find(q, 1, true) or (e.sub and tostring(e.sub):lower():find(q, 1, true)) then
			pickState.filtered[#pickState.filtered + 1] = e
		end
	end
	pickState.offset = 0
end

local function RefreshPicker()
	local f = pickState.filtered
	local maxOff = math.max(0, #f - PICK_ROWS)
	if pickState.offset > maxOff then pickState.offset = maxOff end
	for r = 1, PICK_ROWS do
		local row = pickRows[r]
		local e = f[pickState.offset + r]
		if e then
			row.entry = e
			row.icon:SetTexture(e.icon or GW.TEXT_ICON)
			row.name:SetText(e.name or "?")
			row.sub:SetText(e.sub or "")
			row:Show()
		else
			row.entry = nil
			row:Hide()
		end
	end
	for _, t in ipairs(tabs) do
		if t.kind == pickState.kind then t:LockHighlight() else t:UnlockHighlight() end
	end
	if #f == 0 then
		picker.status:SetText(#pickState.list == 0 and "Nothing found for this list." or "No matches.")
	elseif not picker.status.keep then
		picker.status:SetText(string.format("%d-%d of %d   (scroll for more)", pickState.offset + 1,
			math.min(#f, pickState.offset + PICK_ROWS), #f))
	end
	picker.status.keep = nil
end

local function LoadKind(kind)
	pickState.kind = kind
	pickState.list = GW.Source(kind)
	ApplyFilter()
	RefreshPicker()
end

search:SetScript("OnTextChanged", function() ApplyFilter(); RefreshPicker() end)
search:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
picker:SetScript("OnMouseWheel", function(_, delta)
	pickState.offset = math.max(0, pickState.offset - delta * 3)
	RefreshPicker()
end)

for i, t in ipairs(GW.SOURCE_ORDER) do
	local b = CreateFrame("Button", nil, picker, "UIPanelButtonTemplate")
	b:SetSize(86, 22)
	local col, row = (i - 1) % 4, math.floor((i - 1) / 4)
	b:SetPoint("TOPLEFT", 12 + col * 89, -32 - row * 24)
	b:SetText(t[2])
	b.kind = t[1]
	b:SetScript("OnClick", function() search:SetText(""); LoadKind(t[1]) end)
	tabs[#tabs + 1] = b
end

local function CopySlice(s)
	local c = {}
	for k, v in pairs(s) do c[k] = v end
	return c
end

for r = 1, PICK_ROWS do
	local row = CreateFrame("Button", nil, picker)
	row:SetSize(352, 32)
	row:SetPoint("TOPLEFT", 14, -116 - (r - 1) * 33)
	local hl = row:CreateTexture(nil, "HIGHLIGHT")
	hl:SetAllPoints()
	hl:SetColorTexture(0.3, 0.7, 1, 0.2)
	row.icon = row:CreateTexture(nil, "ARTWORK")
	row.icon:SetSize(28, 28)
	row.icon:SetPoint("LEFT", 2, 0)
	row.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	row.name = row:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
	row.name:SetPoint("LEFT", row.icon, "RIGHT", 8, 0)
	row.name:SetWidth(210)
	row.name:SetJustifyH("LEFT")
	row.name:SetWordWrap(false)
	row.sub = row:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
	row.sub:SetPoint("RIGHT", -6, 0)
	row.sub:SetWidth(90)
	row.sub:SetJustifyH("RIGHT")
	row.sub:SetWordWrap(false)
	row:SetScript("OnClick", function(self)
		local e = self.entry
		if not e then return end
		local slot = pickState.slot
		local list = GW.EditList()
		local intoFolder = slot and list[slot] and list[slot].kind == "folder"
		if not GW.AddSlice(slot, CopySlice(e.slice)) then return end
		if intoFolder then
			-- Adding into a folder from the main wheel: keep going.
			picker.status.keep = true
			picker.status:SetText("|cff33ff33Added " .. (e.name or "") .. " to " .. (list[slot].name or "the folder") .. ".|r")
			RefreshPicker()
		elseif slot then
			picker:Hide()  -- filled the slot you picked
		else
			picker.status.keep = true
			picker.status:SetText("|cff33ff33Added " .. (e.name or "") .. ".|r")
			RefreshPicker()
		end
	end)
	row:Hide()
	pickRows[r] = row
end

-- slot: a slot to fill (or a folder on the main wheel to add into), or nil
-- to add to the first free slot of what you're editing.
local function OpenPicker(slot, kind)
	if InCombatLockdown() then Print("Can't change the wheel in combat."); return end
	pickState.slot = slot
	local list = GW.EditList()
	local cur = slot and list[slot]
	local where
	if cur and cur.kind == "folder" then
		where = "Add to " .. (cur.name or "folder")
	elseif slot then
		where = "Choose for slot " .. slot
	else
		local f = GW.editFolder and GW.EditRoot()[GW.editFolder]
		where = "Add to " .. (f and (f.name or "folder") or "main wheel")
	end
	picker.title:SetText(where)
	picker:ClearAllPoints()
	local host = GW.editorWindow
	if host and host:IsShown() then
		picker:SetPoint("TOPLEFT", host, "TOPRIGHT", 4, -40)
		if picker:GetRight() and UIParent:GetRight() and picker:GetRight() > UIParent:GetRight() then
			picker:ClearAllPoints()
			picker:SetPoint("CENTER")
		end
	else
		picker:SetPoint("CENTER")
	end
	picker:Show()
	search:SetText("")
	LoadKind(kind or pickState.kind or "toys")
end
GW.OpenPicker = OpenPicker

---------------------------------------------------------------------------
-- "Set..." chooser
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
		opts[#opts + 1] = { "Edit folder", function() EditFolder(slot) end }
		opts[#opts + 1] = { "Add to folder...", function() OpenPicker(slot) end }
		for _, kind in ipairs({ "toys", "professions", "mounts", "pets", "emotes" }) do
			opts[#opts + 1] = { "Fill with " .. GW.FILL_LABEL[kind], function() GW.FillFolder(slot, kind) end }
		end
		opts[#opts + 1] = { "Rename folder...", function() ShowTextPopup("GAMEPADWHEEL_FOLDER", slot, cur.name) end }
		return opts
	end
	opts[#opts + 1] = { "Choose from a list...", function() OpenPicker(slot) end }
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
			b:SetSize(190, 22)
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
	chooser:SetSize(206, 16 + #opts * 24)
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

	-- The editor lives in Gamepad Wheel's own window. Opening Blizzard's
	-- Options from addon code (Y, /gwheel) runs Blizzard's window manager
	-- tainted, which can block actions in WoW Forever's gamepad UI; our own
	-- window is just shown.
	local win = CreateFrame("Frame", "GamepadWheelEditor", UIParent, "BackdropTemplate")
	win:SetSize(650, 600)
	win:SetPoint("CENTER")
	win:SetFrameStrata("HIGH")  -- below popups (DIALOG) and the picker
	win:SetToplevel(true)
	win:SetClampedToScreen(true)
	win:SetBackdrop({ bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background",
		edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
		tile = true, tileSize = 32, edgeSize = 32, insets = { left = 11, right = 12, top = 12, bottom = 11 } })
	win:EnableMouse(true)
	win:SetMovable(true)
	win:RegisterForDrag("LeftButton")
	win:SetScript("OnDragStart", win.StartMoving)
	win:SetScript("OnDragStop", win.StopMovingOrSizing)
	win:Hide()
	local close = CreateFrame("Button", nil, win, "UIPanelCloseButton")
	close:SetPoint("TOPRIGHT", -4, -4)
	close:SetScript("OnClick", function() win:Hide() end)
	-- Escape (or B on the controller) closes it; other keys pass through.
	win:EnableKeyboard(true)
	win:SetPropagateKeyboardInput(true)
	win:SetScript("OnKeyDown", function(self, key)
		local closeKey = (key == "ESCAPE" or key == "PAD2") and not GW.IsPicking()
		if not InCombatLockdown() then self:SetPropagateKeyboardInput(not closeKey) end
		if closeKey then self:Hide() end
	end)
	win:RegisterEvent("PLAYER_REGEN_DISABLED")
	win:SetScript("OnEvent", function(self) self:Hide() end)
	GW.editorWindow = win

	local panel = CreateFrame("Frame", nil, win)
	panel:SetPoint("TOPLEFT", 8, -6)
	panel:SetPoint("BOTTOMRIGHT", -8, 8)
	panel.name = "Gamepad Wheel"
	panel:SetScript("OnHide", function() chooser:Hide(); picker:Hide() end)

	local title = panel:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
	title:SetPoint("TOPLEFT", 16, -16)
	title:SetText("Gamepad Wheel")

	local sub = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
	sub:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -6)
	sub:SetText("One button opens the wheel; the stick picks a slice, A uses it, B goes back. Out of combat only.")

	-- Wheel button and stick
	local y = -60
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
		y = y - 28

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
		y = y - 36
	end

	-- Wheels: which one you're editing (the bumpers cycle them on the wheel)
	do
		local wl = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
		wl:SetPoint("TOPLEFT", 20, y - 6)
		wl:SetText("Wheels:")
		local prevW = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
		prevW:SetSize(30, 22)
		prevW:SetPoint("TOPLEFT", 140, y - 2)
		prevW:SetText("<")
		prevW:SetScript("OnClick", function() chooser:Hide(); picker:Hide(); GW.SelectEditWheel(-1) end)
		local wname = panel:CreateFontString(nil, "ARTWORK", "GameFontNormal")
		wname:SetPoint("LEFT", prevW, "RIGHT", 6, 0)
		wname:SetWidth(150)
		wname:SetWordWrap(false)
		local nextW = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
		nextW:SetSize(30, 22)
		nextW:SetPoint("LEFT", wname, "RIGHT", 6, 0)
		nextW:SetText(">")
		nextW:SetScript("OnClick", function() chooser:Hide(); picker:Hide(); GW.SelectEditWheel(1) end)
		local addW = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
		addW:SetSize(60, 22)
		addW:SetPoint("LEFT", nextW, "RIGHT", 10, 0)
		addW:SetText("Add")
		addW:SetScript("OnClick", function()
			ShowTextPopup("GAMEPADWHEEL_ADDWHEEL", nil, "Wheel " .. (#GW.Wheels() + 1))
		end)
		local renW = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
		renW:SetSize(70, 22)
		renW:SetPoint("LEFT", addW, "RIGHT", 4, 0)
		renW:SetText("Rename")
		renW:SetScript("OnClick", function()
			ShowTextPopup("GAMEPADWHEEL_RENAMEWHEEL", nil, GW.Wheels()[GW.editWheel or 1].name)
		end)
		local delW = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
		delW:SetSize(64, 22)
		delW:SetPoint("LEFT", renW, "RIGHT", 4, 0)
		delW:SetText("Delete")
		delW:SetScript("OnClick", function()
			StaticPopup_Show("GAMEPADWHEEL_DELETEWHEEL", GW.Wheels()[GW.editWheel or 1].name)
		end)
		refreshers[#refreshers + 1] = function()
			local ws = GW.Wheels()
			local w = GW.editWheel or 1
			wname:SetText((ws[w] and ws[w].name or "?") .. "  |cff808080(" .. w .. "/" .. #ws .. ")|r")
			prevW:SetEnabled(#ws > 1)
			nextW:SetEnabled(#ws > 1)
			addW:SetEnabled(#ws < GW.MAX_WHEELS)
			delW:SetEnabled(#ws > 1)
		end
		y = y - 32
	end

	-- Header: main wheel or folder (with pages, Back and Add)
	local header = panel:CreateFontString(nil, "ARTWORK", "GameFontNormal")
	header:SetPoint("TOPLEFT", 16, y - 4)
	header:SetWidth(250)
	header:SetJustifyH("LEFT")
	header:SetWordWrap(false)

	local back = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
	back:SetSize(70, 22)
	back:SetPoint("TOPLEFT", 270, y)
	back:SetText("< Back")
	back:SetScript("OnClick", function() chooser:Hide(); picker:Hide(); EditFolder(nil) end)

	local prev = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
	prev:SetSize(30, 22)
	prev:SetPoint("LEFT", back, "RIGHT", 6, 0)
	prev:SetText("<")
	prev:SetScript("OnClick", function() GW.editPage = math.max(1, (GW.editPage or 1) - 1); GW.RefreshPanel() end)
	local pageText = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
	pageText:SetPoint("LEFT", prev, "RIGHT", 4, 0)
	pageText:SetWidth(70)
	local nextB = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
	nextB:SetSize(30, 22)
	nextB:SetPoint("LEFT", pageText, "RIGHT", 4, 0)
	nextB:SetText(">")
	nextB:SetScript("OnClick", function() GW.editPage = math.min(GW.EditPages(), (GW.editPage or 1) + 1); GW.RefreshPanel() end)

	local add = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
	add:SetSize(80, 22)
	add:SetPoint("LEFT", nextB, "RIGHT", 8, 0)
	add:SetText("Add...")
	add:SetScript("OnClick", function() OpenPicker(nil) end)

	refreshers[#refreshers + 1] = function()
		local f = GW.editFolder and GW.EditRoot()[GW.editFolder]
		local pages = GW.EditPages()
		if (GW.editPage or 1) > pages then GW.editPage = pages end
		header:SetText(f and ("Folder: " .. (f.name or "Folder")) or "Slots (1 is at the top, then clockwise)")
		local inFolder = f and true or false
		back:SetShown(inFolder)
		prev:SetShown(inFolder)
		nextB:SetShown(inFolder)
		pageText:SetShown(inFolder)
		add:SetShown(inFolder)
		pageText:SetText("Page " .. (GW.editPage or 1) .. "/" .. pages)
		prev:SetEnabled((GW.editPage or 1) > 1)
		nextB:SetEnabled((GW.editPage or 1) < pages)
	end
	y = y - 28

	-- Slot rows (8 per page)
	local ROW = 32
	for i = 1, MAX do
		local ry = y - (i - 1) * ROW
		local num = panel:CreateFontString(nil, "ARTWORK", "GameFontDisable")
		num:SetPoint("TOPLEFT", 10, ry - 8)
		num:SetWidth(26)
		num:SetJustifyH("RIGHT")

		local drop = CreateFrame("Button", nil, panel)
		drop:SetSize(28, 28)
		drop:SetPoint("TOPLEFT", 40, ry)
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
		drop:SetScript("OnReceiveDrag", function() GW.DropOn(Abs(i)) end)
		drop:SetScript("OnClick", function()
			if GetCursorInfo() then
				GW.DropOn(Abs(i))
			else
				local s = GW.EditList()[Abs(i)]
				if s and s.kind == "folder" then EditFolder(Abs(i)) else OpenPicker(Abs(i)) end
			end
		end)
		drop:SetScript("OnEnter", function(self)
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			GameTooltip:SetText("Slot " .. Abs(i))
			GameTooltip:AddLine("Click to choose from a list (or open a folder).", 1, 1, 1, true)
			GameTooltip:AddLine("You can also drag a spell, item, toy, macro or mount here.", 0.8, 0.8, 0.8, true)
			GameTooltip:Show()
		end)
		drop:SetScript("OnLeave", function() GameTooltip:Hide() end)

		local label = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
		label:SetPoint("TOPLEFT", 76, ry - 8)
		label:SetWidth(228)
		label:SetJustifyH("LEFT")
		label:SetWordWrap(false)

		local set = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
		set:SetSize(60, 22)
		set:SetPoint("TOPLEFT", 310, ry - 3)
		set:SetText("Set...")
		set:SetScript("OnClick", function(self) ShowChooser(Abs(i), self) end)

		local up = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
		up:SetSize(44, 22)
		up:SetPoint("LEFT", set, "RIGHT", 4, 0)
		up:SetText("Up")
		up:SetScript("OnClick", function() GW.Move(Abs(i), -1) end)

		local down = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
		down:SetSize(52, 22)
		down:SetPoint("LEFT", up, "RIGHT", 2, 0)
		down:SetText("Down")
		down:SetScript("OnClick", function() GW.Move(Abs(i), 1) end)

		local clear = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
		clear:SetSize(56, 22)
		clear:SetPoint("LEFT", down, "RIGHT", 4, 0)
		clear:SetText("Clear")
		clear:SetScript("OnClick", function() GW.Clear(Abs(i)) end)

		refreshers[#refreshers + 1] = function()
			local a = Abs(i)
			num:SetText(a .. ".")
			local s = GW.EditList()[a]
			label:SetText(GW.Describe(s))
			local tex = GW.IconFor(s)
			icon:SetTexture(tex)
			icon:SetShown(tex and true or false)
			plus:SetShown(not tex)
			up:SetEnabled(a > 1)
			down:SetEnabled(a < GW.EditLimit())
			clear:SetEnabled(s and true or false)
		end
	end
	y = y - MAX * ROW - 4

	local help = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
	help:SetPoint("TOPLEFT", 16, y)
	help:SetWidth(600)
	help:SetJustifyH("LEFT")
	help:SetText("Click a slot's icon to pick from your profession spells, bag items, toys, mounts, pets, macros "
		.. "or emotes. Click a folder's icon to edit it; folders hold up to 40 (pages of 8, flipped with the bumpers). "
		.. "Set... has smart slices (including Quest items), emotes and folders. Add more wheels above; the bumpers cycle them.")
	y = y - 44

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

	-- Blizzard's Options gets a small page that opens the editor window.
	local stub = CreateFrame("Frame")
	stub:Hide()
	local st = stub:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
	st:SetPoint("TOPLEFT", 16, -16)
	st:SetText("Gamepad Wheel")
	local sd = stub:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
	sd:SetPoint("TOPLEFT", st, "BOTTOMLEFT", 0, -10)
	sd:SetWidth(560)
	sd:SetJustifyH("LEFT")
	sd:SetText("Gamepad Wheel has its own editor window. Open it here, with /gwheel, from the minimap addon menu, or with Y while the wheel is open.")
	local open = CreateFrame("Button", nil, stub, "UIPanelButtonTemplate")
	open:SetSize(160, 26)
	open:SetPoint("TOPLEFT", sd, "BOTTOMLEFT", 0, -14)
	open:SetText("Open editor")
	open:SetScript("OnClick", function() GW.OpenSettings() end)
	category = Settings.RegisterCanvasLayoutCategory(stub, "Gamepad Wheel")
	Settings.RegisterAddOnCategory(category)
end

GW.RefreshPanel = function()
	if refreshers then for _, f in ipairs(refreshers) do f() end end
end

function GW.OpenSettings()
	local win = GW.editorWindow
	if not win then return end
	if InCombatLockdown() then Print("The editor opens out of combat.") return end
	win:Show()
	win:Raise()
	GW.RefreshPanel()
end

local loader = CreateFrame("Frame")
loader:RegisterEvent("PLAYER_LOGIN")
loader:SetScript("OnEvent", function() BuildSettings() end)
