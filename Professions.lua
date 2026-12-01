-- Huens Liste - Professions.lua
-- Profession cooldowns (Quality of Life, opt-in): Mooncloth, transmutes, the Salt
-- Shaker and any other craft with a long cooldown. Pops up on screen when one is
-- ready again, also for the cooldowns of your other characters.
--
-- Where the cooldowns come from:
--   * Recipes: read from the profession window whenever it is open (both the classic
--     and the modern profession API). Every recipe that is on a long cooldown gets
--     tracked, so new Forever cooldowns work without a list in the addon. A recipe is
--     known from the first time it is seen on cooldown, i.e. after crafting it once.
--   * Salt Shaker: an item in the bags, read from its item cooldown.
-- Saved account-wide per character, so /hl cd can list your alts too.
local ADDON, HL = ...

local SALT_SHAKER = 15846
local MIN_COOLDOWN = 15 * 60 -- shorter cooldowns aren't profession cooldowns
local CHECK_EVERY = 20

local function now() return GetServerTime() end

-- This character's record in the shared DB
local function myRecord()
    local db = HL.db
    if type(db.profCD) ~= "table" then db.profCD = {} end
    local okG, guid = pcall(UnitGUID, "player")
    if not okG or not guid or HL.IsSecret(guid) then return nil end
    local rec = db.profCD[guid]
    if not rec then rec = { list = {} }; db.profCD[guid] = rec end
    rec.name = HL.me and HL.ShortName(HL.me) or UnitName("player")
    local okC, _, classFile = pcall(UnitClass, "player")
    if okC and type(classFile) == "string" and not HL.IsSecret(classFile) then rec.class = classFile end
    if type(rec.list) ~= "table" then rec.list = {} end
    return rec
end

-- remaining in seconds; nil/0 = ready or not on cooldown
local function record(key, name, icon, remaining)
    if not HL.db or not name then return end
    local rec = myRecord()
    if not rec then return end
    local e = rec.list[key]
    if remaining and remaining >= MIN_COOLDOWN then
        local ready = now() + math.floor(remaining + 0.5)
        if not e then e = {}; rec.list[key] = e end
        -- a new cooldown (crafted again): it may pop up again when it's done
        if not e.ready or ready > e.ready + 120 then e.told = nil end
        e.n, e.icon, e.ready = name, icon or e.icon, ready
    elseif e and e.ready and e.ready > now() + 60 then
        -- the game says it's ready already (e.g. the cooldown was shortened)
        e.ready = now()
    end
end

---------------------------------------------------------------------------
-- Reading cooldowns
---------------------------------------------------------------------------
local function scanClassicTradeSkills()
    if not (GetNumTradeSkills and GetTradeSkillCooldown and GetTradeSkillInfo) then return false end
    local okN, n = pcall(GetNumTradeSkills)
    if not okN or type(n) ~= "number" or n == 0 then return false end
    for i = 1, n do
        local okI, name, kind = pcall(GetTradeSkillInfo, i)
        if okI and name and kind ~= "header" and kind ~= "subheader" then
            local okC, cd = pcall(GetTradeSkillCooldown, i)
            if okC and type(cd) == "number" and cd > 0 then
                local okT, icon = pcall(GetTradeSkillIcon, i)
                record("r:" .. name, name, okT and icon or nil, cd)
            end
        end
    end
    return true
end

local function scanModernTradeSkills()
    local T = C_TradeSkillUI
    if not (T and T.GetAllRecipeIDs and T.GetRecipeCooldown and T.GetRecipeInfo) then return false end
    local okA, ids = pcall(T.GetAllRecipeIDs)
    if not okA or type(ids) ~= "table" or #ids == 0 then return false end
    for _, id in ipairs(ids) do
        local okC, cd = pcall(T.GetRecipeCooldown, id)
        if okC and type(cd) == "number" and cd > 0 then
            local okI, info = pcall(T.GetRecipeInfo, id)
            if okI and type(info) == "table" and info.name then
                record("r:" .. info.name, info.name, info.icon, cd)
            end
        end
    end
    return true
end

function HL:ScanProfessionCooldowns()
    if not self.db then return end
    if not scanModernTradeSkills() then scanClassicTradeSkills() end
end

local function itemCount(id)
    local get = (C_Item and C_Item.GetItemCount) or GetItemCount
    if not get then return 0 end
    local ok, c = pcall(get, id)
    return (ok and type(c) == "number") and c or 0
end

