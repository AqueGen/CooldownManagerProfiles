package.path = "./tests/?.lua;" .. package.path
local env = require("env")
env.libs()
local Game, str = require("game"), env.encoding.blizzard

local HOLY, PROT = 21, 22

local function layout(name, tag, order)
    return str({ 5, {}, { [tag] = { { order or { 1, 2 } } } }, { name } })
end
local function entry(name, tag, order)
    return { name = name, spec = "Holy", data = layout(name, tag, order), created = 1, modified = 1 }
end
local function two()
    return str({ 5, { [HOLY] = 1 }, { [HOLY] = { { { 7 } } }, [PROT] = { [2] = { { 8 } } } }, { "Mine", "Tank" } })
end

describe("saving", function()
    it("puts the layout in use into a set, and replaces it there next time", function()
        local game, ns = Game.start(120200, two(), {})
        local uuid = ns.CreateGlobalProfile("My layouts")
        assert.is_true((ns.SaveCurrentLayout(uuid, "Raid")))
        game.change(layout("Mine", HOLY, { 5 }))
        assert.is_true((ns.SaveCurrentLayout(uuid, "Raid")))
        local entries = game.db.globalProfiles[uuid].layouts.PALADIN
        assert.equal(1, #entries)
        assert.equal("Holy", entries[1].spec)
        local saved = ns.Blob.Read(entries[1].data)
        assert.equal("Raid", saved.layouts[1].name)
        assert.same({ 5 }, saved.layouts[1].body[1])
        assert.same({}, saved.active)
    end)

    it("says that there is nothing to save on the default layout", function()
        local _, ns = Game.start(120200, "", {})
        local ok, message = ns.SaveCurrentLayout(ns.CreateGlobalProfile("Set"), "Raid")
        assert.is_false(ok)
        assert.matches("default layout", message)
    end)

    it("takes all layouts of the character for this class only", function()
        local game, ns = Game.start(120200, two(), { globalProfiles = { set = { name = "Set", layouts = { MAGE = { entry("Fire", 82) }, PALADIN = { entry("Old", HOLY) } } } } })
        assert.is_true((ns.SyncBlizzardToGlobalProfile("set")))
        local layouts = game.db.globalProfiles.set.layouts
        assert.equal(1, #layouts.MAGE)
        assert.same({ "Mine", "Tank" }, { layouts.PALADIN[1].name, layouts.PALADIN[2].name })
        assert.equal("Protection", layouts.PALADIN[2].spec)
    end)
end)

describe("templates of older versions", function()
    it("stay where they are and take their class from the layout", function()
        local library = {
            a = { name = "Fire", class = "UNKNOWN", spec = "Fire", data = layout("Fire", 82) },
            b = { name = "Broken", class = "MAGE", data = "junk" },
        }
        local game, ns = Game.start(120200, two(), { templateLibrary = library })
        local list = ns.GetTemplateList()
        assert.equal("Broken", list[1].name)
        assert.is_nil(list[1].class)
        assert.equal("MAGE", list[2].class)
        local uuid = ns.CreateGlobalProfile("Set")
        assert.is_true((ns.CopyToSet(uuid, library.a)))
        assert.is_false((ns.CopyToSet(uuid, library.b)))
        assert.equal("Fire", game.db.globalProfiles[uuid].layouts.MAGE[1].name)
        assert.equal("UNKNOWN", game.db.templateLibrary.a.class)
    end)
end)

describe("copying one layout to a set", function()
    it("takes a ready-made layout and leaves the rest of the ready-made set out", function()
        local game, ns = Game.start(120200, two(), {})
        local preset = ns.GetPresetProfileList()[1]
        local uuid = ns.CreateGlobalProfile("Set")
        local ok, message = ns.CopyToSet(uuid, preset.layouts.MAGE[1])
        assert.is_true(ok)
        assert.equal(("Copied \"%s\" to Set."):format(preset.layouts.MAGE[1].name), message)
        local layouts = game.db.globalProfiles[uuid].layouts
        assert.equal(1, #layouts.MAGE)
        assert.is_nil(layouts.PALADIN)
    end)

    it("keeps a layout of the same name, and the copy is on its own", function()
        local source = entry("Raid", HOLY)
        local game, ns = Game.start(120200, two(), { globalProfiles = { set = { name = "Set", layouts = { PALADIN = { source } } } } })
        local _, message = ns.CopyToSet("set", source)
        assert.equal("Copied \"Raid (2)\" to Set.", message)
        local entries = game.db.globalProfiles.set.layouts.PALADIN
        assert.same({ "Raid", "Raid (2)" }, { entries[1].name, entries[2].name })
        ns.RenameLayoutInProfile("set", "PALADIN", 2, "Keys")
        assert.equal("Raid", source.name)
    end)
end)

describe("auto-sync", function()
    local function start(stored, entries, extra)
        local saved = { autoSyncProfile = "set", globalProfiles = { set = { name = "Main", layouts = { PALADIN = entries } } } }
        for k, v in pairs(extra or {}) do saved[k] = v end
        return Game.start(120200, stored, saved)
    end

    it("asks when a layout of the set is missing", function()
        local game, ns = start(two(), { entry("Keys", HOLY) })
        assert.equal("CMP_AUTO_SYNC", game.popups[1].which)
        game.accept()
        assert.equal("in-sync", ns.EvaluateAutoSync().decision)
    end)

    it("is quiet when the character has more layouts than the set", function()
        local game, ns = start(two(), { entry("Tank", PROT) })
        assert.equal(0, #game.popups)
        assert.is_string(game.db.characters["Tester-Realm"].autoSyncApplied.set)
        assert.equal("in-sync", ns.EvaluateAutoSync().decision)
    end)

    it("asks after the set was edited", function()
        local game, ns = start(two(), { entry("Tank", PROT) })
        game.db.globalProfiles.set.layouts.PALADIN[1].data = layout("Tank", PROT, { 9 })
        assert.equal("prompt", ns.EvaluateAutoSync().decision)
    end)

    it("does not mix up specs", function()
        local game = start(two(), { entry("Tank", HOLY) })
        assert.equal(1, #game.popups)
    end)

    it("stays quiet when told so on this character, and for a set that cannot fit", function()
        assert.equal(0, #start(two(), { entry("Keys", HOLY) }, { characters = { ["Tester-Realm"] = { autoSyncMuted = { set = true } } } }).popups)
        local many = {}
        for i = 1, 6 do many[i] = entry("L" .. i, HOLY) end
        assert.equal(0, #start(two(), many).popups)
    end)
end)
