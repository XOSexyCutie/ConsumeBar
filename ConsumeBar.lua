local ADDON, ns = ...

-- ConsumeBar: a bar of clickable consumables at the top of the screen.
--   bright      = the buff (or weapon enchant) is up, time left below it
--   half faded  = missing, but you have one in your bags: click to use it
--   nearly gone = missing and none in your bags
-- Forever hides aura details in combat (secret values): the bar keeps what it saw before the pull
-- and keeps counting the timers down; it never changes buttons in combat (protected frames).

local DB, CDB                       -- ConsumeBarDB (account), ConsumeBarCharDB (this character)
local S = { slots = {}, state = {}, buttons = {}, pending = nil, dirty = false }
ns.S = S

local SIZE, GAP = 26, 2
local ALPHA_ON, ALPHA_HAVE, ALPHA_NONE = 1, 0.5, 0.15
local QUESTION = 134400

local function say(msg) print("|cff66ccffConsumeBar|r: " .. msg) end
local function secret(v) return issecretvalue ~= nil and issecretvalue(v) end
local function inCombat() return InCombatLockdown and InCombatLockdown() end

------------------------------------------------------------------ settings
local DEFAULTS = { locked = true, scale = 1, show = "always", hideEmpty = false, warnMin = 5,
                   point = { "TOP", "TOP", 0, -12 } }

local function playerClass()
    local _, class = UnitClass("player")
    return class or "WARRIOR"
end

local function setupDB()
    ConsumeBarDB = ConsumeBarDB or {}
    DB = ConsumeBarDB
    DB.learned = DB.learned or {}            -- [itemID] = { [buffSpellID] = buff name }
    if (DB.learnedVersion or 1) < 2 then
        -- 1.0.2 and older learned from clicks that never used the item (global cooldown):
        -- procs and shouts got saved as consumable buffs. Start over.
        DB.learned, DB.learnedVersion = {}, 2
    end
    ConsumeBarCharDB = ConsumeBarCharDB or {}
    CDB = ConsumeBarCharDB
    for k, v in pairs(DEFAULTS) do
        if CDB[k] == nil then CDB[k] = type(v) == "table" and { unpack(v) } or v end
    end
    local roles = ns.CLASS_ROLES[playerClass()] or { "melee" }
    if not CDB.role then CDB.role = roles[1] end
    if not CDB.slots then
        CDB.firstRun = true
    elseif not CDB.edited and CDB.listVersion ~= ns.LIST_VERSION then
        CDB.slots = nil                      -- untouched default list from an older version: refresh it
    end
    if not CDB.slots then
        CDB.slots = ns.DefaultSlots(playerClass(), CDB.role)
        CDB.listVersion = ns.LIST_VERSION
    elseif CDB.listVersion ~= ns.LIST_VERSION then
        -- an edited list from an older version: keep it, but put new class self-buffs in front once
        local have = {}
        for _, slot in ipairs(CDB.slots) do have[slot.key or ""] = true end
        local extra = ns.CLASS_EXTRA[playerClass()] or {}
        for n = #extra, 1, -1 do
            local key = extra[n]
            if not have[key] then
                for _, s in ipairs(ns.DefaultSlots(playerClass(), CDB.role)) do
                    if s.key == key then table.insert(CDB.slots, 1, s) break end
                end
            end
        end
        CDB.listVersion = ns.LIST_VERSION
    end
    S.slots = CDB.slots
end

------------------------------------------------------------------ items
local function itemCount(id)
    local fn = (C_Item and C_Item.GetItemCount) or GetItemCount
    local ok, n = pcall(fn, id)
    if ok and type(n) == "number" and not secret(n) then return n end
    return 0
end

local function itemIcon(id)
    local fn = (C_Item and C_Item.GetItemIconByID) or GetItemIcon
    local icon = fn and fn(id)
    if not icon and C_Item and C_Item.RequestLoadItemDataByID then C_Item.RequestLoadItemDataByID(id) end
    return icon
end