local function scanSaltShaker()
    if itemCount(SALT_SHAKER) == 0 then return end
    local get = (C_Container and C_Container.GetItemCooldown) or GetItemCooldown
    if not get then return end
    local ok, start, duration = pcall(get, SALT_SHAKER)
    if not ok or HL.IsSecret(start) or HL.IsSecret(duration) then return end
    local remaining = 0
    if type(start) == "number" and type(duration) == "number" and start > 0 and duration > 0 then
        remaining = start + duration - GetTime()
    end
    local getName = (C_Item and C_Item.GetItemNameByID) or function(i) return (GetItemInfo(i)) end
    local okN, name = pcall(getName, SALT_SHAKER)
    local getIcon = (C_Item and C_Item.GetItemIconByID) or GetItemIcon
    local okI, icon = pcall(getIcon, SALT_SHAKER)
    record("i:" .. SALT_SHAKER, (okN and type(name) == "string") and name or "Salt Shaker", okI and icon or nil, remaining)
end

---------------------------------------------------------------------------
-- The pop-up
---------------------------------------------------------------------------
local popup

local function createPopup()
    popup = CreateFrame("Frame", "HuensListeProfessionFrame", UIParent, "BackdropTemplate")
    popup:SetSize(320, 64)
    popup:SetFrameStrata("HIGH")
    popup:SetClampedToScreen(true)
    popup:SetMovable(true)
    popup:EnableMouse(true)
    popup:RegisterForDrag("LeftButton")
    popup:SetScript("OnDragStart", popup.StartMoving)
    popup:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local point, _, relPoint, x, y = self:GetPoint()
        HL.settings.profCDPos = { point, relPoint, x, y }
    end)
    if popup.SetBackdrop then
        popup:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8x8", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
            edgeSize = 14, insets = { left = 3, right = 3, top = 3, bottom = 3 } })
        popup:SetBackdropColor(0.05, 0.05, 0.05, 0.9)
        popup:SetBackdropBorderColor(1, 0.82, 0)
    end
    popup.icon = popup:CreateTexture(nil, "ARTWORK")
    popup.icon:SetSize(40, 40)
    popup.icon:SetPoint("LEFT", 12, 0)
    popup.title = popup:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    popup.title:SetPoint("TOPLEFT", popup.icon, "TOPRIGHT", 10, -2)
    popup.title:SetText("Profession cooldown ready")
    popup.text = popup:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    popup.text:SetPoint("TOPLEFT", popup.title, "BOTTOMLEFT", 0, -4)
    popup.text:SetJustifyH("LEFT")
    popup.text:SetWidth(240)
    local close = CreateFrame("Button", nil, popup, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", 2, 2)
    close:SetScript("OnClick", function() HL:DismissProfessionPopup() end)
    popup:Hide()
end

local function placePopup()
    popup:ClearAllPoints()
    local p = HL.settings.profCDPos
    if type(p) == "table" and p[1] then
        popup:SetPoint(p[1], UIParent, p[2], p[3], p[4])
    else
        popup:SetPoint("TOP", UIParent, "TOP", 0, -150)
    end
end

function HL:ResetProfessionPopupPosition()
    self.settings.profCDPos = nil
    if popup then placePopup() end
end

-- Ready and not shown yet, on every character of the account: { e = entry, who = name or nil }
-- (who is nil for the character you're playing). "told" lives in the shared DB, so a
-- cooldown shown on one character doesn't pop up again on another.
local function readyEntries()
    local me = myRecord()
    local list = {}
    local t = now()
    for _, rec in pairs(HL.db.profCD or {}) do
        for _, e in pairs(rec.list or {}) do
            if e.ready and e.ready <= t and not e.told then
                list[#list + 1] = { e = e, who = (rec ~= me) and tostring(rec.name or "?") or nil }
            end
        end
    end
    table.sort(list, function(a, b)
        if (a.who == nil) ~= (b.who == nil) then return a.who == nil end -- own character first
        if (a.who or "") ~= (b.who or "") then return (a.who or "") < (b.who or "") end
        return a.e.n < b.e.n
    end)
    return list
end

local function label(item) return item.who and (item.e.n .. " on " .. item.who) or item.e.n end

local shown = {}

function HL:DismissProfessionPopup()
    for _, item in ipairs(shown) do item.e.told = true end
    shown = {}
    if popup then popup:Hide() end
end

local function check()
    if not HL.settings or not HL.db then return end
    scanSaltShaker()
    if not HL.settings.profCDReminder then return end
    if InCombatLockdown and InCombatLockdown() then return end -- shown after the fight
    local ready = readyEntries()
    if #ready == 0 then return end
    if not popup then createPopup(); placePopup() end
    local names, fresh = {}, false
    local seen = {}
    for _, item in ipairs(shown) do seen[item.e] = true end
    for _, item in ipairs(ready) do
        names[#names + 1] = label(item)
        if not seen[item.e] then fresh = true end
    end
    shown = ready
    popup.icon:SetTexture(ready[1].e.icon or "Interface\\Icons\\INV_Misc_PocketWatch_01")
    if #ready == 1 and not ready[1].who then
        popup.text:SetText(names[1] .. " is ready again.")
    elseif #ready == 1 then
        popup.text:SetText(ready[1].e.n .. " is ready on " .. ready[1].who .. ".")
    else
        popup.text:SetText(table.concat(names, "\n"))
    end
    popup:SetHeight(math.max(64, 44 + popup.text:GetStringHeight()))
    if fresh then
        popup:Show()
        HL:Print("Ready again: |cff40ff40" .. table.concat(names, ", ") .. "|r")
        if HL.settings.sound and PlaySound and SOUNDKIT and SOUNDKIT.READY_CHECK then
            pcall(PlaySound, SOUNDKIT.READY_CHECK, "Master")
        end
    end
end

function HL:CheckProfessionCooldowns() check() end

function HL:TestProfessionPopup()
    if not popup then createPopup(); placePopup() end
    popup.icon:SetTexture("Interface\\Icons\\INV_Fabric_Moonrag_01")
    popup.text:SetText("Mooncloth is ready again. (test)")
    popup:Show()
end

---------------------------------------------------------------------------
-- /hl cd
---------------------------------------------------------------------------
local function remainingText(sec)
    if sec <= 0 then return "|cff40ff40ready|r" end
    local d, h, m = math.floor(sec / 86400), math.floor(sec % 86400 / 3600), math.floor(sec % 3600 / 60)
    if d > 0 then return ("%dd %dhr"):format(d, h) end
    if h > 0 then return ("%dhr %dm"):format(h, m) end
    return ("%dm"):format(math.max(1, m))
end

function HL:PrintProfessionCooldowns()
    scanSaltShaker()
    local db = self.db.profCD or {}
    local any = false
    local t = now()
    self:Print("Profession cooldowns:")
    for _, rec in pairs(db) do
        local rows = {}
        for _, e in pairs(rec.list or {}) do rows[#rows + 1] = e end
        if #rows > 0 then
            any = true
            table.sort(rows, function(a, b) return a.n < b.n end)
            local parts = {}
            for _, e in ipairs(rows) do parts[#parts + 1] = e.n .. ": " .. remainingText((e.ready or 0) - t) end
            print("  " .. tostring(rec.name) .. " – " .. table.concat(parts, ", "))
        end
    end
    if not any then
        print("  Nothing tracked yet. Craft something with a cooldown (with the profession window open) or use the Salt Shaker.")
    end
end

---------------------------------------------------------------------------
-- Account window: every character and what is on cooldown
---------------------------------------------------------------------------
local listFrame

local function classColored(rec)
    local c = rec.class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[rec.class]
    local name = tostring(rec.name or "?")
    if c then return ("|cff%02x%02x%02x%s|r"):format(c.r * 255, c.g * 255, c.b * 255, name) end
    return "|cffffd100" .. name .. "|r"
end

-- Lines for the window: characters sorted by name, their cooldowns by time left
function HL:ProfessionCooldownLines()
    local recs, t = {}, now()
    for _, rec in pairs(self.db.profCD or {}) do
        local rows = {}
        for _, e in pairs(rec.list or {}) do rows[#rows + 1] = e end
        if #rows > 0 then
            table.sort(rows, function(a, b)
                if (a.ready or 0) ~= (b.ready or 0) then return (a.ready or 0) < (b.ready or 0) end
                return a.n < b.n
            end)
            recs[#recs + 1] = { rec = rec, rows = rows }
        end
    end
    table.sort(recs, function(a, b) return tostring(a.rec.name) < tostring(b.rec.name) end)
    local left, right = {}, {}
    for i, r in ipairs(recs) do
        if i > 1 then left[#left + 1] = " "; right[#right + 1] = " " end
        left[#left + 1] = classColored(r.rec)
        right[#right + 1] = " "
        for _, e in ipairs(r.rows) do
            local icon = e.icon and ("|T" .. tostring(e.icon) .. ":14:14:0:0|t ") or ""
            left[#left + 1] = "   " .. icon .. e.n
            right[#right + 1] = remainingText((e.ready or 0) - t)
        end
    end
    return left, right
end

local function refreshList()
    if not listFrame or not listFrame:IsShown() then return end
    scanSaltShaker()
    local left, right = HL:ProfessionCooldownLines()
    if #left == 0 then
        listFrame.left:SetText("Nothing tracked yet.\n\nCraft something with a cooldown\n(Mooncloth, a transmute ...) or use\nthe Salt Shaker, then it shows up here.")
        listFrame.right:SetText("")
    else
        listFrame.left:SetText(table.concat(left, "\n"))
        listFrame.right:SetText(table.concat(right, "\n"))
    end
    listFrame:SetHeight(math.max(90, listFrame.left:GetStringHeight() + 52))
end

local function createList()
    listFrame = CreateFrame("Frame", "HuensListeCooldownList", UIParent, "BackdropTemplate")
    listFrame:SetSize(300, 120)
    listFrame:SetPoint("CENTER", UIParent, "CENTER", 260, 60)
    listFrame:SetFrameStrata("DIALOG")
    listFrame:SetClampedToScreen(true)
    listFrame:SetMovable(true)
    listFrame:EnableMouse(true)
    listFrame:RegisterForDrag("LeftButton")
    listFrame:SetScript("OnDragStart", listFrame.StartMoving)
    listFrame:SetScript("OnDragStop", listFrame.StopMovingOrSizing)
    if listFrame.SetBackdrop then
        listFrame:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8x8", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
            edgeSize = 14, insets = { left = 3, right = 3, top = 3, bottom = 3 } })
        listFrame:SetBackdropColor(0.05, 0.05, 0.05, 0.94)
        listFrame:SetBackdropBorderColor(0.6, 0.6, 0.6)
    end
    local title = listFrame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    title:SetPoint("TOPLEFT", 12, -10)
    title:SetText("Profession cooldowns")
    local close = CreateFrame("Button", nil, listFrame, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", 2, 2)
    listFrame.left = listFrame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    listFrame.left:SetPoint("TOPLEFT", 12, -34)
    listFrame.left:SetJustifyH("LEFT")
    listFrame.left:SetWidth(200)
    if listFrame.left.SetSpacing then listFrame.left:SetSpacing(2) end
    listFrame.right = listFrame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    listFrame.right:SetPoint("TOPRIGHT", -12, -34)
    listFrame.right:SetJustifyH("RIGHT")
    listFrame.right:SetWidth(80)
    if listFrame.right.SetSpacing then listFrame.right:SetSpacing(2) end
    -- Escape closes it, like other windows
    if UISpecialFrames then table.insert(UISpecialFrames, "HuensListeCooldownList") end
    local acc = 0
    listFrame:SetScript("OnUpdate", function(_, elapsed)
        acc = acc + elapsed
        if acc >= 30 then acc = 0; refreshList() end
    end)
    listFrame:SetScript("OnShow", refreshList)
    listFrame:Hide()
end

function HL:ToggleProfessionList(show)
    if not listFrame then createList() end
    if show == nil then show = not listFrame:IsShown() end
    if show then listFrame:Show(); refreshList() else listFrame:Hide() end
end

-- Forget one tracked cooldown of this character by name (e.g. after dropping a profession)
function HL:ForgetProfessionCooldown(name)
    local rec = myRecord()
    if not rec or not name or name == "" then return false end
    for key, e in pairs(rec.list) do
        if e.n and e.n:lower() == name:lower() then rec.list[key] = nil return true end
    end
    return false
end

---------------------------------------------------------------------------
-- Wiring
---------------------------------------------------------------------------
HL:On("PLAYER_LOGIN", function()
    if HL.settings.profCDReminder == nil then HL.settings.profCDReminder = false end
    C_Timer.NewTicker(CHECK_EVERY, check)
    C_Timer.After(8, check) -- after login, once the bags and names are known
end)

for _, ev in ipairs({ "TRADE_SKILL_SHOW", "TRADE_SKILL_UPDATE", "TRADE_SKILL_LIST_UPDATE" }) do
    HL:On(ev, function() HL:ScanProfessionCooldowns() end)
end
HL:On("BAG_UPDATE_COOLDOWN", scanSaltShaker)
HL:On("PLAYER_REGEN_ENABLED", check)
