-- Huens Liste - Who.lua
-- A /who window without the 50-player cap: /hl who [query]
--
-- The server answers every /who with at most 50 players. When an answer is full, the
-- search is split into smaller ones and asked again, until every piece comes back
-- under 50; the answers are merged. Splitting goes: the top level on its own (where
-- most players are at max level), then halves of the level range, then - for a
-- single full level - by class, then by race. Each /who needs a click or a
-- key press (the game blocks automatic /who), so a big search takes a few clicks
-- on "Next". KOS and Swine players are marked in the list.
local ADDON, HL = ...

local CAP = 50
local TIMEOUT = 6 -- seconds without an answer: the server ignored us (sent too fast)
local ROWS, ROW_H = 18, 16
local SKULL = "|TInterface\\TargetingFrame\\UI-RaidTargetingIcon_8:14:14:0:0|t"

local state            -- the running search
local frame            -- the window
local results, sorted = {}, {}
local sortKey, sortDesc = "level", true

local function maxLevel()
    for _, fn in ipairs({ GetMaxLevelForPlayerExpansion, GetMaxPlayerLevel }) do
        if fn then
            local ok, v = pcall(fn)
            if ok and type(v) == "number" and v > 0 then return v end
        end
    end
    return 60
end

-- Splits a query into the filter text and its level range (if any)
local function parseQuery(q)
    q = strtrim(q or "")
    local lo, hi
    local rest = q:gsub("%f[%w](%d+)%s*%-%s*(%d+)%f[%W]", function(a, b)
        if not lo then lo, hi = tonumber(a), tonumber(b) end
        return ""
    end, 1)
    if not lo then
        -- a single level: "60"
        rest = rest:gsub("^(%d+)%s+", function(a) lo = tonumber(a); hi = lo; return "" end, 1)
        rest = rest:gsub("%s+(%d+)$", function(a) if not lo then lo = tonumber(a); hi = lo end; return "" end, 1)
        if not lo and rest:match("^%d+$") then lo = tonumber(rest); hi = lo; rest = "" end
    end
    lo, hi = lo or 1, hi or maxLevel()
    if lo > hi then lo, hi = hi, lo end
    return strtrim((rest:gsub("%s+", " "))), lo, hi
end

