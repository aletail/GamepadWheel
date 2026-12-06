-- Gamepad Wheel
-- A radial wheel for WoW Forever's gamepad UI, for the things that shouldn't
-- take up a button: food, drink, mounts, hearthstone, toys, buffs, emotes...
--
--   Wheel button:  opens the wheel (any d-pad / face button on any LT/RT
--                  layer, or a bumper, stick click or keyboard key).
--   Stick:         points at a slice (right stick by default).
--   A:             uses the slice (or opens a folder).
--   B:             back out of a folder, or close the wheel.
--
-- Every slice is customizable in Options > AddOns > Gamepad Wheel (with the
-- mouse): drag a spell, item, toy, macro or mount onto it, or pick a smart
-- slice (best food, best drink, mount, hearthstone), an emote / chat command,
-- or a folder that opens a second wheel.
--
-- The wheel works out of combat only (it closes when combat starts).
--
-- How the wheel button works: for a d-pad or face button (on any trigger
-- layer) Gamepad Wheel puts a small macro into that slot of WoW Forever's
-- gamepad bar, the same way Gamepad Fishing and DpadHeal do. Other buttons get
-- a plain binding.

local ADDON = ...
local GW = {}
_G.GamepadWheel = GW

local MAX = 8              -- slices per wheel (a stick is accurate to about 8 directions)
local FOLDER_MAX = 40      -- slices in a folder (5 pages of 8)
local MAX_WHEELS = 5       -- wheels you can cycle through with the bumpers
local QUEST_PAGE = "quest" -- the quest items list, when there's more than one
local DEAD = 0.5           -- stick dead zone
local ICON = "Interface\\Icons\\"
local FOLDER_ICON = ICON .. "INV_Misc_Bag_08"
local TEXT_ICON = ICON .. "INV_Misc_Note_01"
local HEARTHSTONE = 6948

local DEFAULTS = {
	stick = "Right",   -- which stick points at slices: "Right" or "Left"
}

-- Per character (bars, spells and bags are per character).
local CHAR_DEFAULTS = {
	button = nil,   -- { slot = n, key = "PADDLEFT", layer = "LT", orig = {...} } or { key = "PADRSHOULDER" }
	slices = nil,   -- the wheel (filled from PRESET on first login)
}

local DB, CDB
local MACRO = "GW Wheel"
local OPEN_BUTTON = "GamepadWheelOpen"

local function Print(msg)
	print("|cff33ccffGamepad Wheel:|r " .. msg)
end

local function Phase()
	return GetCVarBool("ActionButtonUseKeyDown") and true or false
end

local function DeepCopy(t)
	if type(t) ~= "table" then return t end
	local c = {}
	for k, v in pairs(t) do c[k] = DeepCopy(v) end
	return c
end

---------------------------------------------------------------------------
-- Game API (with fallbacks for older names)
---------------------------------------------------------------------------
local function SpellName(id)
	if not id then return nil end
	if C_Spell and C_Spell.GetSpellName then return C_Spell.GetSpellName(id) end
	if GetSpellInfo then return (GetSpellInfo(id)) end
end
local function SpellIcon(id)
	if not id then return nil end
	if C_Spell and C_Spell.GetSpellTexture then return C_Spell.GetSpellTexture(id) end
	if GetSpellTexture then return GetSpellTexture(id) end
end

local GetInstant   = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
local GetInfo      = (C_Item and C_Item.GetItemInfo) or GetItemInfo
local GetItemSpellF = (C_Item and C_Item.GetItemSpell) or GetItemSpell
local GetCount     = (C_Item and C_Item.GetItemCount) or GetItemCount
local NumSlots     = (C_Container and C_Container.GetContainerNumSlots) or GetContainerNumSlots
local SlotLink     = (C_Container and C_Container.GetContainerItemLink) or GetContainerItemLink
local BAGS = NUM_BAG_SLOTS or 4

local function ItemID(link)
	return link and (GetInstant(link)) or nil
end
local function ItemIcon(id)
	if not id then return nil end
	local _, _, _, _, icon = GetInstant(id)
	return icon
end
local function ItemName(id)
	if not id then return nil end
	return (C_Item and C_Item.GetItemNameByID and C_Item.GetItemNameByID(id)) or (GetInfo(id))
end
local function ItemCount(id)
	return id and GetCount(id) or 0
end
local function IsToy(id)
	return id and PlayerHasToy and PlayerHasToy(id) and true or false
end

-- Calls fn(itemID, link) for every item in your bags; stops when fn returns true.
local function EachBagItem(fn)
	for bag = 0, BAGS do
		for slot = 1, (NumSlots(bag) or 0) do
			local link = SlotLink(bag, slot)
			local id = ItemID(link)
			if id and fn(id, link) then return end
		end
	end
end

---------------------------------------------------------------------------
-- Smart slices: pick the right thing from your bags each time the wheel opens.
---------------------------------------------------------------------------
local FOOD = SpellName(433) or "Food"    -- the "Food" buff every food item casts
local DRINK = SpellName(430) or "Drink"  -- the "Drink" buff

-- The best food or drink you can use: highest required level, then item level.
local function BestConsumable(buff)
	local level = UnitLevel("player") or 1
	local best, bestReq, bestIlvl
	local seen = {}
	EachBagItem(function(id)
		if seen[id] then return end
		seen[id] = true
		if GetItemSpellF(id) ~= buff then return end
		local _, _, _, ilvl, req = GetInfo(id)
		req, ilvl = req or 0, ilvl or 0
		if req > level then return end
		if not best or req > bestReq or (req == bestReq and ilvl > bestIlvl) then
			best, bestReq, bestIlvl = id, req, ilvl
		end
	end)
	return best
end

local function HasJournalMounts()
	if not (C_MountJournal and C_MountJournal.GetMountIDs and C_MountJournal.GetMountInfoByID) then return false end
	local ok, any = pcall(function()
		for _, id in ipairs(C_MountJournal.GetMountIDs()) do
			if select(11, C_MountJournal.GetMountInfoByID(id)) then return true end
		end
		return false
	end)
	return ok and any
end

local function BagMount()
	local found
	EachBagItem(function(id)
		local _, _, _, _, _, classID, subclassID = GetInstant(id)
		if classID == 15 and subclassID == 5 then found = id; return true end  -- miscellaneous / mount
	end)
	return found
end

local SMART = {
	food   = { label = "Best food",   icon = ICON .. "INV_Misc_Food_14",          none = "No food you can eat in your bags." },
	drink  = { label = "Best drink",  icon = ICON .. "INV_Drink_07",              none = "No drinks you can use in your bags." },
	mount  = { label = "Mount",       icon = ICON .. "Ability_Mount_RidingHorse", none = "No mount found (in your bags or mount collection)." },
	hearth = { label = "Hearthstone", icon = ICON .. "INV_Misc_Rune_01",          none = "No Hearthstone in your bags." },
	pet    = { label = "Random pet",  icon = ICON .. "INV_Box_PetCarrier_01",     none = "No pets in your collection." },
	quest  = { label = "Quest items", icon = ICON .. "INV_Misc_Note_02",          none = "No usable quest items in your bags." },
}
local SMART_ORDER = { "food", "drink", "mount", "hearth", "pet", "quest" }

-- Quest items: usable items from quests in your bags (the ones you have to
-- use on something). The "Quest items" smart slice: one item, A uses it;
-- more than one, A opens a list of them.
local QUEST_CLASS = (Enum and Enum.ItemClass and Enum.ItemClass.Questitem) or 12

