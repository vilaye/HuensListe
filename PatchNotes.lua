-- Huens Liste: patch notes shown in the "Patch Notes" tab.
-- Newest version first. Keep each bullet short; CHANGELOG.md has the details.
local _, HL = ...

HL.PATCH_NOTES = {
    { version = "1.19.0", notes = {
        "/hl who: a /who window without the 50-player limit, with KOS and Swine players marked",
        "/hl who: when everyone is the same level (e.g. 60), it splits by class and race to get past 50",
        "/hl who: right-click a player for Whisper, Invite, KOS List and Swine List",
        "/hl who: a check mark shows who you already whispered this session",
    } },
    { version = "1.18.0", notes = {
        "Profession cooldowns: a window with all your characters and what's on cooldown (QoL tab > All chars, or /hl cd)",
        "The ready pop-up also tells you when a cooldown of another character is ready (\"Mooncloth is ready on Vila Ye\")",
    } },
    { version = "1.17.0", notes = {
        "Profession cooldowns: pop-up when Mooncloth, a transmute, the Salt Shaker or another craft cooldown is ready (Quality of Life, off by default)",
        "/hl cd lists the profession cooldowns of all your characters",
    } },
    { version = "1.16.0", notes = {
        "Quality of Life settings are now per character (lists, sync and the Options tab stay shared)",
    } },
    { version = "1.15.0", notes = {
        "Dungeon boss loot reminder: \"LOOT THE TARNISHED REAL\" in the middle of the screen for 10 seconds (Quality of Life, off by default)",
    } },
    { version = "1.14.0", notes = {
        "Well Fed reminder is clickable: choose your buff food from your bags, then click the reminder to eat it (out of combat)",
    } },
    { version = "1.13.0", notes = {
        "Reminders: new \"Icon\" checkbox per reminder shows only the icon instead of the full text",
    } },
    { version = "1.12.0", notes = {
        "Riding trinket: equips the Carrot on a Stick (or a trinket you choose) while mounted and swaps back on dismount (Quality of Life, off by default)",
    } },
    { version = "1.11.1", notes = {
        "List messages in chat: \"added\" is green and \"removed\" is red",
        "Chosen-buff reminder: options \"Only show in combat\" and \"Hide in main cities\" (under Set up buffs)",
    } },
    { version = "1.11.0", notes = {
        "Friends on the world map: share your location and see friends who share theirs (Quality of Life, both off by default)",
        "/hl where lists where your friends are",
        "Chosen-buff reminder is clickable: click the text to cast the missing buff (out of combat)",
    } },
    { version = "1.10.0", notes = {
        "Weapon imbue reminder: choose a poison or imbue per hand, then click the reminder text to apply it (out of combat)",
    } },
    { version = "1.9.0", notes = {
        "Weapon imbue reminder: Windfury Weapon, poisons, stones and oils (Quality of Life, off by default)",
    } },
    { version = "1.8.0", notes = {
        "Own buff reminders: choose any buffs (e.g. Find Minerals) and get a reminder when one is missing (Quality of Life, off by default)",
    } },
    { version = "1.7.1", notes = {
        "Campfire reminder: the Boosted Rest debuff (extra experience) counts too",
    } },
    { version = "1.7.0", notes = {
        "New Log tab: recent kills, deaths and sightings (/hl log)",
        "Sync only with guild members by default (Users tab, /hl trust)",
        "Search and sortable columns in the KOS and Swine lists",
        "Class and level of listed players",
        "Deaths to KOS players are counted (K / D column)",
        "Quiet zones for battlegrounds and cities (Quality of Life, off by default)",
        "Bounties on KOS players (right-click a row, /hl bounty)",
        "Log: zone view shows where KOS players are active",
        "Users tab: kills this week, and kill streak announcements",
        "After a gank: offer to add your killer (Quality of Life, off by default)",
        "New Options tab: all settings with checkboxes and sliders (/hl options)",
        "High priority KOS players: own alert, bigger skull, top of the list (Shift-click a row)",
        "Revenge: a KOS player who kills you is your revenge target for 10 minutes",
        "Zone warning when you enter a zone with recent KOS activity",
        "Campfire buff reminder, like the Well Fed one (Quality of Life, off by default)",
        "Fixed: the KOS target key binding works without creating the macro first",
        "Fixed: a friend with your first name could be mistaken for you",
    } },
    { version = "1.6.3", notes = {
        "Swine List only alerts when they join your group or whisper you, not when they're nearby",
        "Fixed: KOS targeting now uses a real macro \"KOS Target\" (/hl macro)",
    } },
    { version = "1.6.2", notes = {
        "Fixed: the KOS target button/macro now actually targets",
    } },
    { version = "1.6.1", notes = {
        "Fixed: the X button didn't close the window in combat",
        "Fixed: KOS kills are now counted (Forever's honor messages have no name)",
        "Target nearby KOS: key binding, /hl macro or on-screen button",
    } },
    { version = "1.6.0", notes = {
        "KOS kill counter: kills on KOS players are counted and shared",
        "Users tab shows everyone's KOS kills",
        "Edit notes: click a row, right-click menu or /hl note",
        "New Patch Notes tab (/hl notes)",
        "Fixed: you showed up twice in the Users tab",
        "Names shown as \"First Last\" everywhere",
    } },
    { version = "1.5.1", notes = {
        "Names work with a space or a dash (\"Vila Yeezy\")",
        "Quality of Life options are off until you turn them on",
    } },
    { version = "1.5.0", notes = {
        "New Swine List for toxic players of your own faction",
        "KOS List is for the enemy faction only",
        "Move players between the two lists",
    } },
    { version = "1.4.0", notes = {
        "Users tab: who has the addon, their version and who's online",
    } },
    { version = "1.3.0", notes = {
        "Quality of Life tab with a movable Well Fed reminder",
        "Popup when a friend has a newer version",
    } },
    { version = "1.2.0", notes = {
        "Support for Forever's two-part names",
        "Fixed syncing of names",
    } },
    { version = "1.1.0", notes = {
        "Minimap button",
    } },
    { version = "1.0.0", notes = {
        "Shared KOS list with nameplate skull, alerts and sync",
    } },
}

function HL:PatchNotesText()
    local installed = HL.VersionNumber(HL.VERSION)
    local lines = {}
    for _, entry in ipairs(HL.PATCH_NOTES) do
        local v = HL.VersionNumber(entry.version)
        local tag = ""
        if v == installed then
            tag = "  |cff40ff40(installed)|r"
        elseif v > installed then
            tag = "  |cff888888(coming next)|r"
        end
        lines[#lines + 1] = "|cffffd100Version " .. entry.version .. "|r" .. tag
        for _, note in ipairs(entry.notes) do
            lines[#lines + 1] = "  •  " .. note
        end
        lines[#lines + 1] = " "
    end
    return table.concat(lines, "\n")
end

-- After an update: point to the patch notes once
HL:On("PLAYER_LOGIN", function()
    local last = HL.db.lastVersion
    if last and HL.VersionNumber(HL.VERSION) > HL.VersionNumber(last) then
        C_Timer.After(5, function()
            HL:Print("Updated to " .. HL.VERSION .. " – see what's new with |cffffff00/hl notes|r")
        end)
    end
    HL.db.lastVersion = HL.VERSION
end)
