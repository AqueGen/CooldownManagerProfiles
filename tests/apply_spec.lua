package.path = "./tests/?.lua;" .. package.path
local env = require("env")
env.libs()
local Game, str = require("game"), env.encoding.blizzard

local HOLY, PROT = 21, 22
local NEW, OLD = 120200, 120107

local function layout(name, tag, order)
    return str({ 5, {}, { [tag] = { { order or { 1, 2 } } } }, { name } })
end
local function entry(name, tag, order)
    return { name = name, spec = "Holy", data = layout(name, tag, order), created = 1, modified = 1 }
end
local function mine()
    return str({ 5, { [HOLY] = 1, [PROT] = 2 }, { [HOLY] = { { { 7 } } }, [PROT] = { [2] = { { 8 } } } }, { "Mine", "Tank" } })
end
local function saved(...)
    return { globalProfiles = { set = { name = "Raid", layouts = { PALADIN = { ... } } } } }
end
local function names(ns)
    local out = {}
    for i, l in ipairs(ns.CurrentBlob().layouts) do out[i] = l.name end
    return table.concat(out, ",")
end

describe("loading in 12.2", function()
    it("adds one layout, makes it active and keeps the others", function()
        local game, ns = Game.start(NEW, mine(), saved(entry("Keys", HOLY)))
        local ok, message = ns.LoadLayout("set", "PALADIN", game.db.globalProfiles.set.layouts.PALADIN[1])
        assert.is_true(ok, message)
        assert.equal("Mine,Tank,Keys", names(ns))
        assert.equal("Keys", ns.CurrentLayout().name)
        assert.equal(0, game.reloads)
        assert.equal(0, #game.popups)
        assert.is_nil(game.db.characters["Tester-Realm"].activeGlobalProfile)
    end)

    it("replaces everything with a whole set and marks it as loaded", function()
        local game, ns = Game.start(NEW, mine(), saved(entry("Keys", HOLY), entry("Tank", PROT)))
        local lost, unsaved = ns.LayoutsLostBy("set")
        assert.same({ "Mine (not saved)" }, lost)
        assert.is_true(unsaved)
        assert.is_true((ns.SaveCurrentLayout(ns.CreateGlobalProfile("Backup"), "Other name")))
        lost, unsaved = ns.LayoutsLostBy("set")
        assert.same({ "Mine (saved in Backup)" }, lost)
        assert.is_false(unsaved)
        game.db.globalProfiles.b = { name = "B", layouts = { PALADIN = { entry("Mine", HOLY) } } }
        for uuid, set in pairs(game.db.globalProfiles) do if set.name == "Backup" then game.db.globalProfiles[uuid] = nil end end
        assert.same({ "Mine (changed after you saved it)" }, (ns.LayoutsLostBy("set")))
        assert.is_true(ns.LoadGlobalProfile("set"))
        assert.equal("Keys,Tank", names(ns))
        local char = game.db.characters["Tester-Realm"]
        assert.equal("set", char.activeGlobalProfile)
        assert.is_string(char.autoSyncApplied.set)
    end)

    it("works on a new character without data", function()
        local _, ns = Game.start(NEW, "", saved(entry("Keys", HOLY)))
        assert.is_true(ns.LoadGlobalProfile("set"))
        assert.equal("Keys", names(ns))
        assert.is_true(ns.Undo())
        assert.equal("", names(ns))
    end)

    it("does not write when the layouts are the same", function()
        local game, ns = Game.start(NEW, layout("Keys", HOLY), saved(entry("Keys", HOLY)))
        ns.LoadGlobalProfile("set")
        local writes = game.writes
        local ok, message = ns.LoadGlobalProfile("set")
        assert.is_true(ok)
        assert.matches("already", message)
        assert.equal(writes, game.writes)
    end)

    it("refuses while Blizzard's window is open with changes, and only then", function()
        local game, ns = Game.start(NEW, mine(), saved(entry("Keys", HOLY)))
        game.pending, game.shown = true, true
        assert.is_false((ns.LoadGlobalProfile("set")))
        assert.equal(0, game.writes)
        game.shown = false
        assert.is_true((ns.LoadGlobalProfile("set")))
    end)

    it("refuses a set of more than five layouts", function()
        local many = {}
        for i = 1, 6 do many[i] = entry("L" .. i, HOLY) end
        local game, ns = Game.start(NEW, mine(), saved(unpack(many)))
        local ok, message = ns.LoadGlobalProfile("set")
        assert.is_false(ok)
        assert.matches("6", message)
        assert.equal(0, game.writes)
    end)

    it("waits for the end of combat and then works from the data of that moment", function()
        local game, ns = Game.start(NEW, mine(), saved(entry("Keys", HOLY)))
        game.combat = true
        assert.is_false((ns.LoadLayout("set", "PALADIN", game.db.globalProfiles.set.layouts.PALADIN[1])))
        assert.equal(0, game.writes)
        game.change(layout("Later", PROT))
        game.combat = false
        game.fire("PLAYER_REGEN_ENABLED")
        assert.equal("Later,Keys", names(ns))
        game.fire("PLAYER_REGEN_ENABLED")
        assert.equal(1, game.writes)
    end)

    it("says so when the source was deleted during the fight", function()
        local game, ns = Game.start(NEW, mine(), saved(entry("Keys", HOLY)))
        game.combat = true
        ns.LoadLayout("set", "PALADIN", game.db.globalProfiles.set.layouts.PALADIN[1])
        ns.DeleteGlobalProfile("set")
        game.combat = false
        game.fire("PLAYER_REGEN_ENABLED")
        assert.equal(0, game.writes)
        assert.matches("deleted", game.printed[#game.printed])
    end)

    it("reports a failed load, keeps the bookkeeping and offers undo", function()
        local game, ns = Game.start(NEW, mine(), saved(entry("Keys", HOLY)))
        game.breakLoad = true
        local ok, message = ns.LoadGlobalProfile("set")
        assert.is_false(ok)
        assert.is_string(message)
        assert.is_nil(game.db.characters["Tester-Realm"].activeGlobalProfile)
        assert.equal(1, game.writes)
        game.breakLoad = false
        assert.is_true(ns.Undo())
        assert.equal("Mine,Tank", names(ns))
    end)
end)

describe("undo", function()
    it("brings back the layouts and the bookkeeping once", function()
        local game, ns = Game.start(NEW, mine(), saved(entry("Keys", HOLY)))
        ns.LoadGlobalProfile("set")
        assert.equal("Raid", ns.CanUndo())
        assert.is_true(ns.Undo())
        assert.equal(mine(), game.stored)
        assert.is_nil(game.db.characters["Tester-Realm"].activeGlobalProfile)
        assert.is_nil(ns.CanUndo())
        assert.is_false((ns.Undo()))
    end)

    it("is gone after the player changed something", function()
        local game, ns = Game.start(NEW, mine(), saved(entry("Keys", HOLY)))
        ns.LoadGlobalProfile("set")
        game.change(layout("Other", HOLY))
        assert.is_nil(ns.CanUndo())
    end)

    it("does not run in combat and stays available", function()
        local game, ns = Game.start(NEW, mine(), saved(entry("Keys", HOLY)))
        ns.LoadGlobalProfile("set")
        game.combat = true
        assert.is_false((ns.Undo()))
        game.combat = false
        assert.is_true((ns.Undo()))
    end)
end)

describe("loading before 12.2", function()
    it("writes nothing until the player accepts the reload", function()
        local game, ns = Game.start(OLD, mine(), saved(entry("Keys", HOLY)))
        ns.LoadGlobalProfile("set")
        assert.equal(0, game.writes)
        assert.equal("CMP_RELOAD", game.popups[1].which)
        game.accept()
        assert.equal(1, game.writes)
        assert.equal(1, game.reloads)
        assert.equal("Keys", names(ns))
        assert.equal("set", game.db.characters["Tester-Realm"].activeGlobalProfile)
    end)

    it("asks again after a fight", function()
        local game, ns = Game.start(OLD, mine(), saved(entry("Keys", HOLY)))
        ns.LoadGlobalProfile("set")
        game.combat = true
        game.accept()
        assert.equal(0, game.reloads)
        game.combat = false
        game.fire("PLAYER_REGEN_ENABLED")
        assert.equal(0, game.reloads)
        assert.equal(1, #game.popups)
    end)
end)

describe("copies of a character", function()
    local function copies()
        return {
            profiles = { ["Tester-Realm"] = { Default = { data = mine() }, Raid = { data = layout("Raid", HOLY) } } },
            activeProfile = { ["Tester-Realm"] = "Default" },
        }
    end

    it("load whole, and the outgoing copy keeps its own layouts", function()
        local game, ns = Game.start(NEW, mine(), copies())
        assert.is_true((ns.LoadProfile("Raid")))
        assert.equal("Raid", names(ns))
        local own = game.db.profiles["Tester-Realm"]
        assert.equal(mine(), own.Default.data)
        assert.equal("Raid", game.db.activeProfile["Tester-Realm"])
        assert.is_true(ns.Undo())
        assert.equal("Default", game.db.activeProfile["Tester-Realm"])
        assert.equal(mine(), own.Default.data)
        assert.equal(1, #ns.Blob.Read(own.Raid.data).layouts)
    end)

    it("are not overwritten by layouts that failed the check", function()
        local game, ns = Game.start(NEW, mine(), copies())
        game.breakLoad = true
        assert.is_false((ns.LoadProfile("Raid")))
        ns.SyncFromBlizzard(true)
        local own = game.db.profiles["Tester-Realm"]
        assert.equal(mine(), own.Default.data)
        assert.equal("Raid", game.db.activeProfile["Tester-Realm"])
    end)

    it("cannot be undone into a copy that was deleted", function()
        local game, ns = Game.start(NEW, mine(), copies())
        ns.LoadProfile("Raid")
        assert.is_true(ns.DeleteProfile("Default"))
        assert.is_false((ns.Undo()))
        assert.equal("Raid", game.db.activeProfile["Tester-Realm"])
    end)

    it("come back when the active one is missing in the saved data", function()
        local data = copies()
        data.activeProfile["Tester-Realm"] = "Gone"
        local game = Game.start(NEW, mine(), data)
        assert.equal(mine(), game.db.profiles["Tester-Realm"].Gone.data)
        assert.equal(layout("Raid", HOLY), game.db.profiles["Tester-Realm"].Raid.data)
    end)

    it("refuse data of another class", function()
        local data = copies()
        data.profiles["Tester-Realm"].Raid.data = layout("Shadow", 53)
        local game, ns = Game.start(NEW, mine(), data)
        assert.is_false((ns.LoadProfile("Raid")))
        assert.equal(0, game.writes)
    end)

    it("come before a set with the same name in /cm load", function()
        local data = copies()
        data.globalProfiles = { set = { name = "Raid", layouts = { PALADIN = { entry("Keys", HOLY) } } }, other = { name = "Alt", layouts = { PALADIN = { entry("Alt", HOLY) } } } }
        local game, ns = Game.start(NEW, mine(), data)
        game.slash("load Raid")
        assert.equal("Raid", names(ns))
        game.slash("load Alt")
        assert.equal("Alt", names(ns))
        game.slash("load Nothing")
        assert.matches("no copy or set", game.printed[#game.printed])
    end)

    it("are written by /cm save", function()
        local game = Game.start(NEW, mine(), {})
        game.slash("save My copy")
        assert.equal(mine(), game.db.profiles["Tester-Realm"]["My copy"].data)
        assert.equal("My copy", game.db.activeProfile["Tester-Realm"])
    end)
end)

describe("the layout in use", function()
    it("is the one the game took when the string names none", function()
        local both = str({ 5, {}, { [HOLY] = { [4] = { { 1 } }, [5] = { { 2 } } } }, { [4] = "First", [5] = "Second" } })
        local game, ns = Game.start(NEW, mine(), { profiles = { ["Tester-Realm"] = { Default = { data = mine() }, Raid = { data = both } } }, activeProfile = { ["Tester-Realm"] = "Default" } })
        game.pick = 5
        assert.is_true((ns.LoadProfile("Raid")))
        assert.equal("Second", ns.CurrentLayout().name)
    end)
end)

describe("old name overrides", function()
    it("never beat a name the game has", function()
        local data = saved(entry("Keys", HOLY))
        data.layoutNameOverrides = { ["Tester-Realm"] = { [1] = "Keys" } }
        local game, ns = Game.start(NEW, mine(), data)
        ns.LoadLayout("set", "PALADIN", game.db.globalProfiles.set.layouts.PALADIN[1])
        assert.equal("Mine,Tank,Keys", names(ns))
    end)

    it("name a layout without a name, go into the string on a load and are cleared", function()
        local data = saved(entry("Keys", HOLY))
        data.layoutNameOverrides = { ["Tester-Realm"] = { [1] = "Renamed" } }
        local game, ns = Game.start(NEW, str({ 5, { [HOLY] = 1 }, { [HOLY] = { { { 7 } } }, [PROT] = { [2] = { { 8 } } } }, { [2] = "Tank" } }), data)
        assert.equal("Renamed,Tank", names(ns))
        ns.LoadLayout("set", "PALADIN", game.db.globalProfiles.set.layouts.PALADIN[1])
        assert.equal("Renamed,Tank,Keys", names(ns))
        assert.same({}, game.db.layoutNameOverrides["Tester-Realm"])
    end)
end)
