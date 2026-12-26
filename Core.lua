-- Copyright (c) 2026 AqueGen. All rights reserved. See LICENSE.
local addonName, ns = ...

ns.PREFIX_COLOR = "|cFF00CCFF"
ns.DB_VERSION = 4
ns.HOT_LOAD = select(4, GetBuildInfo()) >= 120200

-- State
ns.db = nil
ns.charKey = nil
ns.dataLoaded = false
ns.layoutManager = nil
ns.autoSyncCheckedThisSession = false

-- Libraries
ns.LibDeflate = LibStub:GetLibrary("LibDeflate")

---------------------------------------------------------------------------
-- Helpers
---------------------------------------------------------------------------

function ns.Print(msg)
    print(ns.PREFIX_COLOR .. "[CM]|r " .. tostring(msg))
end

function ns.GetCharKey()
    if ns.charKey then return ns.charKey end
    local name, realm = UnitFullName("player")
    if not name or name == "" then return nil end
    realm = realm or GetNormalizedRealmName()
    -- The realm is not available yet early in the login sequence (ADDON_LOADED).
    -- Caching a realm-less "Name-" key then would collide same-name characters
    -- across realms, so wait until a full key can be built.
    if not realm or realm == "" then return nil end
    ns.charKey = name .. "-" .. realm
    return ns.charKey
end

function ns.GetClassID()
    local _, _, id = UnitClass("player")
    return id or 0
end

function ns.GetClassToken()
    local _, token = UnitClass("player")
    return token or "UNKNOWN"
end

-- Simple UUID generator (hex string, unique enough for addon use)
local uuidCounter = 0
function ns.GenerateUUID()
    uuidCounter = uuidCounter + 1
    return string.format("%x%x%x", time(), math.random(0, 0xFFFF), uuidCounter)
end

function ns.Shorten(text, bytes)
    if #text <= bytes then return text end
    while bytes > 0 and text:byte(bytes + 1) >= 128 and text:byte(bytes + 1) < 192 do bytes = bytes - 1 end
    return text:sub(1, bytes)
end

-- Canonical class tokens for display and lookup
ns.CLASS_TOKENS = {
    "WARRIOR", "PALADIN", "HUNTER", "ROGUE", "PRIEST",
    "DEATHKNIGHT", "SHAMAN", "MAGE", "WARLOCK", "MONK",
    "DRUID", "DEMONHUNTER", "EVOKER",
}

ns.CLASS_TOKEN_SET = {}
for _, t in ipairs(ns.CLASS_TOKENS) do
    ns.CLASS_TOKEN_SET[t] = true
end

function ns.EnsureCDMLoaded()
    if CooldownViewerSettings then return true end
    if C_AddOns and C_AddOns.LoadAddOn then
        pcall(C_AddOns.LoadAddOn, "Blizzard_CooldownViewer")
    end
    return CooldownViewerSettings ~= nil
end

function ns.GetLayoutManager()
    if ns.layoutManager then return ns.layoutManager end
    ns.EnsureCDMLoaded()
    if CooldownViewerSettings and CooldownViewerSettings.GetLayoutManager then
        local ok, lm = pcall(CooldownViewerSettings.GetLayoutManager, CooldownViewerSettings)
        if ok and lm then
            ns.layoutManager = lm
        end
    end
    return ns.layoutManager
end

---------------------------------------------------------------------------
-- Database
---------------------------------------------------------------------------

--[[
CooldownManagerProfilesDB = {
    version = 4,

    -- v4: Global Template Library (account-wide, individual layouts)
    templateLibrary = {
        [uuid] = { name = "M+ Burst", class = "MAGE", spec = "Arcane",
                    data = "1|...", created = N, modified = N },
    },

    -- v4: Global Profiles (account-wide, layouts organized by class)
    globalProfiles = {
        [uuid] = {
            name = "My Main Setup", description = "", created = N, modified = N,
            layouts = {
                ["MAGE"] = {
                    { name = "M+ Burst", spec = "Arcane", sourceTemplate = uuid,
                      data = "1|...", created = N, modified = N },
                },
            },
        },
    },

    -- Account-wide auto-sync profile (UUID or nil)
    autoSyncProfile = uuid,

    -- v4: Per-character state for global profiles
    characters = {
        ["Char-Realm"] = {
            activeGlobalProfile = uuid,
        },
    },

    -- Per-character profiles (full Blizzard CDM blobs)
    profiles = {
        ["Char-Realm"] = {
            ["Luxthos"]  = { data = "1|...", created = N, modified = N },
        }
    },
    activeProfile = { ["Char-Realm"] = "Luxthos" },

    settings = {},
}
]]