-- Class and race names in the game's language, for c-"..." and r-"..."
local function classNames()
    local list = {}
    if GetNumClasses and GetClassInfo then
        local okN, n = pcall(GetNumClasses)
        for i = 1, (okN and tonumber(n)) or 0 do
            local ok, name = pcall(GetClassInfo, i)
            if ok and type(name) == "string" and name ~= "" then list[#list + 1] = name end
        end
    end
    if #list == 0 then
        list = { "Warrior", "Paladin", "Hunter", "Rogue", "Priest", "Shaman", "Mage", "Warlock", "Druid" }
    end
    return list
end

local function raceNames()
    local list, seen = {}, {}
    local okF, faction = pcall(UnitFactionGroup, "player")
    local C = C_CreatureInfo
    if C and C.GetRaceInfo and C.GetFactionInfo then
        for id = 1, 100 do
            local okR, info = pcall(C.GetRaceInfo, id)
            local okG, fac = pcall(C.GetFactionInfo, id)
            if okR and type(info) == "table" and type(info.raceName) == "string" and okG and type(fac) == "table"
                and (not okF or fac.groupTag == faction) and not seen[info.raceName] then
                seen[info.raceName] = true
                list[#list + 1] = info.raceName
            end
        end
    end
    if #list == 0 then
        list = (okF and faction == "Horde") and { "Orc", "Undead", "Tauren", "Troll" }
            or { "Human", "Dwarf", "Night Elf", "Gnome" }
    end
    return list
end

local function hasFilter(base, letter)
    return base:lower():find("%f[%w]" .. letter .. "%-") ~= nil
end

-- The /who text for one piece of the search
local function pieceText(piece)
    local parts = {}
    if state.base ~= "" then parts[#parts + 1] = state.base end
    if piece.class then parts[#parts + 1] = 'c-"' .. piece.class .. '"' end
    if piece.race then parts[#parts + 1] = 'r-"' .. piece.race .. '"' end
    parts[#parts + 1] = (piece[1] == piece[2]) and tostring(piece[1]) or (piece[1] .. "-" .. piece[2])
    return table.concat(parts, " ")
end

-- A full answer: what to ask instead (nil = can't split any further)
local function split(piece)
    local lo, hi = piece[1], piece[2]
    local function copy(a, b, class, race)
        return { a, b, class = class or piece.class, race = race or piece.race }
    end
    if lo < hi then
        if hi == state.top then
            -- most people in a big search are at max level: ask for it on its own first
            return { copy(hi, hi), copy(lo, hi - 1) }
        end
        local mid = math.floor((lo + hi) / 2)
        return { copy(lo, mid), copy(mid + 1, hi) }
    end
    if not piece.class and not hasFilter(state.base, "c") then
        local out = {}
        for _, c in ipairs(classNames()) do out[#out + 1] = copy(lo, hi, c) end
        return out
    end
    if not piece.race and not hasFilter(state.base, "r") then
        local out = {}
        for _, r in ipairs(raceNames()) do out[#out + 1] = copy(lo, hi, nil, r) end
        return out
    end
end

---------------------------------------------------------------------------
-- Talking to the server
---------------------------------------------------------------------------
-- While our search runs, Blizzard's friends window must not jump open with the result
local function quietBlizzard(on)
    for _, f in ipairs({ FriendsFrame, WhoFrame }) do
        if f and f.UnregisterEvent then
            if on then pcall(f.UnregisterEvent, f, "WHO_LIST_UPDATE")
            else pcall(f.RegisterEvent, f, "WHO_LIST_UPDATE") end
        end
    end
end

local function send(query)
    local F = C_FriendList
    if not (F and F.SendWho) then return false end
    if F.SetWhoToUi then pcall(F.SetWhoToUi, true) end
    quietBlizzard(true)
    local origin = Enum and Enum.SocialWhoOrigin and Enum.SocialWhoOrigin.Social
    local ok = pcall(F.SendWho, query, origin)
    return ok
end

local function finishRequest()
    quietBlizzard(false)
    if C_FriendList and C_FriendList.SetWhoToUi then pcall(C_FriendList.SetWhoToUi, false) end
end

local updateStatus, refresh

-- One step: sends the next level range. Must run from a click or key press.
function HL:WhoStep(query)
    if query and (not state or state.raw ~= query) then
        local base, lo, hi = parseQuery(query)
        state = { raw = query, base = base, queue = { { lo, hi } }, full = {}, asked = 0, top = hi }
        results = {}
        refresh()
    end
    if not state then return end
    if state.pending then
        if GetTime() - state.pending.t < TIMEOUT then return end
        table.insert(state.queue, 1, state.pending.range) -- no answer: try again
        state.pending = nil
    end
    local range = table.remove(state.queue, 1)
    if not range then updateStatus() return end
    local text = pieceText(range)
    state.last = text
    if not send(text) then
        table.insert(state.queue, 1, range)
        updateStatus("The game didn't accept the search.")
        return
    end
    state.asked = state.asked + 1
    local token = {}
    state.pending = { range = range, t = GetTime(), token = token }
    updateStatus()
    C_Timer.After(TIMEOUT, function()
        if state and state.pending and state.pending.token == token then
            table.insert(state.queue, 1, state.pending.range)
            state.pending = nil
            finishRequest()
            updateStatus("No answer from the server - /who has a short cooldown. Click again.")
        end
    end)
end

HL:On("WHO_LIST_UPDATE", function()
    if not state or not state.pending then return end
    local F = C_FriendList
    local range = state.pending.range
    state.pending = nil
    local okN, n = pcall(F.GetNumWhoResults)
    n = (okN and tonumber(n)) or 0
    for i = 1, n do
        local ok, info = pcall(F.GetWhoInfo, i)
        if ok and type(info) == "table" and type(info.fullName) == "string" and not HL.IsSecret(info.fullName) then
            local full = HL.NormalizeName(info.fullName) or info.fullName
            results[HL.Key(full)] = {
                raw = info.fullName, -- the name exactly as the game gave it (for whispers and invites)
                full = full, name = HL.ShortName(full), level = tonumber(info.level) or 0,
                class = info.classStr or "", classFile = info.filename, race = info.raceStr or "",
                guild = info.fullGuildName or "", zone = info.area or "",
            }
            -- keep class/level of people on our lists up to date
            if HL:Find(full) then HL:NoteInfo(full, info.filename, info.level) end
        end
    end
    if n >= CAP then
        local pieces = split(range)
        if pieces then
            for i = #pieces, 1, -1 do table.insert(state.queue, 1, pieces[i]) end
        else
            state.full[#state.full + 1] = pieceText(range)
        end
    end
    finishRequest()
    refresh()
    updateStatus()
end)

---------------------------------------------------------------------------
-- Window
---------------------------------------------------------------------------
local COLS = {
    { key = "name", label = "Name", width = 150 },
    { key = "level", label = "Lvl", width = 34 },
    { key = "class", label = "Class", width = 72 },
    { key = "guild", label = "Guild", width = 120 },
    { key = "zone", label = "Zone", width = 140 },
}

---------------------------------------------------------------------------
-- Whispered this session: a check mark in the list
---------------------------------------------------------------------------
-- Kept through /reload, cleared at the next real login.
local CHECK = "|TInterface\\RaidFrame\\ReadyCheck-Ready:13:13:0:0|t"

local function whispered()
    if type(HL.db.whispered) ~= "table" then HL.db.whispered = {} end
    return HL.db.whispered
end

function HL:WasWhispered(full) return full and whispered()[HL.Key(full)] and true or false end

HL:On("PLAYER_ENTERING_WORLD", function(isInitialLogin)
    if isInitialLogin and HL.db then HL.db.whispered = {} end
end)

-- Fires for every whisper you send, from the menu or typed in chat
HL:On("CHAT_MSG_WHISPER_INFORM", function(_, target)
    if type(target) ~= "string" or HL.IsSecret(target) or not HL.db then return end
    local full = HL.NormalizeName(target)
    if not full then return end
    whispered()[HL.Key(full)] = true
    if frame and frame:IsShown() then refresh() end
end)

local function listMark(full)
    local list = HL:Find(full)
    if list == "kos" then return SKULL .. " " end
    if list == "avoid" then return "|cffff8040[Swine]|r " end
    return ""
end

---------------------------------------------------------------------------
-- Right-click menu: Whisper, Invite, KOS, Swine (like right-clicking a name in chat)
---------------------------------------------------------------------------
local function whisper(name)
    if ChatFrameUtil and ChatFrameUtil.SendTell then
        if pcall(ChatFrameUtil.SendTell, name) then return end
    end
    if ChatFrame_SendTell and pcall(ChatFrame_SendTell, name) then return end
    if ChatFrame_OpenChat then ChatFrame_OpenChat("/w " .. name .. " ") end
end

local function invite(name)
    if C_PartyInfo and C_PartyInfo.InviteUnit then
        if pcall(C_PartyInfo.InviteUnit, name) then return end
    end
    if InviteUnit then pcall(InviteUnit, name) end
end

local function menuEntries(r)
    local list = HL:Find(r.full)
    return {
        { text = "Whisper", func = function() whisper(r.raw or r.full) end },
        { text = "Invite", func = function() invite(r.raw or r.full) end },
        { text = list == "kos" and "On the KOS List" or "Add to KOS List", disabled = list == "kos",
          func = function() HL:PromptAdd(r.full, "kos") end },
        { text = list == "avoid" and "On the Swine List" or "Add to Swine List", disabled = list == "avoid",
          func = function() HL:PromptAdd(r.full, "avoid") end },
    }
end

-- Fallback menu for clients without MenuUtil: a small frame with buttons
local fallbackMenu
local function showFallbackMenu(owner, r)
    if not fallbackMenu then
        fallbackMenu = CreateFrame("Frame", nil, UIParent, "BackdropTemplate")
        fallbackMenu:SetFrameStrata("FULLSCREEN_DIALOG")
        fallbackMenu:EnableMouse(true)
        if fallbackMenu.SetBackdrop then
            fallbackMenu:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8x8", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
                edgeSize = 12, insets = { left = 3, right = 3, top = 3, bottom = 3 } })
            fallbackMenu:SetBackdropColor(0.05, 0.05, 0.05, 0.97)
        end
        fallbackMenu.title = fallbackMenu:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        fallbackMenu.title:SetPoint("TOPLEFT", 10, -8)
        fallbackMenu.buttons = {}
        -- closes when the mouse leaves for a moment
        fallbackMenu:SetScript("OnUpdate", function(self, elapsed)
            if self:IsMouseOver() then self.away = 0 return end
            self.away = (self.away or 0) + elapsed
            if self.away > 1 then self:Hide() end
        end)
    end
    local m = fallbackMenu
    m.title:SetText(r.name)
    local entries = menuEntries(r)
    for i, e in ipairs(entries) do
        local b = m.buttons[i]
        if not b then
            b = CreateFrame("Button", nil, m)
            b:SetSize(150, 18)
            b:SetPoint("TOPLEFT", 8, -24 - (i - 1) * 18)
            b:SetNormalFontObject("GameFontHighlightSmall")
            b:SetDisabledFontObject("GameFontDisableSmall")
            local hl = b:CreateTexture(nil, "HIGHLIGHT")
            hl:SetAllPoints()
            hl:SetColorTexture(1, 1, 1, 0.12)
            m.buttons[i] = b
        end
        b:SetText(e.text)
        if b:GetFontString() then b:GetFontString():ClearAllPoints(); b:GetFontString():SetPoint("LEFT", 4, 0) end
        b:SetEnabled(not e.disabled)
        b:SetScript("OnClick", function() m:Hide(); e.func() end)
        b:Show()
    end
    for i = #entries + 1, #m.buttons do m.buttons[i]:Hide() end
    m:SetSize(166, 32 + #entries * 18)
    local x, y = GetCursorPosition()
    local scale = UIParent:GetEffectiveScale()
    m:ClearAllPoints()
    m:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", x / scale - 8, y / scale + 8)
    m.away = 0
    m:Show()
end

local function showMenu(owner, r)
    if MenuUtil and MenuUtil.CreateContextMenu then
        local ok = pcall(MenuUtil.CreateContextMenu, owner, function(_, root)
            root:CreateTitle(r.name)
            for _, e in ipairs(menuEntries(r)) do
                local b = root:CreateButton(e.text, e.func)
                if e.disabled and b and b.SetEnabled then b:SetEnabled(false) end
            end
        end)
        if ok then return end
    end
    showFallbackMenu(owner, r)
end

local function classColor(file)
    local c = file and RAID_CLASS_COLORS and RAID_CLASS_COLORS[file]
    if c then return ("|cff%02x%02x%02x"):format(c.r * 255, c.g * 255, c.b * 255) end
    return "|cffffffff"
end

function refresh()
    sorted = {}
    for _, r in pairs(results) do sorted[#sorted + 1] = r end
    table.sort(sorted, function(a, b)
        local x, y = a[sortKey], b[sortKey]
        if x ~= y then
            if sortDesc then return x > y end
            return x < y
        end
        return a.name < b.name
    end)
    if not frame or not frame:IsShown() then return end
    local offset = frame.offset or 0
    local maxOffset = math.max(0, #sorted - ROWS)
    if offset > maxOffset then offset = maxOffset; frame.offset = offset end
    for i = 1, ROWS do
        local row, r = frame.rows[i], sorted[offset + i]
        if r then
            row.data = r
            row.cells[1]:SetText((HL:WasWhispered(r.full) and (CHECK .. " ") or "") .. listMark(r.full)
                .. classColor(r.classFile) .. r.name .. "|r")
            row.cells[2]:SetText(r.level > 0 and r.level or "?")
            row.cells[3]:SetText(classColor(r.classFile) .. r.class .. "|r")
            row.cells[4]:SetText(r.guild ~= "" and ("<" .. r.guild .. ">") or "")
            row.cells[5]:SetText(r.zone)
            row:Show()
        else
            row.data = nil
            row:Hide()
        end
    end
    for i, col in ipairs(COLS) do
        local arrow = (col.key == sortKey) and (sortDesc and " v" or " ^") or ""
        frame.headers[i]:SetText(col.label .. arrow)
    end
end

function updateStatus(msg)
    if not frame then return end
    local n = #sorted
    local text
    if msg then
        text = "|cffff8040" .. msg .. "|r"
    elseif not state then
        text = "Type a search (same as /who) and press Enter or Search."
    elseif state.pending then
        text = ("Searching %s ... %d found so far"):format(state.last or "", n)
    elseif #state.queue > 0 then
        text = ("%d found so far - the server stops at 50, keep clicking |cffffd100Next|r (%d more searches)")
            :format(n, #state.queue)
    else
        text = ("|cff40ff40Done:|r %d players"):format(n)
        if #state.full > 0 then
            text = text .. (" |cffff8040(still 50+: %s)|r"):format(table.concat(state.full, "; "))
        end
    end
    frame.status:SetText(text)
    local busy = state and state.pending
    local more = state and #state.queue > 0
    frame.search:SetText(more and "Next" or "Search")
    frame.search:SetEnabled(not busy)
end

local function createWindow()
    frame = CreateFrame("Frame", "HuensListeWhoFrame", UIParent, "BackdropTemplate")
    frame:SetSize(560, 112 + ROWS * ROW_H)
    frame:SetPoint("CENTER", 0, 40)
    frame:SetFrameStrata("DIALOG")
    frame:SetClampedToScreen(true)
    frame:SetMovable(true)
    frame:EnableMouse(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", frame.StartMoving)
    frame:SetScript("OnDragStop", frame.StopMovingOrSizing)
    if frame.SetBackdrop then
        frame:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8x8", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
            edgeSize = 14, insets = { left = 3, right = 3, top = 3, bottom = 3 } })
        frame:SetBackdropColor(0.05, 0.05, 0.05, 0.95)
        frame:SetBackdropBorderColor(0.6, 0.6, 0.6)
    end
    if UISpecialFrames then table.insert(UISpecialFrames, "HuensListeWhoFrame") end

    local title = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    title:SetPoint("TOPLEFT", 12, -10)
    title:SetText("Huens Liste - Who")
    local close = CreateFrame("Button", nil, frame, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", 2, 2)

    local box = CreateFrame("EditBox", nil, frame, "InputBoxTemplate")
    box:SetSize(400, 20)
    box:SetPoint("TOPLEFT", 18, -32)
    box:SetAutoFocus(false)
    box:SetMaxLetters(120)
    frame.box = box

    local search = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
    search:SetSize(110, 22)
    search:SetPoint("LEFT", box, "RIGHT", 8, 0)
    search:SetText("Search")
    search:SetScript("OnClick", function() HL:WhoStep(box:GetText()) end)
    frame.search = search
    box:SetScript("OnEnterPressed", function(self) HL:WhoStep(self:GetText()) end)
    box:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)

    local help = frame:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    help:SetPoint("TOPLEFT", box, "BOTTOMLEFT", -4, -4)
    help:SetText('e.g.  c-"Rogue" z-"Blackrock Spire"   ·   g-"Guild Name" 55-60   ·   r-"Orc"')

    frame.headers = {}
    local x = 14
    for i, col in ipairs(COLS) do
        local h = CreateFrame("Button", nil, frame)
        h:SetSize(col.width, 16)
        h:SetPoint("TOPLEFT", x, -74)
        local fs = h:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        fs:SetPoint("LEFT", 2, 0)
        h:SetFontString(fs)
        h:SetScript("OnClick", function()
            if sortKey == col.key then sortDesc = not sortDesc else sortKey, sortDesc = col.key, col.key == "level" end
            refresh()
        end)
        frame.headers[i] = h
        x = x + col.width + 6
    end

    frame.rows = {}
    for i = 1, ROWS do
        local row = CreateFrame("Button", nil, frame)
        row:SetSize(540, ROW_H)
        row:SetPoint("TOPLEFT", 10, -92 - (i - 1) * ROW_H)
        row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        local hl = row:CreateTexture(nil, "HIGHLIGHT")
        hl:SetAllPoints()
        hl:SetColorTexture(1, 1, 1, 0.08)
        row.cells = {}
        local cx = 4
        for c, col in ipairs(COLS) do
            local fs = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            fs:SetPoint("LEFT", cx, 0)
            fs:SetWidth(col.width)
            fs:SetJustifyH("LEFT")
            if fs.SetWordWrap then fs:SetWordWrap(false) end
            row.cells[c] = fs
            cx = cx + col.width + 6
        end
        row:SetScript("OnClick", function(self, button)
            if not self.data then return end
            if button == "RightButton" then showMenu(self, self.data) else HL:PromptAdd(self.data.full, "kos") end
        end)
        row:SetScript("OnEnter", function(self)
            if not self.data then return end
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:AddLine(self.data.name)
            GameTooltip:AddLine(("%s %s %s"):format(tostring(self.data.level), self.data.race, self.data.class), 1, 1, 1)
            GameTooltip:AddLine("Click: add to the KOS List", 0.7, 0.7, 0.7)
            GameTooltip:AddLine("Right-click: Whisper, Invite, Swine List", 0.7, 0.7, 0.7)
            GameTooltip:Show()
        end)
        row:SetScript("OnLeave", function() GameTooltip:Hide() end)
        frame.rows[i] = row
    end
    frame:EnableMouseWheel(true)
    frame:SetScript("OnMouseWheel", function(_, delta)
        frame.offset = math.max(0, (frame.offset or 0) - delta * 3)
        refresh()
    end)

    frame.status = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    frame.status:SetPoint("BOTTOMLEFT", 14, 10)
    frame.status:SetWidth(530)
    frame.status:SetJustifyH("LEFT")

    frame:SetScript("OnShow", function() refresh(); updateStatus() end)
    -- lists changed (someone added): update the marks
    HL:OnChange(function() if frame:IsShown() then refresh() end end)
    frame:Hide()
end

-- /hl who [query]: opens the window; with a query the first search starts right away
-- (typing the command is a key press, which the game requires for /who)
function HL:OpenWho(query)
    if not frame then createWindow() end
    frame:Show()
    if query and query ~= "" then
        frame.box:SetText(query)
        self:WhoStep(query)
    else
        frame.box:SetFocus()
    end
end

-- for tests
HL._whoParse = parseQuery
