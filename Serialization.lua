-- Copyright (c) 2026 AqueGen. All rights reserved. See LICENSE.
local _, ns = ...

local Blob = ns.Blob
local LibDeflate = ns.LibDeflate

---------------------------------------------------------------------------
-- Reading the CM2 strings that versions before 3.0 made
---------------------------------------------------------------------------

local MAX_DEPTH = 25
local ESCAPES = { ['"'] = '"', ["\\"] = "\\", ["\n"] = "\n", n = "\n", r = "\r" }
local WORDS = { ["true"] = true, ["false"] = false, ["1/0"] = math.huge, ["-1/0"] = -math.huge }

local function readString(s, pos)
    local parts = {}
    while true do
        local stop = s:find('["\\]', pos)
        if not stop then error("open string") end
        parts[#parts + 1] = s:sub(pos, stop - 1)
        if s:sub(stop, stop) == '"' then return table.concat(parts), stop + 1 end
        local digits = s:match("^%d%d?%d?", stop + 1)
        if digits then
            parts[#parts + 1] = string.char(tonumber(digits))
            pos = stop + 1 + #digits
        else
            parts[#parts + 1] = ESCAPES[s:sub(stop + 1, stop + 1)] or error("bad escape")
            pos = stop + 2
        end
    end
end

local readValue

local function readTable(s, pos, depth)
    if depth > MAX_DEPTH then error("too deep") end
    local t, nextIndex = {}, 1
    while true do
        if s:sub(pos, pos) == "}" then return t, pos + 1 end
        local key, value
        local name = s:match("^([%a_][%w_]*)=", pos)
        if name then
            key, pos = name, pos + #name + 1
        elseif s:sub(pos, pos) == "[" then
            key, pos = readValue(s, pos + 1, depth)
            if type(key) ~= "string" and type(key) ~= "number" or s:sub(pos, pos + 1) ~= "]=" then error("bad key") end
            pos = pos + 2
        else
            key, nextIndex = nextIndex, nextIndex + 1
        end
        value, pos = readValue(s, pos, depth)
        t[key] = value
        local separator = s:sub(pos, pos)
        if separator == "," then pos = pos + 1 elseif separator ~= "}" then error("bad table") end
    end
end

function readValue(s, pos, depth)
    local first = s:sub(pos, pos)
    if first == '"' then return readString(s, pos + 1) end
    if first == "{" then return readTable(s, pos + 1, depth + 1) end
    local word = s:match("^[^,}%]]+", pos)
    if word == "nil" then return nil, pos + 3 end
    local value = WORDS[word]
    if value == nil then value = tonumber(word) or error("bad value") end
    return value, pos + #word
end

function ns.Deserialize(str)
    local ok, value, stop = pcall(readValue, str, 1, 0)
    if ok and stop == #str + 1 then return value end
end

---------------------------------------------------------------------------
-- Import
---------------------------------------------------------------------------

local UNKNOWN_TEXT = "This is not a layout string. Copy the whole text and paste it again."

local function readCM2(str)
    local packed = LibDeflate:DecodeForPrint(str:sub(6))
    local text = packed and LibDeflate:DecompressDeflate(packed)
    local t = text and ns.Deserialize(text)
    if type(t) ~= "table" then return nil, UNKNOWN_TEXT end
    if type(t.v) == "number" and t.v > 2 then return nil, "This text was made by a newer version. Update the addon." end
    return t
end

local function text(value)
    return type(value) == "string" and value ~= "" and value or nil
end

function ns.ReadImport(str)
    -- An edit box doubles a pasted pipe, and the game copies "|n" as a line break.
    str = (str or ""):match("^%s*(.-)%s*$"):gsub("||", "|"):gsub("^(%d+)\r?\n", "%1|n")
    local import = { entries = {}, skipped = 0 }

    local function add(name, data)
        local blob = Blob.Read(data)
        if not blob or #blob.layouts == 0 then import.skipped = import.skipped + 1; return end
        for _, layout in ipairs(blob.layouts) do
            local class, spec = ns.TagInfo(layout.tag)
            if ns.CLASS_TOKEN_SET[class] then
                local own = #blob.layouts == 1 and text(name) or layout.name or spec
                table.insert(import.entries, {
                    class = class, name = ns.Shorten(own, 50), spec = spec,
                    data = Blob.Write({ layouts = { layout }, active = {} }),
                })
            else
                import.skipped = import.skipped + 1
            end
        end
    end
    local function addList(list)
        for _, entry in ipairs(type(list) == "table" and list or {}) do
            if type(entry) == "table" then add(entry.name, entry.data) end
        end
    end

    if str:match("^%d+|") then
        local blob, reason = Blob.Read(str)
        if not blob then return nil, reason end
        add(nil, str)
    elseif str:match("^CM2[PCLT]:") then
        local t, reason = readCM2(str)
        if not t then return nil, reason end
        import.name = text(t.name) and str:sub(4, 4) == "P" and t.name or text(t.profileName)
        if type(t.layouts) ~= "table" then
            add(t.name, t.data)
        elseif str:sub(4, 4) == "P" then
            for _, class in ipairs(ns.CLASS_TOKENS) do addList(t.layouts[class]) end
        else
            addList(t.layouts)
        end
    else
        return nil, UNKNOWN_TEXT
    end
    if #import.entries == 0 then return nil, "There are no layouts in this text." end
    return import
end

local function position(uuid, entry)
    return (ns.FindSetLayout(uuid, entry.class, entry.name, ns.EntryLayouts(entry)[1].tag))
end

function ns.ImportConflicts(import, uuid)
    local names = {}
    for _, entry in ipairs(import.entries) do
        if uuid and position(uuid, entry) then names[#names + 1] = entry.name end
    end
    return names
end

local function replaceTarget(set, entry, used)
    local tag = ns.EntryLayouts(entry)[1].tag
    for _, present in ipairs(set.layouts[entry.class] or {}) do
        local first = ns.EntryLayouts(present)[1]
        if not used[present] and present.name == entry.name and first and first.tag == tag then return present end
    end
end

-- the third result is a list of { class, entry } as they stand in the set now
function ns.ApplyImport(import, uuid, replace)
    local set = ns.db.globalProfiles[uuid]
    if not set then return false, "This set does not exist." end
    local used, stored = {}, {}
    for _, entry in ipairs(import.entries) do
        local present = replace and replaceTarget(set, entry, used)
        if present then
            present.data, present.spec, present.modified = entry.data, entry.spec, time()
        else
            local name, n = entry.name, 2
            while position(uuid, { class = entry.class, name = name, data = entry.data }) do
                name, n = ("%s (%d)"):format(ns.Shorten(entry.name, 45), n), n + 1
            end
            set.layouts[entry.class] = set.layouts[entry.class] or {}
            present = { name = name, spec = entry.spec, data = entry.data, created = time(), modified = time() }
            table.insert(set.layouts[entry.class], present)
        end
        used[present] = true
        stored[#stored + 1] = { class = entry.class, entry = present }
    end
    set.modified = time()
    if ns.RefreshUI then ns.RefreshUI() end
    return true, ("Imported %d %s into %s."):format(#import.entries, #import.entries == 1 and "layout" or "layouts", set.name), stored
end

---------------------------------------------------------------------------
-- Share
---------------------------------------------------------------------------

function ns.SetEntries(set, ownClass, all)
    local classes, entries = { ownClass }, {}
    for _, class in ipairs(all and ns.CLASS_TOKENS or {}) do
        if class ~= ownClass then classes[#classes + 1] = class end
    end
    for _, class in ipairs(classes) do
        for _, entry in ipairs(set.layouts[class] or {}) do
            if ns.EntryLayouts(entry)[1] then entries[#entries + 1] = entry end
        end
    end
    return entries
end

function ns.ShareString(entries)
    local blob, reason = Blob.Put({ layouts = {}, active = {} }, entries, { limit = math.huge })
    if not blob then return nil, reason end
    blob.active = {}
    return Blob.Write(blob)
end
