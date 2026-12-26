-- A small Cooldown Manager: a stored string, a manager in memory, and the reload of 12.2.
local env = require("env")
local M = {}

local CLASSES = { [2] = { "Paladin", "PALADIN" }, [5] = { "Priest", "PRIEST" }, [8] = { "Mage", "MAGE" } }
local SPECS = { [2] = { "Holy", "Protection", "Retribution" }, [5] = { "Discipline", "Holy", "Shadow" }, [8] = { "Arcane", "Fire", "Frost" } }

local function deepCopy(t)
    if type(t) ~= "table" then return t end
    local out = {}
    for k, v in pairs(t) do out[k] = deepCopy(v) end
    return out
end

function M.start(build, stored, saved)
    local game = { stored = stored or "", writes = 0, reloads = 0, popups = {}, combat = false, spec = 1, shown = false, pending = false, printed = {} }
    local lm = {}
    local ns, onEvent, onChanged

    local function reload()
        local blob = ns.Blob.Read(game.stored)
        game.layouts, game.active = {}, nil
        lm.layouts = game.layouts
        for _, layout in ipairs(blob.layouts) do game.layouts[layout.id] = layout end
        local best = ns.Blob.ActiveFor(blob, 20 + game.spec)
        game.active = game.pick or best and best.id
        if game.breakLoad then game.layouts[next(game.layouts)] = nil end
        if onChanged then onChanged() end
    end
    function lm:IsLoaded() error("stores a field, taints") end
    function lm:EnumerateLayouts() return pairs(game.layouts) end
    function lm:GetActiveLayoutID() return game.active end
    function lm:HasPendingChanges() return game.pending end

    local libDeflate = env.libs()
    local G = {
        GetBuildInfo = function() return "x", "1", "d", build end,
        UnitFullName = function() return "Tester", "Realm" end,
        UnitClass = function() return "Paladin", "PALADIN", 2 end,
        GetClassInfo = function(id) if CLASSES[id] then return CLASSES[id][1], CLASSES[id][2] end end,
        GetSpecializationInfoForClassID = function(id, spec) return 1, SPECS[id] and SPECS[id][spec] end,
        C_SpecializationInfo = { GetSpecialization = function() return game.spec end },
        InCombatLockdown = function() return game.combat end,
        ReloadUI = function() game.reloads = game.reloads + 1 end,
        time = os.time, CopyTable = deepCopy, CANCEL = "Cancel",
        StaticPopupDialogs = {}, SlashCmdList = {},
        StaticPopup_Show = function(which, arg, _, data) game.popups[#game.popups + 1] = { which = which, arg = arg, data = data } end,
        CooldownViewerSettings = { GetLayoutManager = function() return lm end, IsShown = function() return game.shown end },
        CreateFrame = function() return { RegisterEvent = function() end, UnregisterEvent = function() end, SetScript = function(_, _, f) onEvent = f end } end,
        C_Timer = { After = function() end },
        EventRegistry = { RegisterCallback = function(_, _, f) onChanged = f end },
        C_CooldownViewer = {
            IsCooldownViewerAvailable = function() return true end,
            GetLayoutData = function() return game.stored end,
            SetLayoutData = function(data, autoReload)
                game.writes, game.stored = game.writes + 1, data
                if autoReload and build >= 120200 then reload() end
            end,
        },
        CooldownManagerProfilesDB = saved or {},
        CooldownMasterDB = false,
        print = function(line) game.printed[#game.printed + 1] = tostring(line) end,
    }
    G._G = G
    setmetatable(G, { __index = _G })

    ns = { LibDeflate = libDeflate }
    for _, file in ipairs({ "Core.lua", "Blob.lua", "Presets.lua", "ProfileStore.lua", "Apply.lua", "Serialization.lua" }) do
        local chunk = assert(loadfile(file))
        setfenv(chunk, G)
        chunk("CooldownManagerProfiles", ns)
    end
    game.ns, game.db = ns, nil
    onEvent({ RegisterEvent = function() end, UnregisterEvent = function() end }, "ADDON_LOADED", "CooldownManagerProfiles")
    reload()
    function game.login()
        onEvent(nil, "COOLDOWN_VIEWER_DATA_LOADED")
    end
    function game.fire(event, ...) onEvent(nil, event, ...) end
    function game.change(data)
        game.stored = data
        reload()
    end
    function game.accept()
        local popup = table.remove(game.popups)
        G.StaticPopupDialogs[popup.which].OnAccept(nil, popup.data)
        return popup
    end
    function game.slash(text) G.SlashCmdList.COOLDOWNMANAGERPROFILES(text) end
    game.login()
    game.db = ns.db
    return game, ns
end

return M