function ns.InitDB()
    -- Migrate from old CooldownMasterDB if it has data
    if CooldownMasterDB and next(CooldownMasterDB) then
        if not CooldownManagerProfilesDB or not next(CooldownManagerProfilesDB) then
            CooldownManagerProfilesDB = CooldownMasterDB
        end
        CooldownMasterDB = nil
    end

    if not CooldownManagerProfilesDB then CooldownManagerProfilesDB = {} end
    local db = CooldownManagerProfilesDB

    db.version = ns.DB_VERSION

    -- Ensure all tables exist
    if not db.profiles then db.profiles = {} end
    if not db.activeProfile then db.activeProfile = {} end
    if not db.layoutNameOverrides then db.layoutNameOverrides = {} end
    if not db.templateLibrary then db.templateLibrary = {} end
    if not db.globalProfiles then db.globalProfiles = {} end
    if not db.characters then db.characters = {} end
    if not db.settings then db.settings = {} end
    if db.settings.showMinimap == nil then db.settings.showMinimap = true end
    if db.settings.verboseChat == nil then db.settings.verboseChat = true end
    if not db.settings.minimapPos then db.settings.minimapPos = {} end

    ns.db = db
end

function ns.EnsureCharTables(charKey)
    charKey = charKey or ns.charKey
    if not charKey then return end
    -- Older versions could save data under a realm-less "Name-" key (realm was
    -- nil at ADDON_LOADED). Move it under the full key; if the full key already
    -- has data, the realm-less leftovers are dropped.
    local legacyKey = (charKey:match("^([^%-]+)") or "") .. "-"
    if legacyKey ~= "-" and legacyKey ~= charKey then
        for _, t in ipairs({ ns.db.profiles, ns.db.layoutNameOverrides, ns.db.characters, ns.db.activeProfile }) do
            if t[legacyKey] ~= nil then
                -- An empty placeholder table under the full key (created by an
                -- earlier EnsureCharTables call) is not data - migrate over it.
                local dst = t[charKey]
                if dst == nil or (type(dst) == "table" and next(dst) == nil) then
                    t[charKey] = t[legacyKey]
                end
                t[legacyKey] = nil
            end
        end
    end
    if not ns.db.profiles[charKey] then ns.db.profiles[charKey] = {} end
    if not ns.db.layoutNameOverrides[charKey] then ns.db.layoutNameOverrides[charKey] = {} end
    if not ns.db.characters[charKey] then ns.db.characters[charKey] = {} end
end

---------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------

local ef = CreateFrame("Frame")
ef:RegisterEvent("ADDON_LOADED")
ef:RegisterEvent("PLAYER_ENTERING_WORLD")
ef:RegisterEvent("PLAYER_REGEN_ENABLED")

ef:SetScript("OnEvent", function(self, event, ...)
    if event == "ADDON_LOADED" then
        if ... == addonName then
            ns.InitDB()
            ns.charKey = ns.GetCharKey()
            if ns.charKey then ns.EnsureCharTables() end
            if C_CooldownViewer then
                self:RegisterEvent("COOLDOWN_VIEWER_DATA_LOADED")
            end
            -- Init minimap icon & settings panel
            if ns.InitMinimapIcon then ns.InitMinimapIcon() end
            if ns.RegisterSettings then ns.RegisterSettings() end
            self:UnregisterEvent("ADDON_LOADED")
        end

    elseif event == "PLAYER_ENTERING_WORLD" then
        local isInitialLogin = ...
        if not ns.charKey then
            ns.charKey = ns.GetCharKey()
            if ns.charKey then
                ns.EnsureCharTables()
                -- CDM data can load while the char key is still unknown; OnDataReady
                -- bailed out then, so run it now that the key exists.
                if ns.dataLoaded and not ns.dataReadyDone then ns.OnDataReady() end
            end
        end
        if C_CooldownViewer and not ns.dataLoaded then
            C_Timer.After(3, function()
                if not ns.dataLoaded then
                    if C_CooldownViewer.IsCooldownViewerAvailable() then
                        ns.dataLoaded = true
                        ns.GetLayoutManager()
                        ns.OnDataReady()
                    end
                end
            end)
        end
        -- If CDM data loaded before PEW, CheckAutoSync was skipped (no character key yet)
        if isInitialLogin and ns.dataLoaded and ns.CheckAutoSync then
            ns.CheckAutoSync()
        end

    elseif event == "COOLDOWN_VIEWER_DATA_LOADED" then
        ns.dataLoaded = true
        ns.GetLayoutManager()
        ns.OnDataReady()
        -- Subscribe to CDM changes for reactive UI updates
        if EventRegistry then
            EventRegistry:RegisterCallback("CooldownViewerSettings.OnDataChanged", function()
                if ns.AutoSaveActiveProfile then ns.AutoSaveActiveProfile() end
                if ns.RefreshUI then ns.RefreshUI() end
            end, ns)
        end

    elseif event == "PLAYER_REGEN_ENABLED" then
        ns.RunPendingApply()
    end
end)