local function QuestItems()
	local out, seen = {}, {}
	EachBagItem(function(id)
		if seen[id] then return end
		seen[id] = true
		local _, _, _, _, _, classID = GetInstant(id)
		if classID == QUEST_CLASS and GetItemSpellF(id) then out[#out + 1] = id end
	end)
	return out
end

local function QuestSlices()
	local out = {}
	for i, id in ipairs(QuestItems()) do out[i] = { kind = "item", id = id } end
	return out
end

-- Companion pets (WoW Forever's pet collection, C_PetJournal).
local function PetInfo(guid)
	if not (guid and C_PetJournal and C_PetJournal.GetPetInfoByPetID) then return nil end
	local ok, _, customName, _, _, _, _, _, name, icon = pcall(C_PetJournal.GetPetInfoByPetID, guid)
	if not ok or not name then return nil end
	return customName or name, icon
end

local function OwnsPets()
	if not (C_PetJournal and C_PetJournal.GetNumPets) then return false end
	local ok, _, owned = pcall(C_PetJournal.GetNumPets)
	return ok and (owned or 0) > 0
end

-- Summoning the same pet again puts it away (as in the pet collection).
local function PetMacro(guid)
	return "/run C_PetJournal.SummonPetByGUID(\"" .. guid .. "\")"
end

---------------------------------------------------------------------------
-- The default wheel. Slice 1 is at the top; the rest go clockwise.
---------------------------------------------------------------------------
local function Cmd(text, label) return { kind = "command", text = text, label = label } end
local PRESET = {
	[1] = { kind = "smart", smart = "food" },
	[2] = { kind = "smart", smart = "drink" },
	[3] = { kind = "smart", smart = "mount" },
	[4] = { kind = "smart", smart = "hearth" },
	[5] = { kind = "folder", name = "Toys", slices = {}, autofill = "toys" },
	[6] = { kind = "folder", name = "Buffs", slices = {} },
	[7] = { kind = "folder", name = "Professions", slices = {}, autofill = "professions" },
	[8] = { kind = "folder", name = "Emotes", slices = {
		Cmd("/wave", "Wave"), Cmd("/bow", "Bow"), Cmd("/cheer", "Cheer"), Cmd("/thank", "Thank"),
		Cmd("/dance", "Dance"), Cmd("/laugh", "Laugh"), Cmd("/salute", "Salute"), Cmd("/sit", "Sit"),
	} },
}

---------------------------------------------------------------------------
-- Wheels. You can have up to MAX_WHEELS; the bumpers cycle through them on
-- the main wheel (like the pages of Forever's own radial). Each has a name
-- and 8 slots. Stored per character in CDB.wheels.
---------------------------------------------------------------------------
local function Wheels() return CDB.wheels end
local function WheelCount() return CDB and CDB.wheels and #CDB.wheels or 0 end
-- The slots of wheel w (the main wheel's 8 slots, folders inside).
local function Root(w)
	local wh = CDB.wheels[w or 1] or CDB.wheels[1]
	return wh.slices
end
GW.Root, GW.Wheels, GW.MAX_WHEELS = Root, Wheels, MAX_WHEELS

---------------------------------------------------------------------------
-- What a slice does right now: its secure attributes, icon and name.
---------------------------------------------------------------------------
local Resolve

local function FolderIcon(s)
	if s.icon then return s.icon end
	for i = 1, FOLDER_MAX do
		local c = s.slices and s.slices[i]
		if c and c.kind ~= "command" then
			local r = Resolve(c)
			if r and r.icon then return r.icon end
		end
	end
	return FOLDER_ICON
end

local function CountSlices(list)
	local n = 0
	for i = 1, FOLDER_MAX do if list and list[i] then n = n + 1 end end
	return n
end

Resolve = function(s)
	if not s then return nil end
	local r = {}
	if s.kind == "spell" then
		r.name = SpellName(s.id) or ("spell " .. tostring(s.id))
		r.icon = SpellIcon(s.id)
		r.attrs = { type = "spell", spell = SpellName(s.id) or s.id }
	elseif s.kind == "item" then
		r.name = ItemName(s.id) or ("item " .. tostring(s.id))
		r.icon = ItemIcon(s.id)
		r.count = ItemCount(s.id)
		if r.count > 0 then
			r.attrs = { type = "item", item = "item:" .. s.id }
		else
			r.missing = r.name .. " isn't in your bags."
		end
	elseif s.kind == "toy" then
		r.name = ItemName(s.id) or ("toy " .. tostring(s.id))
		r.icon = ItemIcon(s.id)
		r.attrs = { type = "toy", toy = s.id }
	elseif s.kind == "pet" then
		local name, icon = PetInfo(s.guid)
		r.name = name or s.name or "Pet"
		r.icon = icon or s.icon
		if name then
			r.attrs = { type = "macro", macrotext = PetMacro(s.guid) }
		else
			r.missing = r.name .. " isn't in your pet collection."
		end
	elseif s.kind == "macro" then
		r.name = s.name
		local i = GetMacroIndexByName(s.name or "")
		if i and i > 0 then
			r.icon = select(2, GetMacroInfo(i))
			r.attrs = { type = "macro", macro = s.name }
		else
			r.missing = "The macro \"" .. tostring(s.name) .. "\" no longer exists."
		end
	elseif s.kind == "command" then
		r.name = s.label or s.text
		r.text = s.label or s.text   -- shown as text on the slice
		r.attrs = { type = "macro", macrotext = s.text }
	elseif s.kind == "folder" then
		r.name = s.name or "Folder"
		r.folder = true
		r.icon = FolderIcon(s)
		r.sub = CountSlices(s.slices) .. " inside"
	elseif s.kind == "smart" then
		local def = SMART[s.smart] or SMART.food
		r.name = def.label
		r.icon = def.icon
		local id
		if s.smart == "food" then id = BestConsumable(FOOD)
		elseif s.smart == "drink" then id = BestConsumable(DRINK)
		elseif s.smart == "hearth" then id = ItemCount(HEARTHSTONE) > 0 and HEARTHSTONE or nil
		end
		if s.smart == "quest" then
			local items = QuestItems()
			r.quest = true
			if #items == 0 then
				r.missing = def.none
			elseif #items == 1 then
				local qid = items[1]
				r.name = ItemName(qid) or r.name
				r.icon = ItemIcon(qid) or r.icon
				r.count = ItemCount(qid)
				r.sub = "Quest item"
				r.attrs = { type = "item", item = "item:" .. qid }
			else
				r.folder = true
				r.icon = ItemIcon(items[1]) or r.icon
				r.sub = #items .. " quest items"
			end
		elseif s.smart == "pet" then
			if OwnsPets() then
				r.sub = "Random favorite"
				r.attrs = { type = "macro", macrotext = "/run C_PetJournal.SummonRandomPet(C_PetJournal.HasFavoritePets())" }
			else
				r.missing = def.none
			end
		elseif s.smart == "mount" then
			local bag = BagMount()
			if HasJournalMounts() then
				r.sub = "Random favorite"
				r.attrs = { type = "macro", macrotext = "/dismount [mounted]\n/run if not IsMounted() then C_MountJournal.SummonByID(0) end" }
			elseif bag then
				r.icon = ItemIcon(bag) or r.icon
				r.sub = ItemName(bag)
				r.attrs = { type = "macro", macrotext = "/dismount [mounted]\n/use [nomounted] item:" .. bag }
			else
				r.missing = def.none
			end
		elseif id then
			r.icon = ItemIcon(id) or r.icon
			r.count = ItemCount(id)
			r.sub = ItemName(id)
			r.attrs = { type = "item", item = "item:" .. id }
		else
			r.missing = def.none
		end
	end
	return r
end

---------------------------------------------------------------------------
-- The wheel. It's drawn like WoW Forever's own radial menu (Start), with the
-- same art, layout and sounds (see Blizzard_Gamepad/UI/Radials/GamepadRadial).
-- Slot 1 is at the top and the rest go clockwise; empty slots stay empty.
---------------------------------------------------------------------------
local HIGHLIGHT_DISTANCE = 150   -- Blizzard's values
local ICON_DISTANCE = 20
local HIGHLIGHT_ROTATION_CORRECTION = 270

-- Blizzard numbers its segments counter-clockwise from east; ours go
-- clockwise from north. Slot p -> Blizzard segment id.
local function BlizzID(p) return ((2 - (p - 1)) % 8) + 1 end
local SEGMENT_CENTER = {  -- by Blizzard id
	{ 150, 0 }, { 112, 112 }, { 0, 150 }, { -112, 112 },
	{ -150, 0 }, { -112, -112 }, { 0, -150 }, { 112, -112 },
}
local LABEL_OFFSET = {    -- by Blizzard id: where the label sits from the icon
	{ 60, 0 }, { 30, 45 }, { 0, 60 }, { -30, 45 },
	{ -60, 0 }, { -30, -45 }, { 0, -60 }, { 30, -45 },
}

local function Sound(key)
	local id = type(SOUNDKIT) == "table" and SOUNDKIT[key]
	if id then PlaySound(id) end
end

local function Atlas(tex, name, useSize)
	local ok = pcall(tex.SetAtlas, tex, name, useSize)
	return ok and tex:GetAtlas() ~= nil
end

local wheel = CreateFrame("Frame", "GamepadWheelFrame", UIParent)
wheel:SetSize(400, 590)
wheel:SetPoint("CENTER", UIParent, "CENTER", 312, 0)  -- where Forever's own radial sits
wheel:SetFrameStrata("DIALOG")
wheel:Hide()

local wBackground = wheel:CreateTexture(nil, "OVERLAY", nil, -3)
wBackground:SetPoint("CENTER", 0, 10)
if not Atlas(wBackground, "gamepad-radial-menu-wheelbg", true) then
	-- Fallback (outside WoW Forever): a dark disc.
	wBackground:SetSize(400, 400)
	wBackground:SetColorTexture(0, 0, 0, 0.6)
	local mask = wheel:CreateMaskTexture()
	mask:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
	mask:SetAllPoints(wBackground)
	wBackground:AddMaskTexture(mask)
end

-- Secure buttons can't be anchored to textures, so the slices hang off this
-- invisible frame at the wheel art's center.
local wCenter = CreateFrame("Frame", nil, wheel)
wCenter:SetSize(1, 1)
wCenter:SetPoint("CENTER", wheel, "CENTER", 0, 10)

local wHighlight = wheel:CreateTexture(nil, "OVERLAY", nil, -2)
if not Atlas(wHighlight, "gamepad-radial-menu-selected", true) then
	wHighlight:SetSize(90, 90)
	wHighlight:SetColorTexture(1, 0.8, 0.2, 0.25)
end
wHighlight:Hide()

local wHeader = wheel:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
wHeader:SetPoint("BOTTOM", wheel, "TOP", 0, 25)
wHeader:SetTextColor(1, 1, 1)

-- Page dots (folders with more than 8), like the Main Menu's.
local wPageBG = wheel:CreateTexture(nil, "OVERLAY", nil, -2)
wPageBG:SetPoint("TOP", wHeader, "BOTTOM", 0, 4)
Atlas(wPageBG, "gamepad-radial-menu-toptext", true)
local pageDots = {}
for i = 1, FOLDER_MAX / MAX do
	local d = wheel:CreateTexture(nil, "OVERLAY")
	d:SetSize(15, 15)
	pageDots[i] = d
end

-- Controller button icons. GetBindingText gives the game's own icon for the
-- connected controller (Xbox / PlayStation) as text, so nothing of
-- Blizzard's is touched (using Blizzard's icon template from an addon
-- taints the gamepad UI and causes "blocked action" popups).
local function Prompt(parent, binding)
	local f = CreateFrame("Frame", nil, parent)
	f:SetSize(26, 26)
	f.text = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	f.text:SetPoint("CENTER")
	f.binding = binding
	function f:Refresh() self.text:SetText(GetBindingText(self.binding)) end
	return f
end
local promptLB = Prompt(wheel, "PADLSHOULDER")
local promptRB = Prompt(wheel, "PADRSHOULDER")

-- Bottom panel: the selected slice's name, a detail line, and A / B.
local wFooter = wheel:CreateTexture(nil, "OVERLAY", nil, -1)
wFooter:SetPoint("CENTER", wheel, "BOTTOM", 0, -5)
Atlas(wFooter, "gamepad-radial-menu-bottomtext", true)
local wName = wheel:CreateFontString(nil, "OVERLAY", "GameFontNormal")
wName:SetPoint("CENTER", wFooter, "CENTER", 0, 22)
wName:SetWidth(300)
local wSub = wheel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
wSub:SetPoint("TOP", wName, "BOTTOM", 0, -3)
wSub:SetWidth(320)
local promptA = Prompt(wheel, "PAD1")
local promptB = Prompt(wheel, "PAD2")
local promptY = Prompt(wheel, "PAD4")
local wEdit = wheel:CreateFontString(nil, "OVERLAY", "GameFontNormal")
local wUse = wheel:CreateFontString(nil, "OVERLAY", "GameFontNormal")
local wBack = wheel:CreateFontString(nil, "OVERLAY", "GameFontNormal")
promptA:SetPoint("TOP", wFooter, "CENTER", -110, -14)
wUse:SetPoint("LEFT", promptA, "RIGHT", 4, 0)
wUse:SetText("Use")
promptB:SetPoint("TOP", wFooter, "CENTER", -20, -14)
wBack:SetPoint("LEFT", promptB, "RIGHT", 4, 0)
promptY:SetPoint("TOP", wFooter, "CENTER", 70, -14)
wEdit:SetPoint("LEFT", promptY, "RIGHT", 4, 0)
wEdit:SetText("Edit")

local navOwner = CreateFrame("Frame")
local page          -- nil = main wheel, or the index of the folder that's open
local folderPage, pageCount = 1, 1   -- pages of 8 inside a folder
local curWheel = 1  -- which wheel is showing (the bumpers cycle them on the main wheel)
local shown = {}    -- [position 1-8] = { index = i, slice = s, r = resolved } (nil = empty)
local selected = 1
local lastRootPos   -- where you were on the main wheel before opening a folder

local PRESS = [[
	if down ~= nil and down ~= self:GetAttribute("pressphase") then return false end
]]
local ATTRS = { "type", "spell", "item", "toy", "macro", "macrotext" }

-- Where things go for slot p (relative to the wheel art's center).
local function SegmentGeometry(p)
	local id = BlizzID(p)
	local deg = (id - 1) * 45
	local cx, cy = SEGMENT_CENTER[id][1], SEGMENT_CENTER[id][2]
	local ix = cx - ICON_DISTANCE * math.cos(math.rad(deg))
	local iy = cy - ICON_DISTANCE * math.sin(math.rad(deg))
	local hx = HIGHLIGHT_DISTANCE * math.cos(math.rad(deg))
	local hy = HIGHLIGHT_DISTANCE * math.sin(math.rad(deg))
	return ix, iy, hx, hy, math.rad(deg - HIGHLIGHT_ROTATION_CORRECTION), LABEL_OFFSET[id][1], LABEL_OFFSET[id][2]
end

local sliceButtons = {}
for i = 1, MAX do
	local ix, iy, hx, hy, rot, lx, ly = SegmentGeometry(i)
	local b = CreateFrame("Button", "GamepadWheelSlice" .. i, wheel, "SecureActionButtonTemplate, SecureHandlerBaseTemplate")
	b:SetSize(56, 56)
	b:SetPoint("CENTER", wCenter, "CENTER", ix, iy)
	b:RegisterForClicks("AnyDown", "AnyUp")
	b:SetAttribute("pressphase", true)
	b:WrapScript(b, "OnClick", PRESS)
	b.icon = b:CreateTexture(nil, "ARTWORK")
	b.icon:SetSize(42, 42)
	b.icon:SetPoint("CENTER")
	local mask = b:CreateMaskTexture()
	mask:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
	mask:SetAllPoints(b.icon)
	b.icon:AddMaskTexture(mask)
	b.text = b:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	b.text:SetPoint("CENTER")
	b.text:SetWidth(70)
	b.count = b:CreateFontString(nil, "OVERLAY", "NumberFontNormal")
	b.count:SetPoint("BOTTOMRIGHT", -4, 4)
	b.label = wheel:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	b.label:SetSize(90, 40)
	b.label:SetWordWrap(true)
	b.label:SetPoint("CENTER", b, "CENTER", lx, ly)
	b.disabled = wheel:CreateTexture(nil, "OVERLAY", nil, -1)
	if Atlas(b.disabled, "gamepad-radial-menu-disabled", true) then
		b.disabled:SetPoint("CENTER", wBackground, "CENTER", hx, hy)
		b.disabled:SetRotation(rot)
	end
	b.disabled:Hide()
	b.hx, b.hy, b.rot = hx, hy, rot
	b:SetScript("OnEnter", function(self) GW.Select(self.pos) end)
	b:HookScript("OnClick", function(self, _, down)
		if down ~= nil and down ~= Phase() then return end
		GW.SliceUsed(self.pos)
	end)
	b.pos = i
	b:Hide()
	sliceButtons[i] = b
end

local function CurrentList()
	if page == QUEST_PAGE then return QuestSlices() end
	if page then
		local f = Root(curWheel)[page]
		return f and f.slices or {}
	end
	return Root(curWheel)
end

local function AngleOf(pos)
	return (pos - 1) * 45
end

-- The filled slot closest to an angle (0 = up, clockwise).
local function Nearest(deg)
	local best, bestD
	for pos = 1, MAX do
		if shown[pos] then
			local d = math.abs(((deg - AngleOf(pos)) + 180) % 360 - 180)
			if not bestD or d < bestD then best, bestD = pos, d end
		end
	end
	return best
end

-- The slot whose segment an angle falls in (nil if it's empty).
local function SectorAt(deg)
	local pos = math.floor(((deg + 22.5) % 360) / 45) + 1
	return shown[pos] and pos or nil
end

local function FirstFilled()
	for pos = 1, MAX do if shown[pos] then return pos end end
end

function GW.Select(pos)
	if not wheel:IsShown() or InCombatLockdown() then return end
	local e = pos and shown[pos]
	if not e then
		wHighlight:Hide()
		wName:SetText(FirstFilled() and "" or "Empty")
		wSub:SetText(FirstFilled() and "" or "Add slices in /gwheel")
		return
	end
	if pos ~= selected or not wHighlight:IsShown() then Sound("GAMEPAD_RADIAL_MENU_HIGHLIGHT") end
	selected = pos
	local b = sliceButtons[pos]
	wHighlight:ClearAllPoints()
	wHighlight:SetPoint("CENTER", wBackground, "CENTER", b.hx, b.hy)
	wHighlight:SetRotation(b.rot)
	wHighlight:SetDesaturated(e.r.missing and true or false)
	wHighlight:Show()
	wName:SetText(e.r.name or "")
	if e.r.missing then
		wSub:SetText("|cffff6060" .. e.r.missing .. "|r")
	else
		wSub:SetText(e.r.sub or "")
	end
	wUse:SetText(e.r.folder and "Open" or "Use")
	SetOverrideBindingClick(navOwner, true, "PAD1", "GamepadWheelSlice" .. pos, "LeftButton")
	SetOverrideBindingClick(navOwner, true, "ENTER", "GamepadWheelSlice" .. pos, "LeftButton")
end

local function LayoutPages()
	local paging = pageCount > 1
	wPageBG:SetShown(paging)
	promptLB:SetShown(paging)
	promptRB:SetShown(paging)
	local w = pageCount * 15 + (pageCount - 1) * 5
	for i, d in ipairs(pageDots) do
		if paging and i <= pageCount then
			d:ClearAllPoints()
			d:SetPoint("TOPLEFT", wHeader, "BOTTOM", -w / 2 + (i - 1) * 20, -24)
			local active = page and folderPage or curWheel
			if not Atlas(d, "gamepad-radialgamemenu-cursorbg-" .. (i == active and "neutral" or "inactive")) then
				d:SetColorTexture(1, 0.82, 0, i == active and 1 or 0.3)
			end
			d:Show()
		else
			d:Hide()
		end
	end
	promptLB:ClearAllPoints()
	promptLB:SetPoint("RIGHT", pageDots[1], "LEFT", -3, -2)
	promptRB:ClearAllPoints()
	promptRB:SetPoint("LEFT", pageDots[math.max(1, pageCount)], "RIGHT", 3, -2)
end

function GW.Layout()
	if InCombatLockdown() or not CDB then return end
	if curWheel > WheelCount() then curWheel = 1 end
	local list = CurrentList()
	if page == QUEST_PAGE and #list < 2 then
		-- Down to one (or none) while the list was open: back to the wheel.
		page, selected, folderPage = nil, lastRootPos or 1, 1
		list = CurrentList()
	end
	wipe(shown)
	if page then
		-- Folders: their slices fill the wheel in order, 8 per page.
		local all = {}
		for i = 1, FOLDER_MAX do
			if list[i] then all[#all + 1] = { index = i, slice = list[i] } end
		end
		pageCount = math.max(1, math.ceil(#all / MAX))
		if folderPage > pageCount then folderPage = pageCount end
		for k = (folderPage - 1) * MAX + 1, math.min(#all, folderPage * MAX) do
			shown[k - (folderPage - 1) * MAX] = all[k]
		end
	else
		-- Main wheel: slot n is position n. The page dots are your wheels.
		pageCount = WheelCount()
		for i = 1, MAX do
			if list[i] then shown[i] = { index = i, slice = list[i] } end
		end
	end
	local phase = Phase()
	for pos, b in ipairs(sliceButtons) do
		for _, a in ipairs(ATTRS) do b:SetAttribute(a, nil) end
		local e = shown[pos]
		if e then
			e.r = Resolve(e.slice) or {}
			for k, v in pairs(e.r.attrs or {}) do b:SetAttribute(k, v) end
			b:SetAttribute("pressphase", phase)
			if e.r.text then
				b.icon:Hide()
				b.text:SetText(e.r.text)
				b.label:SetText("")
			else
				b.icon:SetTexture(e.r.icon or TEXT_ICON)
				b.icon:Show()
				b.text:SetText("")
				b.label:SetText(e.r.name or "")
			end
			local off = e.r.missing and true or false
			b.icon:SetDesaturated(off)
			b.disabled:SetShown(off and b.disabled:GetAtlas() ~= nil)
			if off then b.label:SetTextColor(0.5, 0.5, 0.5) else b.label:SetTextColor(1, 0.82, 0) end
			b.text:SetTextColor(off and 0.5 or 1, off and 0.5 or 1, off and 0.5 or 1)
			b.count:SetText((e.r.count and e.r.count > 1) and e.r.count or "")
			b.label:Show()
			b:Show()
		else
			b.label:Hide()
			b.disabled:Hide()
			b:Hide()
		end
	end
	for _, pr in ipairs({ promptLB, promptRB, promptA, promptB, promptY }) do pr:Refresh() end
	local title
	if page == QUEST_PAGE then
		title = "Quest items"
	elseif page then
		title = Root(curWheel)[page] and Root(curWheel)[page].name or "Folder"
	else
		title = WheelCount() > 1 and (CDB.wheels[curWheel].name or ("Wheel " .. curWheel)) or "Gamepad Wheel"
	end
	wHeader:SetText(title)
	wBack:SetText(page and "Back" or "Close")
	LayoutPages()
	GW.BindPages()
	if not FirstFilled() then
		wHighlight:Hide()
		SetOverrideBindingClick(navOwner, true, "PAD1", "GamepadWheelNav", "Back")
		GW.Select(nil)
	else
		if not shown[selected] then selected = FirstFilled() end
		GW.Select(selected)
	end
end

-- Insecure helper the d-pad and B click while the wheel is open.
local DIR = { Up = 0, Right = 90, Down = 180, Left = 270 }
local nav = CreateFrame("Button", "GamepadWheelNav", UIParent)
nav:RegisterForClicks("AnyDown")
nav:SetScript("OnClick", function(_, button)
	if button == "Back" then GW.Back(); return end
	if button == "Edit" then GW.EditFromWheel(); return end
	if button == "PrevPage" then GW.FlipPage(-1); return end
	if button == "NextPage" then GW.FlipPage(1); return end
	local pos = DIR[button] and Nearest(DIR[button])
	if pos then GW.Select(pos) end
end)

-- Bindings are only touched when something changes: changing them makes
-- Forever's gamepad UI update itself, and doing that from addon code at
-- the wrong moment (combat starting or ending) can taint it.
local navBound = false
local function BindNav()
	navBound = true
	ClearOverrideBindings(navOwner)
	SetOverrideBindingClick(navOwner, true, "PADDUP", "GamepadWheelNav", "Up")
	SetOverrideBindingClick(navOwner, true, "PADDRIGHT", "GamepadWheelNav", "Right")
	SetOverrideBindingClick(navOwner, true, "PADDDOWN", "GamepadWheelNav", "Down")
	SetOverrideBindingClick(navOwner, true, "PADDLEFT", "GamepadWheelNav", "Left")
	SetOverrideBindingClick(navOwner, true, "PAD2", "GamepadWheelNav", "Back")
	SetOverrideBindingClick(navOwner, true, "PAD4", "GamepadWheelNav", "Edit")
	SetOverrideBindingClick(navOwner, true, "ESCAPE", "GamepadWheelNav", "Back")
end

-- Bumpers flip pages in a folder with more than 8 slices (unless a bumper
-- is the wheel button itself).
function GW.BindPages()
	if InCombatLockdown() or not wheel:IsShown() then return end
	local own = CDB.button and not CDB.button.slot and CDB.button.key
	for key, dir in pairs({ PADLSHOULDER = "PrevPage", PADRSHOULDER = "NextPage" }) do
		if own ~= key then
			if pageCount > 1 then
				SetOverrideBindingClick(navOwner, true, key, "GamepadWheelNav", dir)
			else
				SetOverrideBinding(navOwner, true, key, nil)
			end
		end
	end
end

function GW.FlipPage(dir)
	if InCombatLockdown() or pageCount <= 1 then return end
	if page then
		folderPage = ((folderPage - 1 + dir) % pageCount) + 1
		selected = 1
	else
		curWheel = ((curWheel - 1 + dir) % pageCount) + 1
		CDB.lastWheel = curWheel
		lastRootPos = nil
	end
	Sound("GAMEPAD_RADIAL_MENU_TAB_OVER")
	GW.Layout()
end

wheel:EnableMouseWheel(true)
wheel:SetScript("OnMouseWheel", function(_, delta) GW.FlipPage(delta > 0 and -1 or 1) end)

function GW.Open()
	GW.Step("open wheel")
	if not CDB then return end
	if InCombatLockdown() then Print("The wheel works out of combat only."); return end
	curWheel = math.min(CDB.lastWheel or 1, math.max(1, WheelCount()))
	page, selected, folderPage = nil, lastRootPos or 1, 1
	wheel:Show()
	Sound("GAMEPAD_RADIAL_MENU_OPEN")
	BindNav()
	GW.Layout()
end

function GW.Close()
	GW.Step("close wheel")
	if InCombatLockdown() then return end
	if navBound then
		navBound = false
		ClearOverrideBindings(navOwner)
	end
	if wheel:IsShown() then
		Sound("GAMEPAD_RADIAL_MENU_CLOSE")
		wheel:Hide()
	end
end

-- Y on the wheel: close it and open the settings page at what you were
-- looking at (the main wheel, or the open folder and its page).
function GW.EditFromWheel()
	if InCombatLockdown() then return end
	local folder, pg = page, folderPage
	if folder == QUEST_PAGE then folder = nil end  -- quest items fill themselves: edit the wheel
	GW.Close()
	GW.editWheel = curWheel
	GW.editFolder, GW.editPage = folder, folder and pg or 1
	C_Timer.After(0, function() if GW.OpenSettings then GW.OpenSettings(true) end end)
end

function GW.Toggle()
	if wheel:IsShown() then GW.Close() else GW.Open() end
end

function GW.OpenFolder(index)
	GW.Step("open folder")
	if InCombatLockdown() then return end
	lastRootPos = selected
	page, selected, folderPage = index, 1, 1
	GW.Layout()
end

function GW.Back()
	if InCombatLockdown() then return end
	if page then
		page, selected, folderPage = nil, lastRootPos or 1, 1
		GW.Layout()
	else
		GW.Close()
	end
end

-- A slice was pressed (A, Enter or a mouse click). The secure button has
-- already done its action; this handles folders, missing things and closing.
function GW.SliceUsed(pos)
	GW.Step("used slice " .. tostring(pos))
	local e = pos and shown[pos]
	if not e or not e.r then return end
	if e.r.folder then
		local target = e.r.quest and QUEST_PAGE or e.index
		C_Timer.After(0, function() GW.OpenFolder(target) end)
	elseif e.r.missing then
		Print(e.r.missing)
	else
		if not page then lastRootPos = pos end
		C_Timer.After(0, function()
			GW.Close()
			GW.WatchPlacement()
		end)
	end
end

---------------------------------------------------------------------------
-- Placing things in the world. Some toys and spells (campfires, ground
-- spells...) wait for a confirm click after you use them. Forever's own
-- action bar sends that click for you; after a wheel slice, A places it
-- (the game's "click" binding) and B cancels, until placement ends.
---------------------------------------------------------------------------
local aimOwner = CreateFrame("Frame")
local aiming, aimStart = false, 0

local function PadHeld(binding)
	local ok, held = pcall(function()
		local dev = C_GamePad.GetActiveDeviceID()
		local state = dev and C_GamePad.GetDeviceMappedState(dev)
		local i = state and C_GamePad.ButtonBindingToIndex(binding)
		return i and state.buttons[i + 1] or false
	end)
	return ok and held or false
end

local function StopAiming()
	if not aiming then return end
	aiming = false
	aimOwner:SetScript("OnUpdate", nil)
	if not InCombatLockdown() then ClearOverrideBindings(aimOwner) end
end
GW.StopAiming = StopAiming

local aimCancel = CreateFrame("Button", "GamepadWheelAimCancel", UIParent)
aimCancel:RegisterForClicks("AnyDown")
aimCancel:SetScript("OnClick", function()
	if SpellStopTargeting then SpellStopTargeting() end
	StopAiming()
end)

function GW.WatchPlacement()
	if InCombatLockdown() or not (SpellIsTargeting and SpellIsTargeting()) then return end
	aiming, aimStart = true, GetTime()
	local bound = false
	aimOwner:SetScript("OnUpdate", function()
		if not SpellIsTargeting() or InCombatLockdown() then
			StopAiming()
			return
		end
		-- Switch A over only once the press that used the slice is released.
		if not bound and (not PadHeld("PAD1") or GetTime() - aimStart > 1) then
			bound = true
			SetOverrideBinding(aimOwner, true, "PAD1", "CAMERAORSELECTORMOVE")
			SetOverrideBindingClick(aimOwner, true, "PAD2", "GamepadWheelAimCancel", "LeftButton")
			Print(GetBindingText("PAD1") .. ": place it    " .. GetBindingText("PAD2") .. ": cancel")
		end
	end)
end

---------------------------------------------------------------------------
-- Reading the stick while the wheel is open
---------------------------------------------------------------------------
local function MappedSticks()
	local ok, sticks = pcall(function()
		local dev = C_GamePad.GetActiveDeviceID()
		local st = dev and C_GamePad.GetDeviceMappedState(dev)
		return st and st.sticks
	end)
	return ok and sticks or nil
end

-- Sticks. For an addon, taking stick input (EnableGamePadStick) takes both
-- sticks: unlike Forever's own radial, the game ignores an addon asking to
-- pass one stick on. So the wheel reads the stick you choose with straight
-- from the controller, and holds stick input (so a flick never turns the
-- camera) except while you push the other stick with the choosing stick
-- centered: then it lets go, and the left stick moves you as usual.
-- Forever calls the sticks "Movement" (left) and "Camera" (right).
local CHOOSE_STICK = { Right = "Camera", Left = "Movement" }
local OTHER_STICK = { Right = "Movement", Left = "Camera" }
local PUSHED = 0.01      -- the game reports 0 for a centered stick
local capturing = false

-- x, y and how far it's pushed (0-1) for a stick by Forever's name.
local function StickState(config)
	local ok, x, y, len = pcall(function()
		local dev = C_GamePad.GetActiveDeviceID()
		local state = dev and C_GamePad.GetDeviceMappedState(dev)
		if not (state and state.sticks) then return nil end
		local index
		if C_GamePad.StickIndexToConfigName then
			for i = 1, (state.stickCount or #state.sticks) do
				if C_GamePad.StickIndexToConfigName(i - 1) == config then index = i; break end
			end
		end
		index = index or (config == "Movement" and 1 or 2)
		local s = state.sticks[index]
		if not s then return nil end
		return s.x, s.y, s.len or math.sqrt(s.x * s.x + s.y * s.y)
	end)
	if ok then return x, y, len end
end
GW.StickState = StickState
GW.MappedSticks = MappedSticks

local function Capture(on)
	if on == capturing or not wheel.EnableGamePadStick then return end
	if pcall(wheel.EnableGamePadStick, wheel, on) then capturing = on end
end

-- An earlier test build paused camera turning through the camera speed
-- settings instead; this puts back any speeds it saved.
function GW.ReleaseCamera()
	local saved = DB and DB.savedCamera
	if not saved then return end
	DB.savedCamera = nil
	for cv, v in pairs(saved) do SetCVar(cv, v) end
end

local stickEvents = {}  -- per stick name, for /gwheel debug
GW.stickEvents = stickEvents
if wheel.EnableGamePadStick then
	wheel:SetScript("OnGamepadStick", function(_, stick)
		stickEvents[stick] = (stickEvents[stick] or 0) + 1
		return false
	end)
end

wheel:SetScript("OnShow", function()
	GW.Step("wheel shown")
end)
wheel:SetScript("OnHide", function()
	GW.Step("wheel hidden")
	Capture(false)
end)

wheel:SetScript("OnUpdate", function()
	-- Forever's own radial (Start) and ours never show together. (Checked
	-- here rather than hooking Blizzard's frame, which could taint it.)
	if type(GamepadRadial) == "table" and GamepadRadial.IsShown and GamepadRadial:IsShown() then
		GW.Close()
		return
	end
	local mode = DB.stick == "Left" and "Left" or "Right"
	local x, y, len = StickState(CHOOSE_STICK[mode])
	local _, _, otherLen = StickState(OTHER_STICK[mode])
	Capture((len or 0) > PUSHED or (otherLen or 0) <= PUSHED)
	if x and y and (x * x + y * y) > DEAD * DEAD then
		local pos = SectorAt(math.deg(math.atan2(x, y)) % 360)
		if pos and (pos ~= selected or not wHighlight:IsShown()) then GW.Select(pos) end
	end
end)


-- The wheel button presses this (through its slot macro or binding).
local openBtn = CreateFrame("Button", OPEN_BUTTON, UIParent)
openBtn:SetSize(1, 1)
openBtn:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", 0, 0)
openBtn:SetAlpha(0)
openBtn:EnableMouse(false)
openBtn:RegisterForClicks("AnyDown", "AnyUp")
openBtn:SetScript("OnClick", function(_, _, down)
	if down ~= nil and down ~= Phase() then return end
	GW.Toggle()
end)

---------------------------------------------------------------------------
-- Forever's gamepad bar (same approach as Gamepad Fishing). The d-pad and
-- face buttons are "...TopBarActionButton1-8" in two groups of four: d-pad on
-- the left, face buttons on the right. The bar changes what they hold for
-- LT/RT layers.
---------------------------------------------------------------------------
local SIDE = {
	PADDUP = { "dpad", "top" }, PADDDOWN = { "dpad", "bottom" },
	PADDLEFT = { "dpad", "left" }, PADDRIGHT = { "dpad", "right" },
	PAD4 = { "face", "top" }, PAD1 = { "face", "bottom" },
	PAD3 = { "face", "left" }, PAD2 = { "face", "right" },
}

local barCache = {}
local barAll = {}

local function BarButtonSized(f)
	if not (f and f.IsVisible and f:IsVisible()) then return false end
	local w, h = f:GetSize()
	return w and h and w >= 8 and h >= 8 and w <= 100 and h <= 100
end

local lastScan = 0
local function ScanBar(force)
	if not force and GetTime() - lastScan < 5 then return end
	lastScan = GetTime()
	wipe(barCache)
	wipe(barAll)
	local groups = {}
	local getName = UIParent.GetName
	local f = EnumerateFrames()
	while f do
		local ok, name = pcall(getName, f)
		if ok and name and name:find("^GamepadMainActionBarFrame") and name:find("ActionButton%d+$") then
			barAll[#barAll + 1] = f
			local n = name:match("TopBarActionButton(%d+)$")
			if n and BarButtonSized(f) then
				local g = math.floor((tonumber(n) - 1) / 4) + 1
				groups[g] = groups[g] or {}
				local x, y = f:GetCenter()
				if x and y then table.insert(groups[g], { f = f, x = x, y = y }) end
			end
		end
		f = EnumerateFrames(f)
	end
	local list = {}
	for _, g in pairs(groups) do
		if #g >= 2 then
			local sx = 0
			for _, b in ipairs(g) do sx = sx + b.x end
			g.x = sx / #g
			list[#list + 1] = g
		end
	end
	if #list < 2 then return end
	table.sort(list, function(a, b) return a.x < b.x end)
	local named = { dpad = list[1], face = list[#list] }
	for base, where in pairs(SIDE) do
		local best
		for _, b in ipairs(named[where[1]]) do
			local side = where[2]
			if not best
				or (side == "top" and b.y > best.y) or (side == "bottom" and b.y < best.y)
				or (side == "left" and b.x < best.x) or (side == "right" and b.x > best.x) then
				best = b
			end
		end
		barCache[base] = best and best.f
	end
end

local function BarButtonFor(base)
	if not SIDE[base] then return nil end
	local f = barCache[base]
	if not BarButtonSized(f) then
		ScanBar()
		f = barCache[base]
	end
	return BarButtonSized(f) and f or nil
end

local function FrameAction(f)
	local a = f and rawget(f, "action")
	if type(a) ~= "number" and f and f.GetAttribute then a = f:GetAttribute("action") end
	return (type(a) == "number" and a > 0) and a or nil
end

local function HeldLayer()
	local ok, layer = pcall(function()
		local dev = C_GamePad.GetActiveDeviceID()
		local state = dev and C_GamePad.GetDeviceMappedState(dev)
		if not state then return nil end
		local function Held(binding)
			local i = C_GamePad.ButtonBindingToIndex(binding)
			return i and state.buttons[i + 1] or false
		end
		local lt, rt = Held("PADLTRIGGER"), Held("PADRTRIGGER")
		if lt and rt then return "LT+RT" end
		return (lt and "LT") or (rt and "RT") or nil
	end)
	return ok and layer or nil
end

local function LayerText(layer)
	return (layer:gsub("LT", GetBindingText("PADLTRIGGER")):gsub("RT", GetBindingText("PADRTRIGGER")))
end

local function ButtonText(b)
	if not b then return "not set" end
	if b.slot and not b.key then
		return (b.layer and (LayerText(b.layer) .. " layer, ") or "") .. "bar slot " .. b.slot
	end
	if b.slot and b.layer then return LayerText(b.layer) .. " + " .. GetBindingText(b.key) end
	if b.slot then
		local f = BarButtonFor(b.key)
		local onLayer = f and FrameAction(f) and FrameAction(f) ~= b.slot
		return GetBindingText(b.key) .. (onLayer and " (trigger layer)" or "")
	end
	return GetBindingText(b.key)
end
GW.ButtonText = function() return ButtonText(CDB and CDB.button) end

---------------------------------------------------------------------------
-- The wheel button's slot macro
---------------------------------------------------------------------------
local function Pickup(kind, idOrName)
	if kind == "spell" then
		((C_Spell and C_Spell.PickupSpell) or PickupSpell)(idOrName)
	elseif kind == "macro" then
		local i = GetMacroIndexByName(idOrName)
		if i and i > 0 then PickupMacro(i) end
	elseif kind == "item" then
		((C_Item and C_Item.PickupItem) or PickupItem)(idOrName)
	end
end

local function ReadSlot(slot)
	if not HasAction(slot) then return { kind = "empty" } end
	local kind, id = GetActionInfo(slot)
	if kind == "spell" then return { kind = "spell", id = id } end
	if kind == "macro" then
		local name = GetActionText(slot)
		if name == MACRO then return { kind = "empty" } end
		return { kind = "macro", name = name }
	end
	if kind == "item" then return { kind = "item", id = id } end
	return { kind = kind or "unknown", id = id }
end

local function HoldsOurs(slot)
	return HasAction(slot) and GetActionInfo(slot) == "macro" and GetActionText(slot) == MACRO
end

local function EnsureMacro()
	local body = "/click " .. OPEN_BUTTON .. " LeftButton" .. (Phase() and " true" or "")
	local icon = "INV_Misc_Bag_08"
	local idx = GetMacroIndexByName(MACRO)
	if idx and idx > 0 then
		local _, _, curBody = GetMacroInfo(idx)
		if curBody ~= body then EditMacro(idx, MACRO, icon, body) end
		return idx
	end
	local _, numChar = GetNumMacros()
	if numChar >= (MAX_CHARACTER_MACROS or 30) then return nil end
	return CreateMacro(MACRO, icon, body, true)
end

-- Put the slot back the way it was before Gamepad Wheel.
local function RestoreSlot()
	local b = CDB and CDB.button
	if not (b and b.slot) or InCombatLockdown() then return end
	if HoldsOurs(b.slot) then
		local o = b.orig or { kind = "empty" }
		if GetCursorInfo() then ClearCursor() end
		if o.kind == "empty" then
			PickupAction(b.slot)
		else
			Pickup(o.kind, o.kind == "macro" and o.name or o.id)
			PlaceAction(b.slot)
		end
		ClearCursor()
	end
end

function GW.SyncSlot()
	GW.Step("update bar slot")
	if not CDB or InCombatLockdown() then return end
	if GetCursorInfo() then C_Timer.After(0.5, GW.SyncSlot); return end
	local b = CDB.button
	if b and b.slot then
		if not HoldsOurs(b.slot) then
			b.orig = ReadSlot(b.slot)
			local idx = EnsureMacro()
			if idx then
				PickupMacro(idx)
				PlaceAction(b.slot)
				ClearCursor()
			else
				Print("Your character macro slots are full; free one so Gamepad Wheel can use the bar.")
			end
		else
			EnsureMacro()
		end
	else
		local idx = GetMacroIndexByName(MACRO)
		if idx and idx > 0 then DeleteMacro(idx) end
	end
end

local keyOwner = CreateFrame("Frame")
function GW.ApplyKeys()
	if not CDB or InCombatLockdown() then return end
	local b = CDB.button
	local want = (b and not b.slot and b.key) or false
	if want == GW.appliedKey then return end  -- nothing to change
	if GW.appliedKey then ClearOverrideBindings(keyOwner) end
	if want then SetOverrideBindingClick(keyOwner, true, want, OPEN_BUTTON, "LeftButton") end
	GW.appliedKey = want
end

function GW.Refresh()
	GW.SyncSlot()
	GW.ApplyKeys()
end

---------------------------------------------------------------------------
-- Picking the wheel button. The settings window stays open: while picking,
-- controller presses come here (not to the menu). A d-pad or face button,
-- with the triggers you hold, names a slot on Forever's gamepad bar, worked
-- out the way the bar itself does (Blizzard_GamepadActionBars:
-- ActionBindingUtil). Anything else gets a plain binding.
---------------------------------------------------------------------------
-- The settings page (Settings.lua) replaces GW.RefreshPanel with its own.
GW.RefreshPanel = function() end
local function RefreshPanel() GW.RefreshPanel() end

-- Position of each button within a bar (Forever's page unit slot IDs):
-- d-pad left, up, right, down, then face left, up, right, down.
local BAR_POSITION = {
	PADDLEFT = 1, PADDUP = 2, PADDRIGHT = 3, PADDDOWN = 4,
	PAD3 = 5, PAD4 = 6, PAD2 = 7, PAD1 = 8,
}
-- No trigger: top bar; LT: left bar; RT: right bar; both: bottom bar.
local LAYER_OFFSET = { [""] = 0, LT = 8, RT = 16, ["LT+RT"] = 24 }

-- The action slot a button + layer uses on the bar's current page, or nil
-- and the reason.
local function BarSlotFor(key, layer)
	local pos = BAR_POSITION[key]
	if not pos then return nil end
	local id = LAYER_OFFSET[layer or ""] + pos
	if id >= 5 and id <= 8 then
		return nil, "WoW Forever keeps " .. GetBindingText(key) .. " for itself without a trigger. Hold LT and/or RT with it, or use the d-pad."
	end
	local page = 1
	local main = _G.GamepadMainActionBarFrame
	local tracker = main and main.PageUnit and main.PageUnit.PageTracker
	if tracker and type(tracker.currentPage) == "number" then page = tracker.currentPage end
	if page < 1 or page > 3 then
		return nil, "Switch your gamepad bar back to a normal page (1-3) first."
	end
	local ok, first = pcall(C_GamepadUI.GetFirstGamepadActionStorageSlotIndex)
	if not ok or type(first) ~= "number" then return nil, "Couldn't read the gamepad bar." end
	-- 28 storage slots per page: 32 positions minus the 4 reserved ones.
	return first + 28 * (page - 1) + (id - 1) - (id >= 5 and 4 or 0)
end
GW.BarSlotFor = BarSlotFor

local picking, pickStart
local catcher = CreateFrame("Frame", nil, UIParent)
catcher:SetFrameStrata("FULLSCREEN_DIALOG")
catcher:SetToplevel(true)
catcher:Hide()

-- After a pick (or cancel), the catcher keeps swallowing presses until the
-- button you pressed is released, or a moment passes: WoW Forever's menus
-- act on the release, so letting it through would click or close things.
local draining, drainKey, drainStart = false, nil, 0
local function FinishCatcher()
	draining, drainKey = false, nil
	catcher:SetScript("OnKeyDown", nil)
	catcher:SetScript("OnKeyUp", nil)
	catcher:SetScript("OnGamePadButtonDown", nil)
	catcher:SetScript("OnGamePadButtonUp", nil)
	catcher:SetScript("OnUpdate", nil)
	catcher:EnableKeyboard(false)
	if catcher.EnableGamePadButton then catcher:EnableGamePadButton(false) end
	if catcher.SetPropagateKeyboardInput then catcher:SetPropagateKeyboardInput(true) end
	catcher:Hide()
	RefreshPanel()
end

-- heldKey: the key just pressed; swallow until it's released.
local function StopPick(heldKey)
	picking = nil
	if heldKey and catcher:IsShown() then
		draining, drainKey, drainStart = true, heldKey, GetTime()
	else
		FinishCatcher()
	end
	RefreshPanel()
end

local function Assign(b)
	RestoreSlot()
	CDB.button = b
	GW.Refresh()
	Print("Wheel button: " .. ButtonText(b))
	RefreshPanel()
end

local IGNORE = {
	LSHIFT = true, RSHIFT = true, LCTRL = true, RCTRL = true, LALT = true, RALT = true,
	LMETA = true, RMETA = true, UNKNOWN = true,
	PADLTRIGGER = true, PADRTRIGGER = true,
}

local lastCatchKey, lastCatchTime = nil, 0
local function Catch(self, key)
	if draining then
		if self.SetPropagateKeyboardInput then self:SetPropagateKeyboardInput(false) end
		return
	end
	if not picking or GetTime() - pickStart < 0.2 then return end
	-- A controller press can arrive both as a key and as a gamepad button.
	if key == lastCatchKey and GetTime() - lastCatchTime < 0.1 then return end
	lastCatchKey, lastCatchTime = key, GetTime()
	if IGNORE[key] then
		if self.SetPropagateKeyboardInput then self:SetPropagateKeyboardInput(true) end
		return
	end
	-- Everything else stays here, so the menu doesn't act on it.
	if self.SetPropagateKeyboardInput then self:SetPropagateKeyboardInput(false) end
	if key == "ESCAPE" then StopPick(key); Print("Cancelled."); return end
	local layer = HeldLayer()
	if key == "PAD2" and not layer then StopPick(key); Print("Cancelled."); return end
	if BAR_POSITION[key] then
		local slot, why = BarSlotFor(key, layer)
		if not slot then Print(why); return end  -- keep picking
		StopPick(key)
		Assign({ slot = slot, key = key, layer = layer })
		return
	end
	StopPick(key)
	local combo = (IsAltKeyDown() and "ALT-" or "") .. (IsControlKeyDown() and "CTRL-" or "")
		.. (IsShiftKeyDown() and "SHIFT-" or "") .. key
	Assign({ key = combo })
end

-- Releases: triggers pass through; everything else stays here. The
-- release of the key a pick ended on finishes picking.
local function CatchUp(self, key)
	if IGNORE[key] then
		if self.SetPropagateKeyboardInput then self:SetPropagateKeyboardInput(true) end
		return
	end
	if self.SetPropagateKeyboardInput then self:SetPropagateKeyboardInput(false) end
	if draining and key == drainKey then FinishCatcher() end
end

function GW.StartPick()
	GW.Step("pick wheel button")
	if InCombatLockdown() then Print("Can't change buttons in combat."); return end
	GW.Close()
	picking = "openKey"
	pickStart = GetTime()
	Print("Press the button for the wheel now (hold LT or RT for that layer); B cancels. Pick an empty bar slot: whatever is there is replaced until you clear it.")
	catcher:Show()
	draining, drainKey = false, nil
	catcher:SetScript("OnKeyDown", Catch)
	catcher:SetScript("OnKeyUp", CatchUp)
	catcher:EnableKeyboard(true)
	if catcher.EnableGamePadButton then
		catcher:SetScript("OnGamePadButtonDown", Catch)
		catcher:SetScript("OnGamePadButtonUp", CatchUp)
		catcher:EnableGamePadButton(true)
	end
	catcher:SetScript("OnUpdate", function()
		if draining then
			if GetTime() - drainStart > 1 then FinishCatcher() end
		elseif picking and GetTime() - pickStart > 15 then
			Print("No button pressed; picking cancelled.")
			StopPick()
		end
	end)
	RefreshPanel()
end

function GW.IsPicking() return picking ~= nil end
GW.HeldLayer = HeldLayer

function GW.ClearButton()
	if InCombatLockdown() then Print("Can't change buttons in combat."); return end
	RestoreSlot()
	CDB.button = nil
	GW.Refresh()
	RefreshPanel()
end

function GW.Reset()
	if InCombatLockdown() then Print("Can't reset in combat."); return end
	GW.Close()
	RestoreSlot()
	CDB.button = nil
	local idx = GetMacroIndexByName(MACRO)
	if idx and idx > 0 then DeleteMacro(idx) end
	ClearOverrideBindings(keyOwner)
	GW.appliedKey = false
	GW.Refresh()
	RefreshPanel()
	Print("Reset: the wheel button is cleared and your bar slot is back the way it was. Your wheel's slices are kept.")
end

function GW.ResetLayout()
	if InCombatLockdown() then Print("Can't change the wheel in combat."); return end
	local w = GW.editWheel or 1
	CDB.wheels[w].slices = (w == 1) and DeepCopy(PRESET) or {}
	GW.editFolder, GW.editPage = nil, 1
	if wheel:IsShown() then GW.Close() end
	RefreshPanel()
	Print((w == 1) and "The wheel is back to the default slices." or "The wheel is cleared.")
end

---------------------------------------------------------------------------
-- Sources: lists of things you can put on the wheel, read straight from the
-- game (so setup never needs another window open). Used by the picker and
-- by smart folders.
---------------------------------------------------------------------------
-- Spell IDs whose names mark a profession spell (every rank shares the name).
local PROFESSION_IDS = {
	2550, 818, 3273, 2383, 2580, 13262, 2656, 2259, 2018, 7411, 4036, 2108,
	3908, 8613, 7620, 31252, 51005, 25229, 45357, 2575, 2366, 1804,
}
local profNames
local function IsProfessionName(name)
	if not profNames then
		profNames = {}
		for _, id in ipairs(PROFESSION_IDS) do
			local n = SpellName(id)
			if n then profNames[n] = true end
		end
	end
	return name and profNames[name] or false
end

local EMOTES = {
	"wave", "bow", "cheer", "thank", "dance", "laugh", "salute", "sit", "hello", "bye",
	"clap", "flex", "kiss", "point", "roar", "rude", "shy", "sleep", "cry", "chicken",
	"train", "kneel", "beg", "agree", "no", "yes", "angry", "bored", "flirt", "joke",
	"silly", "applaud",
}

-- Every spell in your spellbook (highest rank of each), as { name, icon, sub, slice }.
local function SpellbookSpells()
	local out, byName = {}, {}
	local function Add(id, tab)
		local name = id and SpellName(id)
		if not name then return end
		if IsPassiveSpell and IsPassiveSpell(id) then return end
		local e = byName[name]
		if e then
			e.slice.id = id  -- later entries are higher ranks
			return
		end
		e = { name = name, icon = SpellIcon(id), sub = tab, slice = { kind = "spell", id = id } }
		byName[name] = e
		out[#out + 1] = e
	end
	pcall(function()
		if C_SpellBook and C_SpellBook.GetNumSpellBookSkillLines then
			local bank = (Enum and Enum.SpellBookSpellBank and Enum.SpellBookSpellBank.Player) or 0
			local SPELL = (Enum and Enum.SpellBookItemType and Enum.SpellBookItemType.Spell) or 1
			for l = 1, C_SpellBook.GetNumSpellBookSkillLines() do
				local line = C_SpellBook.GetSpellBookSkillLineInfo(l)
				if line and not line.shouldHide then
					for i = line.itemIndexOffset + 1, line.itemIndexOffset + line.numSpellBookItems do
						local info = C_SpellBook.GetSpellBookItemInfo(i, bank)
						if info and info.itemType == SPELL and not info.isPassive then Add(info.spellID, line.name) end
					end
				end
			end
		elseif GetNumSpellTabs then
			for t = 1, GetNumSpellTabs() do
				local tabName, _, offset, num = GetSpellTabInfo(t)
				for i = offset + 1, offset + num do
					local kind, id = GetSpellBookItemInfo(i, BOOKTYPE_SPELL or "spell")
					if kind == "SPELL" then Add(id, tabName) end
				end
			end
		end
	end)
	return out
end

local function ByName(a, b) return (a.name or "") < (b.name or "") end

local SOURCES = {}

SOURCES.spells = function()
	local list = SpellbookSpells()
	return list
end

-- Your professions as the game lists them (GetProfessions): name, plus the
-- spellbook slots of their spells.
local function Professions()
	local list = {}
	pcall(function()
		if not (GetProfessions and GetProfessionInfo) then return end
		local p = { GetProfessions() }
		for k = 1, 6 do
			if p[k] then
				local name, icon, _, _, numSpells, offset = GetProfessionInfo(p[k])
				if name then list[#list + 1] = { name = name, icon = icon, numSpells = numSpells or 0, offset = offset or 0 } end
			end
		end
	end)
	return list
end
GW.Professions = Professions

-- The spell in a spellbook slot (skipping passives), or nil.
local function SpellAtSlot(slot)
	local id
	pcall(function()
		if C_SpellBook and C_SpellBook.GetSpellBookItemInfo then
			local bank = (Enum and Enum.SpellBookSpellBank and Enum.SpellBookSpellBank.Player) or 0
			local SPELL = (Enum and Enum.SpellBookItemType and Enum.SpellBookItemType.Spell) or 1
			local info = C_SpellBook.GetSpellBookItemInfo(slot, bank)
			if info and info.itemType == SPELL and not info.isPassive then id = info.spellID end
		elseif GetSpellBookItemInfo then
			local kind, sid = GetSpellBookItemInfo(slot, BOOKTYPE_PROFESSION or "professions")
			if kind == "SPELL" then id = sid end
		end
	end)
	if id and IsPassiveSpell and IsPassiveSpell(id) then return nil end
	return id
end

SOURCES.professions = function()
	local out, byName = {}, {}
	local function Add(id, sub)
		local name = id and SpellName(id)
		if not name or byName[name] then return end
		byName[name] = true
		out[#out + 1] = { name = name, icon = SpellIcon(id), sub = sub, slice = { kind = "spell", id = id } }
	end
	-- 1. The game's own profession list (cooking, first aid, fishing,
	--    smelting, disenchant, tracking...).
	local profNamesNow = {}
	for _, prof in ipairs(Professions()) do
		profNamesNow[prof.name] = true
		for i = 1, prof.numSpells do Add(SpellAtSlot(prof.offset + i), prof.name) end
	end
	-- 2. Spellbook spells named like a profession or in a Professions tab.
	for _, e in ipairs(SpellbookSpells()) do
		local tab = e.sub and tostring(e.sub)
		if IsProfessionName(e.name) or profNamesNow[e.name] or tab == (TRADE_SKILLS or "Professions") or tab == "Professions" then
			Add(e.slice.id, e.sub)
		end
	end
	table.sort(out, ByName)
	return out
end

SOURCES.items = function()
	local out, seen = {}, {}
	EachBagItem(function(id)
		if seen[id] then return end
		seen[id] = true
		if GetItemSpellF(id) then
			out[#out + 1] = { name = ItemName(id) or ("item " .. id), icon = ItemIcon(id),
				sub = "x" .. ItemCount(id), slice = { kind = "item", id = id } }
		end
	end)
	table.sort(out, ByName)
	return out
end

SOURCES.toys = function()
	local out, seen = {}, {}
	pcall(function()
		if C_ToyBox and C_ToyBox.GetNumFilteredToys and C_ToyBox.GetToyFromIndex then
			for i = 1, C_ToyBox.GetNumFilteredToys() do
				local id = C_ToyBox.GetToyFromIndex(i)
				if id and id > 0 and IsToy(id) and not seen[id] then
					seen[id] = true
					out[#out + 1] = { name = ItemName(id) or ("toy " .. id), icon = ItemIcon(id),
						sub = "toy box", slice = { kind = "toy", id = id } }
				end
			end
		end
	end)
	-- Usable miscellaneous items in your bags (sleeping bags, noisemakers...).
	EachBagItem(function(id)
		if seen[id] or id == HEARTHSTONE then return end
		seen[id] = true
		local _, _, _, _, _, classID, subclassID = GetInstant(id)
		if classID == 15 and subclassID ~= 5 and subclassID ~= 2 and GetItemSpellF(id) then
			out[#out + 1] = { name = ItemName(id) or ("item " .. id), icon = ItemIcon(id),
				sub = "in bags", slice = { kind = "item", id = id } }
		end
	end)
	table.sort(out, ByName)
	return out
end

SOURCES.mounts = function()
	local out = {}
	pcall(function()
		if C_MountJournal and C_MountJournal.GetMountIDs then
			for _, mid in ipairs(C_MountJournal.GetMountIDs()) do
				local name, spellID, icon, _, _, _, isFav, _, _, hide, collected = C_MountJournal.GetMountInfoByID(mid)
				if collected and not hide and spellID then
					out[#out + 1] = { name = name, icon = icon, sub = isFav and "favorite" or nil,
						fav = isFav, slice = { kind = "spell", id = spellID } }
				end
			end
		end
	end)
	EachBagItem(function(id)
		local _, _, _, _, _, classID, subclassID = GetInstant(id)
		if classID == 15 and subclassID == 5 then
			out[#out + 1] = { name = ItemName(id) or ("item " .. id), icon = ItemIcon(id),
				sub = "in bags", slice = { kind = "item", id = id } }
		end
	end)
	table.sort(out, function(a, b)
		if (a.fav and true or false) ~= (b.fav and true or false) then return a.fav and true or false end
		return ByName(a, b)
	end)
	return out
end

SOURCES.pets = function()
	local out = {}
	pcall(function()
		if C_PetJournal and C_PetJournal.GetNumPets then
			for i = 1, (C_PetJournal.GetNumPets() or 0) do
				local guid, _, isOwned, customName, _, favorite, isRevoked, name, icon = C_PetJournal.GetPetInfoByIndex(i)
				if guid and isOwned and not isRevoked then
					out[#out + 1] = { name = customName or name, icon = icon, sub = favorite and "favorite" or nil,
						fav = favorite, slice = { kind = "pet", guid = guid } }
				end
			end
		end
	end)
	-- Companion pet items in your bags.
	EachBagItem(function(id)
		local _, _, _, _, _, classID, subclassID = GetInstant(id)
		if classID == 15 and subclassID == 2 and GetItemSpellF(id) then
			out[#out + 1] = { name = ItemName(id) or ("item " .. id), icon = ItemIcon(id),
				sub = "in bags", slice = { kind = "item", id = id } }
		end
	end)
	table.sort(out, function(a, b)
		if (a.fav and true or false) ~= (b.fav and true or false) then return a.fav and true or false end
		return (a.name or "") < (b.name or "")
	end)
	return out
end

SOURCES.macros = function()
	local out = {}
	local global, char = GetNumMacros()
	local function Add(i)
		local name, icon = GetMacroInfo(i)
		if name and name ~= MACRO then
			out[#out + 1] = { name = name, icon = icon, sub = i > (MAX_ACCOUNT_MACROS or 120) and "character" or "account",
				slice = { kind = "macro", name = name } }
		end
	end
	for i = 1, global or 0 do Add(i) end
	for i = 1, char or 0 do Add((MAX_ACCOUNT_MACROS or 120) + i) end
	return out
end

SOURCES.emotes = function()
	local out = {}
	for _, e in ipairs(EMOTES) do
		local label = e:sub(1, 1):upper() .. e:sub(2)
		out[#out + 1] = { name = label, sub = "/" .. e, text = true,
			slice = { kind = "command", text = "/" .. e, label = label } }
	end
	return out
end

GW.SOURCE_ORDER = {
	{ "professions", "Professions" }, { "items", "Bag items" }, { "toys", "Toys" }, { "mounts", "Mounts" },
	{ "pets", "Pets" }, { "macros", "Macros" }, { "emotes", "Emotes" },
}
GW.FILL_LABEL = { toys = "toys", professions = "profession spells", mounts = "mounts", pets = "pets", emotes = "emotes" }

function GW.Source(kind)
	local f = SOURCES[kind]
	return f and f() or {}
end

local function SliceKey(s)
	return s and (s.kind .. ":" .. tostring(s.id or s.guid or s.name or s.text or s.smart)) or ""
end

local function FreeSlot(list, limit)
	for j = 1, limit do
		if not list[j] then return j end
	end
end

-- Put up to n things from a source into a folder's free slots (skipping
-- what's already there). Returns how many were added.
local function Fill(folder, kind, n)
	folder.slices = folder.slices or {}
	local have = {}
	for j = 1, FOLDER_MAX do
		local c = folder.slices[j]
		if c then have[SliceKey(c)] = true end
	end
	local added = 0
	for _, e in ipairs(GW.Source(kind)) do
		if added >= n then break end
		local key = SliceKey(e.slice)
		if not have[key] then
			local j = FreeSlot(folder.slices, FOLDER_MAX)
			if not j then break end
			folder.slices[j] = DeepCopy(e.slice)
			have[key] = true
			added = added + 1
		end
	end
	return added
end

-- Smart folders (Toys, Professions...) fill themselves with up to 8 things
-- the first time there's something to put in them. After that they're
-- yours to change.
function GW.AutoFill()
	if not CDB or InCombatLockdown() then return end
	for w = 1, WheelCount() do
	for i = 1, MAX do
		local f = Root(w)[i]
		if f and f.kind == "folder" and not f.filled then
			-- Folders from the first test builds, before smart folders.
			if f.autofill == nil and CountSlices(f.slices) == 0 then
				if f.name == "Toys" then f.autofill = "toys" elseif f.name == "Professions" then f.autofill = "professions" end
			end
			if f.autofill then
				if CountSlices(f.slices) > 0 or Fill(f, f.autofill, MAX) > 0 then f.filled = true end
			end
		end
	end
	end
	RefreshPanel()
end

---------------------------------------------------------------------------
-- Editing slices (used by the settings page). Slot numbers are absolute:
-- 1-8 on the main wheel, 1-40 in a folder (page 2 starts at 9).
---------------------------------------------------------------------------
GW.editFolder = nil  -- nil = editing the main wheel, or a folder's index
GW.editPage = 1

GW.editWheel = 1    -- which wheel the settings page edits

local function EditRoot()
	if not CDB.wheels[GW.editWheel or 1] then GW.editWheel = 1 end
	return Root(GW.editWheel)
end
GW.EditRoot = EditRoot

local function EditList()
	if GW.editFolder then
		local f = EditRoot()[GW.editFolder]
		if f and f.kind == "folder" then
			f.slices = f.slices or {}
			return f.slices
		end
		GW.editFolder = nil
	end
	return EditRoot()
end
GW.EditList = EditList

-- Wheels: switch, add, rename, delete (from the settings page).
function GW.SelectEditWheel(dir)
	local n = WheelCount()
	GW.editWheel = (((GW.editWheel or 1) - 1 + dir) % n) + 1
	GW.editFolder, GW.editPage = nil, 1
	RefreshPanel()
end

function GW.AddWheel(name)
	if InCombatLockdown() then Print("Can't change the wheel in combat."); return end
	if WheelCount() >= MAX_WHEELS then Print("You can have up to " .. MAX_WHEELS .. " wheels.") return end
	name = (name or ""):gsub("^%s+", ""):gsub("%s+$", "")
	if name == "" then name = "Wheel " .. (WheelCount() + 1) end
	CDB.wheels[#CDB.wheels + 1] = { name = name, slices = {} }
	GW.editWheel, GW.editFolder, GW.editPage = #CDB.wheels, nil, 1
	RefreshPanel()
end

function GW.RenameWheel(name)
	name = (name or ""):gsub("^%s+", ""):gsub("%s+$", "")
	if name == "" then return end
	CDB.wheels[GW.editWheel or 1].name = name
	RefreshPanel()
end

function GW.DeleteWheel()
	if InCombatLockdown() then Print("Can't change the wheel in combat."); return end
	if WheelCount() <= 1 then Print("You need at least one wheel.") return end
	table.remove(CDB.wheels, GW.editWheel or 1)
	GW.editWheel = math.min(GW.editWheel or 1, WheelCount())
	GW.editFolder, GW.editPage = nil, 1
	if (CDB.lastWheel or 1) > WheelCount() then CDB.lastWheel = 1 end
	if wheel:IsShown() then GW.Close() end
	RefreshPanel()
end

function GW.EditLimit()
	EditList()
	return GW.editFolder and FOLDER_MAX or MAX
end

-- Pages shown while editing: every page with something on it, plus one
-- more with room (up to 5).
function GW.EditPages()
	if not GW.editFolder then return 1 end
	local list, highest = EditList(), 0
	for j = 1, FOLDER_MAX do if list[j] then highest = j end end
	return math.min(FOLDER_MAX / MAX, math.floor(highest / MAX) + 1)
end

local function AfterEdit()
	if wheel:IsShown() then GW.Layout() end
	RefreshPanel()
end

local function Short(text)
	local t = (text or ""):gsub("^%s+", ""):gsub("%s+$", "")
	-- "/wave" -> "Wave"; "/s Hello there" -> "Hello there"
	local rest = t:match("^/%S+%s+(.+)$")
	local word = rest or t:match("^/(%S+)") or t
	word = word:sub(1, 1):upper() .. word:sub(2)
	if #word > 12 then word = word:sub(1, 11) .. "..." end
	return word
end

-- What's on the cursor, as a slice (nil if it can't go on the wheel).
local function CursorSlice()
	local kind, a1, a2, a3, a4 = GetCursorInfo()
	if not kind then return nil end
	if kind == "spell" then
		local id = a4 or a3
		if type(id) ~= "number" then return nil, "Couldn't read that spell." end
		return { kind = "spell", id = id }
	elseif kind == "item" then
		if IsToy(a1) then return { kind = "toy", id = a1 } end
		return { kind = "item", id = a1 }
	elseif kind == "macro" then
		local name = GetMacroInfo(a1)
		if name then return { kind = "macro", name = name } end
	elseif kind == "mount" then
		local spellID
		if C_MountJournal then
			if C_MountJournal.GetMountInfoByID then spellID = select(2, C_MountJournal.GetMountInfoByID(a1)) end
			if not spellID and C_MountJournal.GetDisplayedMountInfo then
				spellID = select(2, C_MountJournal.GetDisplayedMountInfo(a2 or a1))
			end
		end
		if spellID then return { kind = "spell", id = spellID } end
		return nil, "Couldn't read that mount."
	elseif kind == "battlepet" then
		if PetInfo(a1) then return { kind = "pet", guid = a1 } end
		return nil, "Couldn't read that pet."
	elseif kind == "companion" then
		local spellID = GetCompanionInfo and select(3, GetCompanionInfo(a2, a1))
		if spellID then return { kind = "spell", id = spellID } end
		return nil, "Couldn't read that companion."
	end
	return nil, "That can't go on the wheel. Try a spell, item, toy, macro or mount."
end

-- Put a slice somewhere:
--   slot given, and it's a folder on the main wheel: into the folder
--   slot given otherwise: into that slot
--   no slot: the first free slot of what you're editing
-- Returns true if it was placed.
function GW.AddSlice(i, s)
	if InCombatLockdown() then Print("Can't change the wheel in combat."); return false end
	if not s then return false end
	local list, limit = EditList(), GW.EditLimit()
	local cur = i and list[i]
	local function Has(l, n)
		local key = SliceKey(s)
		for j = 1, n do if l[j] and SliceKey(l[j]) == key then return true end end
	end
	if cur and cur.kind == "folder" and s.kind ~= "folder" then
		cur.slices = cur.slices or {}
		if Has(cur.slices, FOLDER_MAX) then Print("Already in " .. (cur.name or "that folder") .. ".") return false end
		local j = FreeSlot(cur.slices, FOLDER_MAX)
		if not j then Print((cur.name or "That folder") .. " is full.") return false end
		cur.slices[j] = s
		Print("Added to " .. (cur.name or "the folder") .. ".")
		AfterEdit()
		return true
	end
	if not i then
		if Has(list, limit) then Print("Already here.") return false end
		i = FreeSlot(list, limit)
		if not i then Print("No free slots left here.") return false end
	end
	list[i] = s
	AfterEdit()
	return true
end

function GW.DropOn(i)
	local s, err = CursorSlice()
	ClearCursor()
	if not s then
		if err then Print(err) end
		return
	end
	GW.AddSlice(i, s)
end

function GW.SetSlice(i, s)
	if InCombatLockdown() then Print("Can't change the wheel in combat."); return end
	EditList()[i] = s
	AfterEdit()
end

function GW.SetCommand(i, text)
	text = (text or ""):gsub("^%s+", ""):gsub("%s+$", "")
	if text == "" or text == "/" then return end
	if not text:find("^/") then text = "/" .. text end
	GW.SetSlice(i, { kind = "command", text = text, label = Short(text) })
end

function GW.SetFolder(i, name)
	name = (name or ""):gsub("^%s+", ""):gsub("%s+$", "")
	if name == "" then return end
	local list = EditList()
	if list[i] and list[i].kind == "folder" then
		list[i].name = name
		AfterEdit()
	else
		GW.SetSlice(i, { kind = "folder", name = name, slices = {}, filled = true })
	end
end

-- Fill a folder (slot i on the main wheel) from a source.
function GW.FillFolder(i, kind)
	if InCombatLockdown() then Print("Can't change the wheel in combat."); return end
	local f = EditRoot()[i]
	if not (f and f.kind == "folder") then return end
	local n = Fill(f, kind, FOLDER_MAX)
	f.filled = true
	Print(n > 0 and ("Added " .. n .. " to " .. (f.name or "the folder") .. ".")
		or ("Nothing new to add to " .. (f.name or "the folder") .. "."))
	AfterEdit()
end

function GW.Move(i, dir)
	if InCombatLockdown() then return end
	local j = i + dir
	if j < 1 or j > GW.EditLimit() then return end
	local list = EditList()
	list[i], list[j] = list[j], list[i]
	AfterEdit()
end

function GW.Clear(i)
	if InCombatLockdown() then Print("Can't change the wheel in combat."); return end
	local list = EditList()
	local s = list[i]
	if s and s.kind == "folder" and CountSlices(s.slices) > 0 then
		local d = StaticPopup_Show("GAMEPADWHEEL_CLEARFOLDER", s.name or "this folder")
		if d then d.data = i end
		return
	end
	list[i] = nil
	AfterEdit()
end

function GW.ClearNow(i)
	EditList()[i] = nil
	AfterEdit()
end

-- How a slice reads in the settings list.
function GW.Describe(s)
	if not s then return "|cff808080(empty)|r" end
	if s.kind == "smart" then
		local def = SMART[s.smart]
		return (def and def.label or "?") .. " |cff808080(smart)|r"
	elseif s.kind == "folder" then
		return "|cffffd100" .. (s.name or "Folder") .. "|r |cff808080(folder, " .. CountSlices(s.slices) .. " inside)|r"
	elseif s.kind == "command" then
		return (s.label or "") .. "  |cff808080" .. (s.text or "") .. "|r"
	elseif s.kind == "macro" then
		return (s.name or "?") .. " |cff808080(macro)|r"
	elseif s.kind == "toy" then
		return (ItemName(s.id) or ("toy " .. s.id)) .. " |cff808080(toy)|r"
	elseif s.kind == "pet" then
		return (PetInfo(s.guid) or s.name or "Pet") .. " |cff808080(pet)|r"
	elseif s.kind == "item" then
		return ItemName(s.id) or ("item " .. s.id)
	elseif s.kind == "spell" then
		return SpellName(s.id) or ("spell " .. s.id)
	end
	return "?"
end

function GW.IconFor(s)
	local r = s and Resolve(s)
	if not r then return nil end
	if r.text then return TEXT_ICON end
	return r.icon
end

GW.TEXT_ICON = TEXT_ICON

GW.SMART, GW.SMART_ORDER, GW.MAX, GW.FOLDER_MAX = SMART, SMART_ORDER, MAX, FOLDER_MAX

---------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------
local ev = CreateFrame("Frame")
ev:RegisterEvent("ADDON_LOADED")
ev:RegisterEvent("PLAYER_ENTERING_WORLD")
ev:RegisterEvent("PLAYER_LOGOUT")
ev:RegisterEvent("PLAYER_REGEN_DISABLED")
ev:RegisterEvent("PLAYER_REGEN_ENABLED")
ev:RegisterEvent("BAG_UPDATE_DELAYED")
ev:RegisterEvent("CVAR_UPDATE")
ev:RegisterEvent("ADDON_ACTION_BLOCKED")
ev:RegisterEvent("ADDON_ACTION_FORBIDDEN")

-- Blocked actions (the "An action was blocked" popup), for bug reports.
local blockedLog = {}
local lastStep, lastStepTime = "none", 0
function GW.Step(what) lastStep, lastStepTime = what, GetTime() end

local refreshQueued = false
local function QueueRefresh()
	if refreshQueued then return end
	refreshQueued = true
	C_Timer.After(0.2, function()
		refreshQueued = false
		GW.Refresh()
	end)
end

ev:SetScript("OnEvent", function(_, event, arg1, arg2)
	if event == "ADDON_ACTION_BLOCKED" or event == "ADDON_ACTION_FORBIDDEN" then
		if arg1 ~= ADDON then return end
		local line = string.format("%s: %s (last step: %s, %.1fs ago, wheel open: %s, combat: %s)",
			event == "ADDON_ACTION_FORBIDDEN" and "Forbidden" or "Blocked", tostring(arg2),
			lastStep, GetTime() - lastStepTime, tostring(GamepadWheelFrame:IsShown()), tostring(InCombatLockdown()))
		table.insert(blockedLog, 1, line)
		blockedLog[9] = nil
		Print("|cffff6060" .. line .. "|r  Please send this to the author (also in /gwheel debug).")
		return
	elseif event == "ADDON_LOADED" then
		if arg1 ~= ADDON then return end
		GamepadWheelDB = GamepadWheelDB or {}
		GamepadWheelCharDB = GamepadWheelCharDB or {}
		DB, CDB = GamepadWheelDB, GamepadWheelCharDB
		for k, v in pairs(DEFAULTS) do if DB[k] == nil then DB[k] = v end end
		for k, v in pairs(CHAR_DEFAULTS) do if CDB[k] == nil then CDB[k] = v end end
		-- Wheels. Before multiple wheels, the one wheel lived in CDB.slices.
		if not CDB.wheels then
			CDB.wheels = { { name = "Wheel 1", slices = CDB.slices or DeepCopy(PRESET) } }
			CDB.slices = nil
		end
		GW.ReleaseCamera()  -- in case the game closed with the wheel open
		GW.DB, GW.CDB = DB, CDB
		ev:UnregisterEvent("ADDON_LOADED")

	elseif not DB then
		return

	elseif event == "PLAYER_ENTERING_WORLD" then
		GW.Refresh()
		-- Smart folders fill themselves once your spells and bags are loaded.
		C_Timer.After(3, GW.AutoFill)
		-- The gamepad bar finishes setting up a moment after login.
		C_Timer.After(2, GW.Refresh)

	elseif event == "PLAYER_LOGOUT" then
		-- Leave the bars and camera clean in case the addon is turned off.
		RestoreSlot()
		GW.ReleaseCamera()

	elseif event == "PLAYER_REGEN_DISABLED" then
		-- Fires just before combat locks things down: close the wheel now.
		GW.Close()
		GW.StopAiming()

	elseif event == "PLAYER_REGEN_ENABLED" then
		QueueRefresh()

	elseif event == "BAG_UPDATE_DELAYED" then
		if wheel:IsShown() then GW.Layout() end

	elseif event == "CVAR_UPDATE" then
		if arg1 and tostring(arg1):lower():find("actionbuttonusekeydown") then QueueRefresh() end
	end
end)

---------------------------------------------------------------------------
-- /gwheel debug: everything useful for a bug report, in a box you can copy,
-- plus a live readout of both sticks.
---------------------------------------------------------------------------
local debugFrame
local function ShowDebug()
	local lines = {}
	local function Add(fn)
		local ok, text = pcall(fn)
		lines[#lines + 1] = ok and tostring(text) or ("(error: " .. tostring(text) .. ")")
	end
	Add(function()
		local meta = (C_AddOns and C_AddOns.GetAddOnMetadata) or GetAddOnMetadata
		local version, build, _, iface = GetBuildInfo()
		return "Gamepad Wheel " .. tostring(meta and meta(ADDON, "Version")) .. "   Client: " .. tostring(version)
			.. " (" .. tostring(build) .. "), interface " .. tostring(iface)
	end)
	Add(function()
		local b = CDB.button
		local line = "Wheel button: " .. ButtonText(b)
		if b and b.slot then
			line = line .. " | slot " .. b.slot .. " (holds ours: " .. tostring(HoldsOurs(b.slot)) .. ")"
				.. " | before: " .. tostring(b.orig and b.orig.kind) .. " " .. tostring(b.orig and (b.orig.name or b.orig.id))
		elseif b then
			line = line .. " | plain binding " .. tostring(b.key)
		end
		return line
	end)
	Add(function()
		local b = CDB.button
		if not (b and b.slot and b.key) then return "Bar slot check: no bar button" end
		local slot, why = BarSlotFor(b.key, b.layer)
		return "Bar slot check: works out to " .. tostring(slot or why) .. " (saved " .. b.slot .. ")"
	end)
	Add(function()
		local idx = GetMacroIndexByName(MACRO)
		local body = idx and idx > 0 and select(3, GetMacroInfo(idx))
		return MACRO .. " macro: " .. (body and (body:gsub("\n", " | ")) or "none")
	end)
	Add(function()
		local ev = {}
		for k, v in pairs(stickEvents) do ev[#ev + 1] = k .. "=" .. v end
		local sx, sy, sl = StickState(CHOOSE_STICK[DB.stick == "Left" and "Left" or "Right"])
		return "Stick: " .. tostring(DB.stick) .. " (" .. CHOOSE_STICK[DB.stick == "Left" and "Left" or "Right"] .. ")"
			.. string.format(" now %.2f, %.2f (%.2f)", sx or 0, sy or 0, sl or 0)
			.. "   Capturing: " .. tostring(capturing) .. "   Stick events: " .. (#ev > 0 and table.concat(ev, " ") or "none")
			.. "   Camera speeds: " .. tostring(GetCVar("GamePadCameraYawSpeed")) .. " / " .. tostring(GetCVar("GamePadCameraPitchSpeed"))
			.. "   Mapped sticks: " .. tostring(MappedSticks() and #MappedSticks() or "none")
			.. "   ActionButtonUseKeyDown: " .. tostring(GetCVar("ActionButtonUseKeyDown"))
	end)
	for _, key in ipairs(SMART_ORDER) do
		Add(function()
			local r = Resolve({ kind = "smart", smart = key })
			return "Smart " .. key .. ": " .. tostring(r.sub or r.name) .. (r.missing and (" (" .. r.missing .. ")") or "")
				.. " | " .. tostring(r.attrs and (r.attrs.item or r.attrs.macrotext and r.attrs.macrotext:gsub("\n", " | ")))
		end)
	end
	Add(function() return "Food buff name: " .. tostring(FOOD) .. "   Drink buff name: " .. tostring(DRINK)
		.. "   Mount journal: " .. tostring(HasJournalMounts()) .. "   Bag mount: " .. tostring(BagMount()) end)
	Add(function()
		local names = {}
		for w, wh in ipairs(CDB.wheels) do names[#names + 1] = w .. "=" .. tostring(wh.name) .. "(" .. CountSlices(wh.slices) .. ")" end
		return "Wheels: " .. table.concat(names, ", ") .. "   last used: " .. tostring(CDB.lastWheel or 1)
	end)
	for i = 1, MAX do
		Add(function()
			local s = Root(CDB.lastWheel or 1)[i]
			local line = "Slice " .. i .. ": " .. (s and (s.kind .. " " .. tostring(s.smart or s.name or s.id or s.guid or s.text)) or "empty")
			if s and s.kind == "folder" then
				local parts = {}
				for j = 1, FOLDER_MAX do
					local c = s.slices and s.slices[j]
					if c then parts[#parts + 1] = c.kind .. ":" .. tostring(c.smart or c.name or c.id or c.text) end
				end
				line = line .. " [" .. table.concat(parts, ", ") .. "]"
			end
			return line
		end)
	end
	Add(function()
		local parts = {}
		for _, prof in ipairs(Professions()) do
			parts[#parts + 1] = prof.name .. " (" .. prof.numSpells .. " spells at " .. prof.offset .. ")"
		end
		local found = {}
		for _, e in ipairs(GW.Source("professions")) do found[#found + 1] = e.name end
		local book = SpellbookSpells()
		return "Professions: " .. (#parts > 0 and table.concat(parts, ", ") or "none listed")
			.. " | found: " .. (#found > 0 and table.concat(found, ", ") or "nothing")
			.. " | spellbook spells: " .. #book
	end)
	Add(function() return "Triggers held now: " .. tostring(HeldLayer()) end)
	Add(function() return "Blocked actions: " .. (#blockedLog > 0 and table.concat(blockedLog, " || ") or "none") end)

	if not debugFrame then
		local f = CreateFrame("Frame", "GamepadWheelDebug", UIParent, "BackdropTemplate")
		f:SetSize(660, 340)
		f:SetPoint("CENTER")
		f:SetFrameStrata("DIALOG")
		f:SetBackdrop({ bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background",
			edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
			tile = true, tileSize = 32, edgeSize = 24, insets = { left = 6, right = 6, top = 6, bottom = 6 } })
		f:EnableMouse(true)
		local sf = CreateFrame("ScrollFrame", nil, f, "UIPanelScrollFrameTemplate")
		sf:SetPoint("TOPLEFT", 16, -16)
		sf:SetPoint("BOTTOMRIGHT", -34, 66)
		local eb = CreateFrame("EditBox", nil, sf)
		eb:SetMultiLine(true)
		eb:SetFontObject(ChatFontNormal)
		eb:SetWidth(600)
		eb:SetAutoFocus(true)
		eb:SetScript("OnEscapePressed", function() f:Hide() end)
		sf:SetScrollChild(eb)
		local live = f:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
		live:SetPoint("BOTTOMLEFT", 18, 44)
		f:SetScript("OnUpdate", function()
			local sticks = MappedSticks()
			local parts = {}
			for i, s in ipairs(sticks or {}) do
				parts[#parts + 1] = string.format("%d = (%.2f, %.2f)", i, s.x or 0, s.y or 0)
			end
			live:SetText("Sticks now (move one to test): " .. (#parts > 0 and table.concat(parts, "   ") or "none"))
		end)
		local close = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
		close:SetSize(90, 24)
		close:SetPoint("BOTTOM", 0, 12)
		close:SetText(CLOSE or "Close")
		close:SetScript("OnClick", function() f:Hide() end)
		f.eb = eb
		debugFrame = f
	end
	debugFrame.eb:SetText(table.concat(lines, "\n"))
	debugFrame:Show()
	debugFrame.eb:SetFocus()
	debugFrame.eb:HighlightText()
end

---------------------------------------------------------------------------
-- Slash commands
---------------------------------------------------------------------------
SLASH_GAMEPADWHEEL1 = "/gamepadwheel"
SLASH_GAMEPADWHEEL2 = "/gwheel"
SlashCmdList.GAMEPADWHEEL = function(msg)
	local cmd = (msg or ""):lower():match("^%s*(%S*)")
	if cmd == "open" then
		GW.Toggle()
	elseif cmd == "bind" or cmd == "button" then
		GW.StartPick()
	elseif cmd == "reset" then
		StaticPopup_Show("GAMEPADWHEEL_RESET")
	elseif cmd == "debug" then
		local ok, err = pcall(ShowDebug)
		if not ok then Print("Debug failed: " .. tostring(err)) end
	else
		if GW.OpenSettings then GW.OpenSettings() end
	end
end

-- Minimap addon menu entry (see the .toc).
function GamepadWheel_OnAddonCompartmentClick()
	if GW.OpenSettings then GW.OpenSettings() end
end

function GamepadWheel_OnAddonCompartmentEnter(_, menuButton)
	GameTooltip:SetOwner(menuButton, "ANCHOR_LEFT")
	GameTooltip:SetText("Gamepad Wheel")
	if CDB then
		GameTooltip:AddDoubleLine("Wheel button", ButtonText(CDB.button), 0.8, 0.8, 0.8, 1, 1, 1)
	end
	GameTooltip:AddLine("Click to edit the wheel.", 0.8, 0.8, 0.8)
	GameTooltip:Show()
end

function GamepadWheel_OnAddonCompartmentLeave()
	GameTooltip:Hide()
end