local function itemName(id)
    local fn = (C_Item and C_Item.GetItemNameByID) or GetItemInfo
    local name = fn and fn(id)
    return name or (ns.ITEMS[id] and ns.ITEMS[id][1]) or ("item " .. id)
end

local spellCache = {}
-- the item's own "Use:" spell (for elixirs this is the buff itself)
local function itemSpell(id)
    if spellCache[id] == nil then
        local fn = (C_Item and C_Item.GetItemSpell) or GetItemSpell
        local name, sid
        if fn then name, sid = fn(id) end
        if name then spellCache[id] = { name = name, id = sid } else return nil end
    end
    return spellCache[id]
end

-- every buff ID / name that means "this item is up"
local function buffKeys(id)
    local ids, names = {}, {}
    local known = ns.ITEMS[id]
    if known then
        for _, s in ipairs(known[2]) do ids[s] = true end
        for _, n in ipairs(known[3]) do names[n] = true end
    end
    for sid, n in pairs(DB.learned[id] or {}) do
        ids[sid] = true
        if type(n) == "string" then names[n] = true end
    end
    local sp = itemSpell(id)
    if sp then
        if sp.id then ids[sp.id] = true end
        names[sp.name] = true
    end
    return ids, names
end

-- Sharpening stones only go on bladed weapons, weightstones only on blunt ones, so each hand's
-- slot picks the stone its own weapon takes (sword main hand + fist off hand: Dense Sharpening
-- Stone in one, Dense Weightstone in the other). Weapon subclass IDs (item class 2).
local BLADE = { [0] = true, [1] = true, [6] = true, [7] = true, [8] = true, [15] = true } -- axes, polearms, swords, daggers
local BLUNT = { [4] = true, [5] = true, [10] = true, [13] = true }                      -- maces, staves, fist weapons

local function stoneType(id)
    local t = ns.STONE_TYPE and ns.STONE_TYPE[id]
    if t then return t ~= "any" and t or nil end
    local n = itemName(id)
    if n:find("Elemental") then return nil end
    if n:find("Sharpening Stone") then return "blade" end
    if n:find("Weightstone") then return "blunt" end
end

local function weaponType(invSlot)
    local id = GetInventoryItemID and GetInventoryItemID("player", invSlot)
    local fn = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
    if not id or not fn then return nil end
    local classID, subID = select(6, fn(id))
    if classID ~= 2 then return nil end
    if BLADE[subID] then return "blade" end
    if BLUNT[subID] then return "blunt" end
end

-- false when the item is a stone that can't go on the weapon this slot's hand holds
local function fitsWeapon(slot, id)
    if slot.kind ~= "mh" and slot.kind ~= "oh" then return true end
    local stone = stoneType(id)
    if not stone then return true end
    local weapon = weaponType(slot.kind == "mh" and 16 or 17)
    return weapon == nil or weapon == stone
end

local function bestItem(slot)
    for _, id in ipairs(slot.items) do
        if itemCount(id) > 0 and fitsWeapon(slot, id) then return id end
    end
end

local function offhandIsWeapon()
    local id = GetInventoryItemID and GetInventoryItemID("player", 17)
    if not id then return false end
    local fn = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
    if not fn then return true end
    local classID = select(6, fn(id))
    return classID == nil or classID == 2          -- 2 = Weapon
end

------------------------------------------------------------------ spells
-- name, icon of a spell ID
local function spellInfo(id)
    if C_Spell and C_Spell.GetSpellInfo then
        local ok, info = pcall(C_Spell.GetSpellInfo, id)
        if ok and type(info) == "table" then return info.name, info.iconID end
    end
    if GetSpellInfo then
        local ok, name, _, icon = pcall(GetSpellInfo, id)
        if ok then return name, icon end
    end
end

local function knows(id)
    for _, fn in ipairs({ IsPlayerSpell or false, IsSpellKnown or false }) do
        if fn then
            local ok, yes = pcall(fn, id)
            if ok and yes and not secret(yes) then return true end
        end
    end
    return false