function ns.OnDataReady()
    if not ns.charKey then return end
    ns.dataReadyDone = true
    ns.EnsureCharTables()

    -- Auto-create "Default" profile from current state if no profiles exist
    local hasAny = false
    for _ in pairs(ns.db.profiles[ns.charKey]) do hasAny = true; break end

    if not hasAny then
        local data = C_CooldownViewer.GetLayoutData()
        if data and data ~= "" then
            ns.db.profiles[ns.charKey]["Default"] = {
                data = data, created = time(), modified = time(),
                layoutInfo = ns.CaptureLayoutMeta and ns.CaptureLayoutMeta() or nil,
            }
            ns.db.activeProfile[ns.charKey] = "Default"
            ns.Print("Created 'Default' profile from current state.")
        end
    else
        -- Auto-sync: pull current Blizzard data into active profile (silent)
        if ns.SyncFromBlizzard then
            ns.SyncFromBlizzard(true)
        end
    end

    if ns.RefreshUI then ns.RefreshUI() end

    -- Auto-sync check (fires once on initial login)
    if ns.CheckAutoSync then ns.CheckAutoSync() end
end

---------------------------------------------------------------------------
-- Slash Commands
---------------------------------------------------------------------------

SLASH_COOLDOWNMANAGERPROFILES1 = "/cm"
SLASH_COOLDOWNMANAGERPROFILES2 = "/cmp"

local HELP = {
    "/cm - open the window",
    "/cm save <name> - copy all layouts of this character under a name",
    "/cm load <name> - load such a copy, or a set with this name (replaces the layouts of this character)",
    "/cm list - list copies, sets and the layouts in the game",
    "/cm import, /cm export - open the Share page",
    "/cm settings - open the Settings page",
}

local function loadByName(name)
    if ns.charKey and ns.db.profiles[ns.charKey] and ns.db.profiles[ns.charKey][name] then return ns.LoadProfile(name) end
    for _, set in ipairs(ns.GetGlobalProfileList()) do
        if set.name == name then return ns.LoadGlobalProfile(set.uuid) end
    end
    return false, ("There is no copy or set named \"%s\"."):format(name)
end

SlashCmdList["COOLDOWNMANAGERPROFILES"] = function(msg)
    local cmd, arg = (msg or ""):match("^(%S+)%s*(.-)%s*$")
    cmd = cmd and cmd:lower()

    if not cmd then
        ns.ToggleUI()
    elseif (cmd == "save" or cmd == "load") and arg == "" then
        ns.Print("Usage: /cm " .. cmd .. " <name>")
    elseif cmd == "save" then
        local ok, reason = ns.SaveProfile(arg, true)
        ns.Print(ok and "Saved: " .. arg or reason)
    elseif cmd == "load" then
        local _, message = loadByName(arg)
        if message then ns.Print(message) end
    elseif cmd == "list" then
        ns.PrintAll()
    elseif cmd == "import" or cmd == "export" then
        ns.ShowPage("share")
    elseif cmd == "settings" or cmd == "config" or cmd == "options" then
        ns.ShowPage("settings")
    elseif cmd == "debug" or cmd == "dbg" then
        if arg == "sync" then ns.SimulateAutoSyncCheck()
        elseif arg == "reset" then ns.ResetAppliedHashes()
        else ns.PrintAutoSyncDebug() end
    else
        if cmd ~= "help" then ns.Print("Unknown command.") end
        for _, line in ipairs(HELP) do print("  " .. line) end
    end
end
