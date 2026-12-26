package.path = "./tests/?.lua;" .. package.path
local env = require("env")
local LibDeflate = env.libs()
local Game, str = require("game"), env.encoding.blizzard

local HOLY, PROT, FIRE = 21, 22, 82

local function layout(name, tag, order)
    return str({ 5, {}, { [tag] = { { order or { 1, 2 } } } }, { name } })
end

-- The writer of 2.3.2, kept word for word.
local function serializeValue(val, depth)
    depth = depth or 0
    if depth > 20 then return "nil" end
    local t = type(val)
    if t == "string" then
        return string.format("%q", val)
    elseif t == "number" then
        if val ~= val then return "0" end
        if val == math.huge then return "1/0" end
        if val == -math.huge then return "-1/0" end
        return tostring(val)
    elseif t == "boolean" then
        return val and "true" or "false"
    elseif t == "table" then
        local parts = {}
        local arrayLen = #val
        for i = 1, arrayLen do
            parts[#parts + 1] = serializeValue(val[i], depth + 1)
        end
        for k, v in pairs(val) do
            local skip = false
            if type(k) == "number" and k >= 1 and k <= arrayLen and k == math.floor(k) then
                skip = true
            end
            if not skip then
                local key
                if type(k) == "number" then
                    key = "[" .. tostring(k) .. "]"
                elseif type(k) == "string" then
                    if k:match("^[%a_][%w_]*$") then
                        key = k
                    else
                        key = "[" .. string.format("%q", k) .. "]"
                    end
                end
                if key then
                    parts[#parts + 1] = key .. "=" .. serializeValue(v, depth + 1)
                end
            end
        end
        return "{" .. table.concat(parts, ",") .. "}"
    end
    return "nil"
end
local function cm2(prefix, t)
    return prefix .. LibDeflate:EncodeForPrint((LibDeflate:CompressDeflate(serializeValue(t))))
end

local _, ns = Game.start(120200, "", {})

describe("Deserialize", function()
    it("reads what the 2.3.2 writer made", function()
        for _, value in ipairs({
            { 1, 2, { "a", b = true, c = false } },
            { ["odd key"] = "line\nbreak\r \"quote\" \\ \0 end", [7] = -1.5, [1.5] = 1e+20 },
            { text = "Кіїв {,}=[]", inf = math.huge, neg = -math.huge },
            {}, "plain", 5,
        }) do
            assert.same(value, ns.Deserialize(serializeValue(value)))
        end
    end)

    it("runs nothing and refuses the rest", function()
        _G.touched = nil
        for _, bad in ipairs({
            "(function() touched = 1 end)()", "{touched=1}()", "{a=b}", "{1,2", "{1 2}", '"open', "", "{} {}", "{[{}]=1}", "{[nil]=1}",
            ("{"):rep(200000), "while true do end", '"\\q"', '"\\999"',
        }) do
            assert.is_nil(ns.Deserialize(bad))
        end
        assert.is_nil(_G.touched)
    end)
end)

describe("ReadImport", function()
    it("reads all four old kinds", function()
        local holy, fire = layout("In blob", HOLY), layout("Fire", FIRE)
        local set = ns.ReadImport(cm2("CM2P:", { v = 2, name = "Main", layouts = { PALADIN = { { name = "Raid", spec = "Holy", data = holy } }, MAGE = { { name = "Fire", data = fire } } } }))
        assert.equal("Main", set.name)
        assert.equal(2, #set.entries)
        assert.equal("PALADIN", set.entries[1].class)
        assert.equal("Raid", set.entries[1].name)
        local class = ns.ReadImport(cm2("CM2C:", { v = 2, class = "PALADIN", profileName = "Alt", layouts = { { name = "Raid", data = holy } } }))
        assert.equal("Alt", class.name)
        for _, prefix in ipairs({ "CM2L:", "CM2T:" }) do
            local one = ns.ReadImport("  " .. cm2(prefix, { v = 2, name = "One", class = "UNKNOWN", data = fire }) .. "\n")
            assert.equal("MAGE", one.entries[1].class)
            assert.equal("Fire", one.entries[1].spec)
            assert.equal("One", one.entries[1].name)
            assert.is_nil(one.name)
        end
    end)

    it("reads a text the way the edit box gives it", function()
        local plain = layout("Raid", HOLY)
        assert.equal(1, #ns.ReadImport((plain:gsub("|", "||"))).entries)
        local seen
        local read = ns.Blob.Read
        ns.Blob.Read = function(s) seen = s return read(plain) end
        ns.ReadImport("1\nABC")
        ns.Blob.Read = read
        assert.equal("1|nABC", seen)
    end)

    it("splits a string of the game with several layouts", function()
        local import = ns.ReadImport(str({ 5, {}, { [HOLY] = { { { 1 } } }, [PROT] = { [2] = { { 2 } } } }, { "A" } }))
        assert.equal(2, #import.entries)
        assert.equal("A", import.entries[1].name)
        assert.equal("Protection", import.entries[2].name)
        assert.equal(1, #ns.Blob.Read(import.entries[2].data).layouts)
    end)

    it("counts what it cannot read and refuses when nothing is left", function()
        local import = ns.ReadImport(cm2("CM2C:", { v = 2, class = "PALADIN", layouts = { { name = "Bad", data = "junk" }, { name = "Good", data = layout("x", HOLY) } } }))
        assert.equal(1, import.skipped)
        assert.equal(1, #import.entries)
        for _, bad in ipairs({ "", "hello", "CM2P:", "CM2P:!!!!", "1|junk", cm2("CM2L:", { v = 2, name = "x", data = "junk" }), cm2("CM2C:", { v = 2, layouts = { 5 } }), cm2("CM2L:", { v = 3 }) }) do
            local none, reason = ns.ReadImport(bad)
            assert.is_nil(none)
            assert.is_string(reason)
        end
    end)

    it("does not cut a letter in half", function()
        local import = ns.ReadImport(cm2("CM2L:", { v = 2, name = "a" .. ("ї"):rep(40), data = layout("x", HOLY) }))
        assert.equal("a" .. ("ї"):rep(24), import.entries[1].name)
    end)
end)

describe("ApplyImport", function()
    it("replaces or keeps both", function()
        local uuid = ns.CreateGlobalProfile("Set")
        local import = ns.ReadImport(layout("Raid", HOLY, { 1 }))
        assert.same({}, ns.ImportConflicts(import, uuid))
        ns.ApplyImport(import, uuid, false)
        import = ns.ReadImport(layout("Raid", HOLY, { 2 }))
        assert.same({ "Raid" }, ns.ImportConflicts(import, uuid))
        ns.ApplyImport(import, uuid, false)
        ns.ApplyImport(import, uuid, false)
        local entries = ns.db.globalProfiles[uuid].layouts.PALADIN
        assert.same({ "Raid", "Raid (2)", "Raid (3)" }, { entries[1].name, entries[2].name, entries[3].name })
        ns.ApplyImport(import, uuid, true)
        assert.equal(3, #entries)
        assert.same({ 2 }, ns.Blob.Read(entries[1].data).layouts[1].body[1])
    end)

    it("keeps two layouts with the same name and gives back what it stored", function()
        local uuid = ns.CreateGlobalProfile("Twins")
        local import = ns.ReadImport(str({ 5, {}, { [HOLY] = { { { 1 } }, { { 2 } } } }, { "Raid", "Raid" } }))
        local ok, _, stored = ns.ApplyImport(import, uuid, true)
        local entries = ns.db.globalProfiles[uuid].layouts.PALADIN
        assert.is_true(ok)
        assert.same({ "Raid", "Raid (2)" }, { entries[1].name, entries[2].name })
        assert.equal(entries[2], stored[2].entry)
        assert.equal("PALADIN", stored[2].class)
    end)
end)

describe("ShareString", function()
    it("gives a plain string of the game that comes back the same", function()
        local shared = ns.ShareString({ { name = "Raid", data = layout("x", HOLY) }, { name = "Keys", data = layout("y", HOLY) } })
        assert.matches("^1|", shared)
        local import = ns.ReadImport(shared)
        assert.same({ "Raid", "Keys" }, { import.entries[1].name, import.entries[2].name })
        assert.is_nil(ns.ShareString({ { name = "Bad", data = "junk" } }))
    end)

    it("carries a whole set with all its classes", function()
        local set = { layouts = { MAGE = { { name = "Fire", data = layout("x", 82) } }, PALADIN = { { name = "Raid", data = layout("y", HOLY) }, { name = "Bad", data = "junk" } }, PRIEST = {} } }
        local entries = ns.SetEntries(set, "PALADIN", true)
        assert.same({ "Raid", "Fire" }, { entries[1].name, entries[2].name })
        assert.equal(1, #ns.SetEntries(set, "PALADIN"))
        assert.equal(0, #ns.SetEntries(set, "DRUID"))
        local import = ns.ReadImport(ns.ShareString(entries))
        assert.same({ "PALADIN", "MAGE" }, { import.entries[1].class, import.entries[2].class })
    end)
end)