end

-- the highest rank of a spell slot you know, or nil
local function bestSpell(slot)
    local list = slot.spells or {}
    for n = #list, 1, -1 do
        if knows(list[n]) then return list[n] end
    end
end

local function spellSlotName(slot)
    local first = slot.spells and slot.spells[1]
    return (first and spellInfo(first)) or slot.label
end

------------------------------------------------------------------ buffs
-- Your buffs, or nil when the game hides them (combat).
local function scanAuras()
    local list = {}
    if C_UnitAuras and C_UnitAuras.GetAuraDataByIndex then
        for i = 1, 100 do
            local ok, a = pcall(C_UnitAuras.GetAuraDataByIndex, "player", i, "HELPFUL")
            if not ok then return nil end
            if not a then break end
            if secret(a.spellId) or secret(a.name) or secret(a.expirationTime) then return nil end
            list[#list + 1] = { id = a.spellId, name = a.name, exp = a.expirationTime or 0,
                                inst = a.auraInstanceID }
        end
    elseif UnitBuff then
        for i = 1, 40 do
            local name, _, _, _, _, exp, _, _, _, sid = UnitBuff("player", i)
            if not name then break end
            list[#list + 1] = { id = sid, name = name, exp = exp or 0, inst = i .. ":" .. tostring(sid) }
        end
    end
    return list
end

local function weaponState()
    if not GetWeaponEnchantInfo then return nil end
    local ok, hasMH, mhExp, mhCharges, _, hasOH, ohExp, ohCharges = pcall(GetWeaponEnchantInfo)
    if not ok or secret(hasMH) or secret(mhExp) or secret(hasOH) or secret(ohExp) then return nil end
    local now = GetTime()
    return {
        mh = hasMH and { exp = now + (mhExp or 0) / 1000, charges = mhCharges } or false,
        oh = hasOH and { exp = now + (ohExp or 0) / 1000, charges = ohCharges } or false,
    }
end

local function findBuff(slot, auras)
    if slot.kind == "spell" then
        local ids, name = {}, spellSlotName(slot)
        for _, id in ipairs(slot.spells or {}) do ids[id] = true end
        for _, a in ipairs(auras) do
            if ids[a.id] or (a.name and a.name == name) then return a end
        end
        return nil
    end
    for _, id in ipairs(slot.items) do
        local ids, names = buffKeys(id)
        for _, a in ipairs(auras) do
            if not ns.IGNORE_BUFFS[a.name] and (ids[a.id] or names[a.name]) then return a end
        end
    end
    if slot.kind == "food" then
        for _, a in ipairs(auras) do
            if a.name and a.name:find("^Well Fed") and not ns.IGNORE_BUFFS[a.name] then return a end
        end
    end
end

-- state[i] = { up = bool, exp = absolute expiry or 0 (no timer), known = bool }
local function refreshState()
    local auras = scanAuras()
    local weap = weaponState()
    for i, slot in ipairs(S.slots) do
        local st = S.state[i] or {}
        if slot.kind == "mh" or slot.kind == "oh" then
            if weap then
                local w = weap[slot.kind]
                st.up, st.exp, st.known = w and true or false, w and w.exp or 0, true
            end
        elseif auras then
            local a = findBuff(slot, auras)
            st.up, st.exp, st.known = a and true or false, a and a.exp or 0, true
        end
        S.state[i] = st
    end
    return auras
end

------------------------------------------------------------------ learning
-- After you click a slot, a new buff that shows up is what that item gives
-- (food: the Well Fed that appears after eating, not the eating buff). Only when the click
-- really used the item (one fewer in your bags): a click that fails (global cooldown, out of
-- range, already eating...) learns nothing, so a proc or shout that lands at the same moment
-- isn't taken for the consumable. Short buffs (procs, shouts) and buffs another slot already
-- tracks never count.
local LEARN_MIN_SEC = 300                  -- every consumable buff on the bar lasts 10 min or more

local function startLearning(slot, itemID)
    if slot.kind ~= "buff" and slot.kind ~= "food" then return end
    local before = {}
    for _, a in ipairs(scanAuras() or {}) do before[a.inst or a.id] = true end
    S.pending = { item = itemID, slot = slot, count = itemCount(itemID), t = GetTime(), before = before,
                  window = slot.kind == "food" and 45 or 6 }
end

local function claimedElsewhere(a, own)
    for _, slot in ipairs(S.slots) do
        if slot ~= own and findBuff(slot, { a }) then return true end
    end
    return false
end

local function learn(auras)
    local p = S.pending
    if not p or not auras then return end
    if GetTime() - p.t > p.window then S.pending = nil return end
    if itemCount(p.item) >= p.count then return end          -- not used (yet): keep waiting
    local now = GetTime()
    for _, a in ipairs(auras) do
        if not p.before[a.inst or a.id] and a.id and not ns.IGNORE_BUFFS[a.name]
            and a.exp and a.exp - now >= LEARN_MIN_SEC and not claimedElsewhere(a, p.slot) then
            DB.learned[p.item] = DB.learned[p.item] or {}
            DB.learned[p.item][a.id] = a.name or true
            S.pending = nil
            return true
        end
    end
end

------------------------------------------------------------------ display
local function fmtTime(sec)
    if sec >= 3600 then return string.format("%dh", math.floor(sec / 3600)) end
    if sec >= 60 then return string.format("%dm", math.floor(sec / 60)) end
    return string.format("%ds", math.floor(sec))
end

local function paint(i)
    local b, slot, st = S.buttons[i], S.slots[i], S.state[i] or {}
    if not b or not slot then return end
    local have = (b.spell and true) or (b.item and itemCount(b.item) > 0)
    local total = 0
    for _, id in ipairs(slot.items) do                 -- only what fits this hand's weapon
        if fitsWeapon(slot, id) then total = total + itemCount(id) end
    end
    local icon
    if slot.kind == "spell" then
        icon = select(2, spellInfo(b.spell or (slot.spells or {})[1] or 0)) or QUESTION
    else
        icon = itemIcon(b.item or slot.items[1] or 0) or QUESTION
    end
    b.icon:SetTexture(icon)
    b.count:SetText(total > 0 and total or "")
    local left = st.up and st.exp and st.exp > 0 and (st.exp - GetTime()) or nil
    local up = st.up and not (left and left <= 0)    -- ran out while the game hid buffs (combat)
    local a = up and ALPHA_ON or (have and ALPHA_HAVE or ALPHA_NONE)
    b.icon:SetAlpha(a)
    b.count:SetAlpha(a)
    if left and left > 0 then
        b.time:SetText(fmtTime(left))
        if left < (slot.warnSec or (CDB.warnMin or 5) * 60) then b.time:SetTextColor(1, 0.6, 0.1) else b.time:SetTextColor(1, 1, 1) end
    else
        b.time:SetText(up and "" or (st.known and "" or "?"))
    end
end

local function paintAll()
    for i = 1, #S.slots do paint(i) end
end

------------------------------------------------------------------ the bar
local bar, handle, plus, tip

local function macroFor(slot, item, spell)
    if slot.kind == "spell" then
        local name = spell and spellInfo(spell)
        return name and ("/cast [nomod:ctrl] " .. name) or nil
    end
    if not item then return nil end
    local text = "/use [nomod:ctrl] item:" .. item
    if slot.kind == "mh" then text = text .. "\n/use [nomod:ctrl] 16" end
    if slot.kind == "oh" then text = text .. "\n/use [nomod:ctrl] 17" end
    return text
end

local function savePoint()
    local p, _, rp, x, y = bar:GetPoint()
    CDB.point = { p, rp, x, y }
end

local function showTip(b)
    local i = b.index
    local slot, st = S.slots[i], S.state[i] or {}
    if not slot then return end
    GameTooltip:SetOwner(b, "ANCHOR_BOTTOM")
    GameTooltip:AddLine(slot.label or "Consumable")
    local left = st.up and st.exp and st.exp > 0 and st.exp - GetTime()
    if st.up and not (left and left <= 0) then
        GameTooltip:AddLine(left and ("Up, " .. fmtTime(left) .. " left") or "Up", 0.3, 1, 0.3)
    else
        GameTooltip:AddLine(st.known and "Missing" or "Unknown (in combat)", 1, 0.3, 0.3)
    end
    if slot.kind == "spell" then
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine(b.spell and ("Click: cast " .. spellSlotName(slot)) or "You don't know this spell",
            0.6, 0.8, 1)
        GameTooltip:AddLine("Ctrl-left-click: move left   Ctrl-right-click: remove", 0.6, 0.6, 0.6)
        GameTooltip:Show()
        return
    end
    for _, id in ipairs(slot.items) do
        local n = itemCount(id)
        local mark = (id == b.item) and "> " or "   "
        if not fitsWeapon(slot, id) then
            GameTooltip:AddDoubleLine(mark .. itemName(id) .. " (not for this weapon)", n,
                0.5, 0.5, 0.5, 0.5, 0.5, 0.5)
        elseif n > 0 then GameTooltip:AddDoubleLine(mark .. itemName(id), n, 1, 1, 1, 1, 1, 1)
        else GameTooltip:AddDoubleLine(mark .. itemName(id), 0, 0.5, 0.5, 0.5, 0.5, 0.5, 0.5) end
    end
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine(b.item and ("Click: use " .. itemName(b.item)) or "None in your bags", 0.6, 0.8, 1)
    GameTooltip:AddLine("Ctrl-left-click: move left   Ctrl-right-click: remove", 0.6, 0.6, 0.6)
    GameTooltip:Show()
end

local layout                        -- forward

local function postClick(b, button, down)
    if down or inCombat() then return end        -- registered for up and down: act once
    local i = b.index
    local slot = S.slots[i]
    if not slot then return end
    if IsControlKeyDown() then
        if button == "RightButton" then
            CDB.edited = true
            table.remove(S.slots, i)
            table.remove(S.state, i)
            say("removed " .. (slot.label or "slot") .. ". /cbar reset brings back the defaults.")
        elseif i > 1 then
            CDB.edited = true
            S.slots[i], S.slots[i - 1] = S.slots[i - 1], S.slots[i]
            S.state[i], S.state[i - 1] = S.state[i - 1], S.state[i]
        end
        GameTooltip:Hide()
        layout()
        return
    end
    if b.item then startLearning(slot, b.item) end
end

local function makeButton(i)
    local b = CreateFrame("Button", "ConsumeBarButton" .. i, bar, "SecureActionButtonTemplate")
    b:SetSize(SIZE, SIZE)
    b:RegisterForClicks("AnyUp", "AnyDown")
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetAllPoints()
    b.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    b.count = b:CreateFontString(nil, "OVERLAY", "NumberFontNormalSmall")
    b.count:SetPoint("BOTTOMRIGHT", -1, 1)
    b.time = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    b.time:SetPoint("TOP", b, "BOTTOM", 0, -1)
    b:SetScript("OnEnter", showTip)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    b:SetScript("PostClick", postClick)
    return b
end

local function wanted(slot, i)
    if slot.kind == "oh" and not offhandIsWeapon() then return false end
    if CDB.hideEmpty then
        local st = S.state[i]
        if not (st and st.up) and not bestItem(slot) and not bestSpell(slot) then return false end
    end
    return true
end

local function shouldShow()
    local mode = CDB.show
    if mode == "always" then return true end
    if mode == "group" then return IsInGroup and IsInGroup() end
    if mode == "raid" then return IsInRaid and IsInRaid() end
    if mode == "instance" then
        local inInst, kind = IsInInstance()
        return inInst and (kind == "party" or kind == "raid")
    end
    return true
end

-- Rebuild buttons, macros and positions. Out of combat only; in combat it waits for the end.
function layout()
    if inCombat() then S.dirty = true return end
    S.dirty = false
    refreshState()
    local x = 0
    local shown = 0
    for i, slot in ipairs(S.slots) do
        local b = S.buttons[i] or makeButton(i)
        S.buttons[i] = b
        b.index = i
        b.item = bestItem(slot)
        b.spell = slot.kind == "spell" and bestSpell(slot) or nil
        local m = macroFor(slot, b.item, b.spell)
        b:SetAttribute("type", m and "macro" or nil)
        b:SetAttribute("macrotext", m)
        if wanted(slot, i) then
            b:ClearAllPoints()
            b:SetPoint("LEFT", bar, "LEFT", x, 0)
            x = x + SIZE + GAP
            shown = shown + 1
            b:Show()
        else
            b:Hide()
        end
    end
    for i = #S.slots + 1, #S.buttons do
        local b = S.buttons[i]
        b:Hide()
        b:SetAttribute("type", nil)
        b:SetAttribute("macrotext", nil)
        b.item, b.spell = nil, nil
    end
    bar:SetSize(math.max(SIZE, x - GAP), SIZE)
    bar:SetScale(CDB.scale or 1)
    if shouldShow() then bar:Show() else bar:Hide() end
    handle:SetShown(not CDB.locked)
    paintAll()
end

-- Drop an item on the "+" (shown while you hold an item, or when unlocked) to give it its own slot.
local function guessKind(id)
    local n = itemName(id)
    if n:find("Stone$") or n:find("Oil$") or n:find("Poison") or n:find("^Scroll of Imbue")
        or n:find("Weightstone") or n:find("Spellstone") or n:find("Firestone") then
        return "mh"
    end
    local fn = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
    if fn then
        local classID, subID = select(6, fn(id))
        if classID == 0 and subID == 5 then return "food" end
    end
    return "buff"
end

local function addItem(id)
    if not id then return end
    if inCombat() then say("can't change the bar in combat.") return end
    for _, slot in ipairs(S.slots) do
        for _, have in ipairs(slot.items) do
            if have == id then say(itemName(id) .. " is already on the bar.") return end
        end
    end
    local kind = guessKind(id)
    CDB.edited = true
    S.slots[#S.slots + 1] = { label = itemName(id), kind = kind, items = { id }, key = "custom" }
    say("added " .. itemName(id) .. (kind ~= "buff" and (" (" .. kind .. ")") or "")
        .. ". /cbar kind " .. #S.slots .. " buff|food|mh|oh to change what it checks.")
    layout()
end

local function cursorItem()
    local kind, id = GetCursorInfo()
    if kind == "item" then return id end
end

local function updatePlus()
    local show = (cursorItem() ~= nil or not CDB.locked) and bar:IsShown()
    plus:ClearAllPoints()
    plus:SetPoint("LEFT", bar, "RIGHT", GAP, 0)
    plus:SetShown(show and true or false)
end

local function buildBar()
    bar = CreateFrame("Frame", "ConsumeBarBar", UIParent)
    bar:SetSize(SIZE, SIZE)
    bar:SetMovable(true)
    bar:SetClampedToScreen(true)
    local p = CDB.point
    bar:SetPoint(p[1], UIParent, p[2], p[3], p[4])

    handle = CreateFrame("Frame", nil, bar)
    handle:SetPoint("BOTTOMLEFT", bar, "TOPLEFT", 0, 2)
    handle:SetPoint("BOTTOMRIGHT", bar, "TOPRIGHT", 0, 2)
    handle:SetHeight(12)
    handle.bg = handle:CreateTexture(nil, "BACKGROUND")
    handle.bg:SetAllPoints()
    handle.bg:SetColorTexture(0.1, 0.4, 0.8, 0.6)
    handle.text = handle:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    handle.text:SetPoint("CENTER")
    handle.text:SetText("ConsumeBar: drag, /cbar lock")
    handle:EnableMouse(true)
    handle:RegisterForDrag("LeftButton")
    handle:SetScript("OnDragStart", function() if not inCombat() then bar:StartMoving() end end)
    handle:SetScript("OnDragStop", function() bar:StopMovingOrSizing() savePoint() end)

    plus = CreateFrame("Button", nil, UIParent)
    plus:SetSize(SIZE, SIZE)
    plus:SetFrameStrata("HIGH")
    plus.bg = plus:CreateTexture(nil, "BACKGROUND")
    plus.bg:SetAllPoints()
    plus.bg:SetColorTexture(0, 0, 0, 0.5)
    plus.text = plus:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    plus.text:SetPoint("CENTER")
    plus.text:SetText("+")
    local function drop() local id = cursorItem() if id then ClearCursor() addItem(id) end end
    plus:SetScript("OnReceiveDrag", drop)
    plus:SetScript("OnClick", drop)
    plus:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:AddLine("Drop an item here to add it to ConsumeBar")
        GameTooltip:Show()
    end)
    plus:SetScript("OnLeave", function() GameTooltip:Hide() end)
    plus:Hide()
end

------------------------------------------------------------------ slash
local function roleList()
    return table.concat(ns.CLASS_ROLES[playerClass()] or ns.ROLE_NAMES, ", ")
end

local function setRole(role)
    if not ns.ROLES[role] then
        say("roles: " .. table.concat(ns.ROLE_NAMES, ", ") .. " (yours: " .. roleList() .. ")")
        return
    end
    if inCombat() then say("can't change the bar in combat.") return end
    CDB.role = role
    CDB.slots = ns.DefaultSlots(playerClass(), role)
    CDB.listVersion, CDB.edited = ns.LIST_VERSION, nil
    S.slots, S.state = CDB.slots, {}
    say("using the " .. role .. " list (" .. #S.slots .. " slots).")
    layout()
end

local HELP = {
    "/cbar role <" .. table.concat(ns.ROLE_NAMES, "|") .. "> - load that list (replaces your edits)",
    "/cbar reset - back to your role's default list",
    "/cbar unlock | lock - move the bar (drag the blue strip)",
    "/cbar scale <0.5-2>   /cbar warn <minutes> (timer turns orange)",
    "/cbar show always|group|raid|instance",
    "/cbar hideempty - hide slots you have none of (toggle)",
    "/cbar list - slots and their items   /cbar kind <n> buff|food|mh|oh",
    "Add: hold an item and drop it on the + next to the bar. Ctrl-right-click a slot to remove it.",
}

local function slash(msg)
    local cmd, rest = (msg or ""):match("^%s*(%S*)%s*(.-)%s*$")
    cmd = (cmd or ""):lower()
    if cmd == "role" then
        setRole((rest or ""):lower())
    elseif cmd == "reset" then
        setRole(CDB.role)
    elseif cmd == "lock" or cmd == "unlock" then
        CDB.locked = (cmd == "lock")
        layout()
        updatePlus()
        say(CDB.locked and "locked." or "unlocked: drag the blue strip to move the bar.")
    elseif cmd == "scale" then
        local n = tonumber(rest)
        if n and n >= 0.5 and n <= 2 then CDB.scale = n layout() else say("scale 0.5 to 2") end
    elseif cmd == "warn" then
        local n = tonumber(rest)
        if n and n >= 0 then CDB.warnMin = n paintAll() say("timers turn orange under " .. n .. " min.") end
    elseif cmd == "show" then
        local m = (rest or ""):lower()
        if m == "always" or m == "group" or m == "raid" or m == "instance" then
            CDB.show = m
            layout()
            say("showing: " .. m)
        else say("/cbar show always|group|raid|instance") end
    elseif cmd == "hideempty" then
        CDB.hideEmpty = not CDB.hideEmpty
        layout()
        say("slots with nothing in your bags are " .. (CDB.hideEmpty and "hidden." or "shown (faded)."))
    elseif cmd == "kind" then
        local n, k = rest:match("^(%d+)%s+(%a+)$")
        n = tonumber(n)
        if n and S.slots[n] and S.slots[n].kind == "spell" then
            say("slot " .. n .. " is a spell; its kind can't change.")
        elseif n and S.slots[n] and (k == "buff" or k == "food" or k == "mh" or k == "oh") then
            CDB.edited = true
            S.slots[n].kind = k
            layout()
            say("slot " .. n .. " now checks " .. k .. ".")
        else say("/cbar kind <slot number> buff|food|mh|oh (see /cbar list)") end
    elseif cmd == "list" then
        say("role " .. CDB.role .. ":")
        for i, slot in ipairs(S.slots) do
            local names = {}
            if slot.kind == "spell" then
                names[1] = spellSlotName(slot) .. (bestSpell(slot) and " (known)" or " (not known)")
            end
            for _, id in ipairs(slot.items) do names[#names + 1] = itemName(id) .. " x" .. itemCount(id) end
            print(string.format("  %d. %s [%s]: %s", i, slot.label or "?", slot.kind, table.concat(names, ", ")))
        end
    else
        say("consumables bar. Role: " .. CDB.role .. " (" .. roleList() .. ")")
        for _, line in ipairs(HELP) do print("  " .. line) end
    end
end

------------------------------------------------------------------ events
local ev = CreateFrame("Frame")
local elapsed = 0

local function reg(event, unit)
    pcall(function()
        if unit then ev:RegisterUnitEvent(event, unit) else ev:RegisterEvent(event) end
    end)
end

ev:SetScript("OnEvent", function(_, event, arg1)
    if event == "ADDON_LOADED" then
        if arg1 ~= ADDON then return end
        setupDB()
        return
    end
    if not bar then
        if event ~= "PLAYER_LOGIN" then return end
        buildBar()
        layout()
        if CDB.firstRun then
            CDB.firstRun = nil
            say("using the " .. CDB.role .. " list. Other lists: /cbar role " .. roleList() .. ". /cbar for help.")
        end
        return
    end
    if event == "UNIT_AURA" or event == "UNIT_INVENTORY_CHANGED" then
        if arg1 and arg1 ~= "player" then return end
        local auras = refreshState()
        if learn(auras) then refreshState() end
        if CDB.hideEmpty then layout() else paintAll() end
    elseif event == "CURSOR_CHANGED" then
        updatePlus()
    elseif event == "PLAYER_REGEN_ENABLED" then
        layout()
        updatePlus()
    else
        -- bags, gear, group, zone, item data: rebuild (waits for the end of combat if needed)
        if event == "BAG_UPDATE_DELAYED" and S.pending then learn(scanAuras()) end   -- bag count may drop after the buff shows
        layout()
    end
end)

ev:SetScript("OnUpdate", function(_, dt)
    elapsed = elapsed + dt
    if elapsed < 0.5 or not bar then return end
    elapsed = 0
    paintAll()
end)

reg("ADDON_LOADED")
reg("PLAYER_LOGIN")
reg("PLAYER_ENTERING_WORLD")
reg("UNIT_AURA", "player")
reg("UNIT_INVENTORY_CHANGED", "player")
reg("PLAYER_EQUIPMENT_CHANGED")
reg("BAG_UPDATE_DELAYED")
reg("PLAYER_REGEN_ENABLED")
reg("GET_ITEM_INFO_RECEIVED")
reg("GROUP_ROSTER_UPDATE")
reg("ZONE_CHANGED_NEW_AREA")
reg("CURSOR_CHANGED")
reg("SPELLS_CHANGED")

SLASH_CONSUMEBAR1 = "/cbar"
SLASH_CONSUMEBAR2 = "/consumebar"
SlashCmdList.CONSUMEBAR = slash

ns.Internal = { layout = function() layout() end, slash = slash, refreshState = refreshState,
                addItem = addItem, findBuff = findBuff }
ConsumeBar_Internal = ns.Internal
