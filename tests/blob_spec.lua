package.path = "./tests/?.lua;" .. package.path
local env = require("env")
env.libs()
local B, str, raw = env.load({}, "Blob.lua").Blob, env.encoding.blizzard, env.encoding.table

local HOLY, PROT, RET, HOLY_PRIEST = 21, 22, 23, 52
local PALADIN = { classID = 2 }

local function one(name, tag, id, order)
    id = id or 1
    return { name = name, data = str({ 5, {}, { [tag] = { [id] = { order or { 10, 11 } } } }, { [id] = name } }) }
end

local function names(blob)
    local out = {}
    for i, l in ipairs(blob.layouts) do out[i] = l.name or "-" end
    return table.concat(out, ",")
end

describe("Blob.Read", function()
    it("takes an empty string as a character without layouts", function()
        assert.same({ layouts = {}, active = {} }, B.Read(""))
    end)

    it("reads every field of version 5", function()
        local body = { { 10, 11 }, { [3] = { 10 } }, { [10] = { { 1, 2 } } }, { 77 }, { [77] = { 1 } } }
        local blob = B.Read(str({ 5, { [HOLY] = 7 }, { [HOLY] = { [7] = body } }, { [7] = "Raid" } }))
        assert.equal(1, #blob.layouts)
        assert.same({ id = 7, tag = HOLY, name = "Raid", body = body }, blob.layouts[1])
        assert.same({ [HOLY] = 7 }, blob.active)
    end)

    it("sees one layout when only ID 2 is used", function()
        local blob = B.Read(str({ 5, {}, { [HOLY] = { [2] = { { 1 } } } }, { [2] = "Two" } }))
        assert.equal(1, #blob.layouts)
        assert.equal(2, blob.layouts[1].id)
    end)

    it("gives IDs to layouts of the old versions and keeps the active choice", function()
        for version = 2, 3 do
            local blob = B.Read(str({ version, { [HOLY] = "B" }, { [HOLY] = { A = { { 1 } }, B = { { 2 } } }, [PROT] = { A = { { 3 } } } } }))
            assert.equal(3, #blob.layouts)
            local seen = {}
            for _, l in ipairs(blob.layouts) do
                assert.is_nil(seen[l.id])
                seen[l.id] = l
            end
            assert.equal("B", seen[blob.active[HOLY]].name)
        end
        assert.same({}, B.Read(str({ 1, { [HOLY] = "A" }, { [HOLY] = { A = { { 1 } } } } })).active)
    end)

    it("drops fields that the reader of that version ignores", function()
        local body = { { 1 }, { { 1 } }, { { 5 } }, { 6 }, { { 7 } } }
        local function read(version, key)
            return B.Read(str({ version, {}, { [HOLY] = { [key] = body } }, version > 3 and { [key] = "A" } or nil })).layouts[1].body
        end
        assert.is_nil(read(2, "A")[3])
        assert.is_table(read(3, "A")[3])
        assert.is_table(read(4, 1)[3])
        assert.is_nil(read(4, 1)[4])
        assert.is_nil(read(4, 1)[5])
    end)

    it("reads a version 4 string without a name table", function()
        assert.is_nil(B.Read(str({ 4, {}, { [HOLY] = { { { 1 } } } } })).layouts[1].name)
    end)

    it("drops active entries that point nowhere or at another spec and keeps the default choice", function()
        local blob = B.Read(str({ 5, { [HOLY] = 0, [PROT] = 9, [RET] = 1 }, { [HOLY] = { { { 1 } } } }, { "A" } }))
        assert.same({ [HOLY] = 0 }, blob.active)
    end)

    it("refuses what it cannot trust", function()
        for _, bad in ipairs({
            "hello", "1|", "1|%%%%", "2|AAAA", "1|AAAA",
            str({ 6, {}, {} }),
            str({ "5", {}, {} }),
            str({ 5, {}, { [HOLY] = 4 } }),
            str({ 5, {}, { [HOLY] = { [1] = "x" } }, { "A" } }),
            str({ 5, {}, { [HOLY] = { [1] = { 5 } } }, { "A" } }),
            str({ 5, {}, { [HOLY] = { [1] = { {}, { 5 } } } }, { "A" } }),
            str({ 5, {}, { [HOLY] = { [1] = { {}, {}, { 5 } } } }, { "A" } }),
            str({ 5, {}, { holy = { { { 1 } } } }, { "A" } }),
            str({ 5, {}, { [HOLY] = { { { 1 } } } }, { 12 } }),
            str({ 5, {}, { [HOLY] = { { { 1 } } }, [PROT] = { { { 2 } } } }, { "A" } }),
            str({ 5, {}, { [HOLY] = { [0] = { { 1 } } } }, {} }),
        }) do
            local blob, reason = B.Read(bad)
            assert.is_nil(blob, bad)
            assert.is_string(reason)
        end
        assert.is_nil(B.Read(nil))
        assert.matches("newer", select(2, B.Read(str({ 6, {}, {} }))))
    end)
end)

describe("Blob.Write", function()
    it("round-trips", function()
        local blob = B.Read(str({ 5, { [HOLY] = 2, [PROT] = 0 }, { [HOLY] = { [2] = { { 1 } } }, [PROT] = { [5] = {} } }, { [2] = "A", [5] = "B" } }))
        assert.same(blob, B.Read(B.Write(blob)))
        assert.is_true(B.Same(blob, B.Read(B.Write(blob))))
    end)

    it("leaves layouts and names out together", function()
        local t = raw(B.Write({ layouts = {}, active = {} }))
        assert.same({ 5, {} }, t)
    end)

    it("always has a name table next to layouts", function()
        local t = raw(B.Write({ layouts = { { id = 1, tag = HOLY, body = {} } }, active = {} }))
        assert.is_table(t[4])
    end)
end)

describe("Blob.Put", function()
    local function start()
        return B.Read(str({ 5, { [HOLY] = 0, [PROT] = 2 }, { [HOLY] = { { { 1 } } }, [PROT] = { [2] = { { 2 } } } }, { "Mine", "Tank" } }))
    end

    it("adds a layout, makes it active and keeps the rest", function()
        local before = start()
        local blob = B.Put(before, { one("New", HOLY) }, PALADIN)
        assert.equal("Mine,Tank,New", names(blob))
        assert.equal(3, blob.active[HOLY])
        assert.equal(2, blob.active[PROT])
        assert.same(start(), before)
    end)

    it("keeps the choice of the default layout for other specs", function()
        assert.equal(0, B.Put(start(), { one("New", RET) }, PALADIN).active[HOLY])
    end)

    it("replaces the same name and spec in place", function()
        local blob = B.Put(start(), { one("Mine", HOLY, 1, { 99 }) }, PALADIN)
        assert.equal(2, #blob.layouts)
        assert.same({ 99 }, blob.layouts[1].body[1])
        assert.equal(1, blob.layouts[1].id)
    end)

    it("does not replace the same name of another spec", function()
        assert.equal("Mine,Tank,Mine", names(B.Put(start(), { one("Mine", RET) }, PALADIN)))
    end)

    it("keeps both when two incoming layouts share name and spec", function()
        local blob = B.Put(start(), { one("Twin", HOLY, 1, { 1 }), one("Twin", HOLY, 1, { 2 }) }, { classID = 2, replaceAll = true })
        assert.equal("Twin,Twin", names(blob))
        assert.equal(1, blob.active[HOLY])
        assert.equal("Mine,Tank,Mine", names(B.Put(start(), { one("Mine", HOLY), one("Mine", HOLY) }, PALADIN)))
    end)

    it("gives every layout its own ID across specs", function()
        local blob = B.Put(start(), { one("A", HOLY), one("B", PROT), one("C", RET) }, { classID = 2, replaceAll = true })
        local t = raw(B.Write(blob))
        assert.same({ "A", "B", "C" }, t[4])
        assert.same({ [HOLY] = 1, [PROT] = 2, [RET] = 3 }, blob.active)
    end)

    it("takes the name of the entry, and all layouts of a string with several", function()
        local renamed = one("Old", HOLY)
        renamed.name = "Fresh"
        assert.equal("Fresh", B.Put(B.Read(""), { renamed }, PALADIN).layouts[1].name)
        local two = { name = "Pack", data = str({ 5, { [HOLY] = 2 }, { [HOLY] = { { { 1 } }, { { 2 } } } }, { "One", "Two" } }) }
        local blob = B.Put(B.Read(""), { two }, PALADIN)
        assert.equal("One,Two", names(blob))
        assert.equal("Two", B.ActiveFor(blob, HOLY).name)
    end)

    it("refuses another class, unreadable data and a sixth layout", function()
        assert.is_nil(B.Put(start(), { one("P", HOLY_PRIEST) }, PALADIN))
        assert.is_nil(B.Put(start(), { { name = "X", data = "junk" } }, PALADIN))
        local many = {}
        for i = 1, 4 do many[i] = one("L" .. i, HOLY) end
        local blob, reason = B.Put(start(), many, PALADIN)
        assert.is_nil(blob)
        assert.matches("5", reason)
        assert.equal(4, #B.Put(start(), many, { classID = 2, replaceAll = true }).layouts)
        many[5], many[6] = one("L5", HOLY), one("L6", HOLY)
        assert.is_nil(B.Put(start(), many, { classID = 2, replaceAll = true }))
        assert.equal(6, #B.Put(B.Read(""), many, { limit = math.huge }).layouts)
    end)
end)

describe("the shipped presets", function()
    it("hold one readable layout each, of the class they are listed under", function()
        local ns = env.load({}, "Blob.lua", "Presets.lua")
        local ids = { WARRIOR = 1, PALADIN = 2, HUNTER = 3, ROGUE = 4, PRIEST = 5, DEATHKNIGHT = 6, SHAMAN = 7, MAGE = 8, WARLOCK = 9, MONK = 10, DRUID = 11, DEMONHUNTER = 12, EVOKER = 13 }
        local count = 0
        for _, preset in pairs(ns.presets) do
            for class, entries in pairs(preset.layouts) do
                local blob = assert(ns.Blob.Put({ layouts = {}, active = {} }, entries, { classID = ids[class] }))
                assert.equal(#entries, #blob.layouts)
                assert.is_true(ns.Blob.Same(blob, ns.Blob.Read(ns.Blob.Write(blob))))
                count = count + #entries
            end
        end
        assert.equal(40, count)
    end)
end)
