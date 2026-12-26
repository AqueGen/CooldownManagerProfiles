-- Copyright (c) 2026 AqueGen. All rights reserved. See LICENSE.
local _, ns = ...

local Blob = {}
ns.Blob = Blob

Blob.MAX_LAYOUTS = 5

local FORMAT = 5
local BODY_FIELDS = { 2, 2, 3, 3, 5 }

local UNREADABLE = "This is not a Cooldown Manager layout, or it is damaged."
local NEWER = "This layout was made by a newer version of the game. Update the addon."

local function decode(str)
    local payload = str:match("^1|(.+)$")
    if not payload then return nil end
    local ok, result = pcall(function()
        local packed = C_EncodingUtil.DecodeBase64(payload)
        return C_EncodingUtil.DeserializeCBOR(C_EncodingUtil.DecompressString(packed, Enum.CompressionMethod.Deflate))
    end)
    return ok and type(result) == "table" and result or nil
end

local function isTableOfTables(t)
    for _, v in pairs(t) do
        if type(v) ~= "table" then return false end
    end
    return true
end

local function readBody(raw, version)
    if type(raw) ~= "table" then return nil end
    local body = {}
    for field, value in pairs(raw) do
        local known = type(field) == "number" and field <= 5
        if known and type(value) ~= "table" then return nil end
        if (field == 2 or field == 3) and not isTableOfTables(value) then return nil end
        if version == FORMAT or known and field <= BODY_FIELDS[version] then body[field] = value end
    end
    return body
end

local function isID(id)
    return type(id) == "number" and id > 0 and id % 1 == 0
end

function Blob.Read(str)
    if type(str) ~= "string" then return nil, UNREADABLE end
    local blob = { layouts = {}, active = {} }
    if str == "" then return blob end

    local t = decode(str)
    local version = t and t[1]
    if type(version) ~= "number" then return nil, UNREADABLE end
    if version > FORMAT then return nil, NEWER end
    if not BODY_FIELDS[version] then return nil, UNREADABLE end

    local active, specs, names = t[2] or {}, t[3] or {}, t[4] or {}
    if type(active) ~= "table" or type(specs) ~= "table" or type(names) ~= "table" then return nil, UNREADABLE end

    local byName, seen = version <= 3, {}
    for tag, layouts in pairs(specs) do
        if not isID(tag) or type(layouts) ~= "table" then return nil, UNREADABLE end
        for key, raw in pairs(layouts) do
            local body = readBody(raw, version)
            local name = key
            if not byName then name = names[key] end
            if not body or (name ~= nil and type(name) ~= "string") or not (byName or isID(key) and not seen[key]) then
                return nil, UNREADABLE
            end
            seen[key] = true
            blob.layouts[#blob.layouts + 1] = { id = not byName and key or nil, tag = tag, name = name, body = body }
        end
    end

    if byName then
        table.sort(blob.layouts, function(a, b)
            if a.tag ~= b.tag then return a.tag < b.tag end
            return a.name < b.name
        end)
        for i, layout in ipairs(blob.layouts) do layout.id = i end
    else
        table.sort(blob.layouts, function(a, b) return a.id < b.id end)
    end

    if version > 1 then
        for tag, choice in pairs(active) do
            if choice == 0 and isID(tag) then blob.active[tag] = 0 end
            for _, layout in ipairs(blob.layouts) do
                if layout.tag == tag and (byName and layout.name or layout.id) == choice then
                    blob.active[tag] = layout.id
                end
            end
        end
    end
    return blob
end

function Blob.Write(blob)
    local t = { FORMAT, blob.active }
    if #blob.layouts > 0 then
        t[3], t[4] = {}, {}
        for _, layout in ipairs(blob.layouts) do
            t[3][layout.tag] = t[3][layout.tag] or {}
            t[3][layout.tag][layout.id] = layout.body
            t[4][layout.id] = layout.name
        end
    end
    local packed = C_EncodingUtil.CompressString(C_EncodingUtil.SerializeCBOR(t), Enum.CompressionMethod.Deflate)
    return "1|" .. C_EncodingUtil.EncodeBase64(packed)
end

function Blob.Put(blob, entries, opts)
    local result = { layouts = {}, active = {} }
    local nextID, replaceable = 1, {}
    if not opts.replaceAll then
        for i, layout in ipairs(blob.layouts) do
            result.layouts[i] = layout
            replaceable[i] = true
            nextID = math.max(nextID, layout.id + 1)
        end
        for tag, id in pairs(blob.active) do result.active[tag] = id end
    end

    local chosenBy = {}
    for _, entry in ipairs(entries) do
        local source, reason = Blob.Read(entry.data)
        if source and #source.layouts == 0 then reason = "There is nothing in it." end
        if reason then return nil, ("\"%s\" cannot be loaded. %s"):format(entry.name or "?", reason) end

        for _, layout in ipairs(source.layouts) do
            if opts.classID and math.floor(layout.tag / 10) ~= opts.classID then
                return nil, ("\"%s\" is for another class."):format(entry.name or "?")
            end
            local name = #source.layouts == 1 and entry.name or layout.name or entry.name
            local slot
            for i in pairs(replaceable) do
                local present = result.layouts[i]
                if present.tag == layout.tag and present.name == name and i < (slot or math.huge) then slot = i end
            end
            local id
            if slot then
                id = result.layouts[slot].id
                replaceable[slot] = nil
            else
                slot, id, nextID = #result.layouts + 1, nextID, nextID + 1
            end
            result.layouts[slot] = { id = id, tag = layout.tag, name = name, body = layout.body }
            local first = not chosenBy[layout.tag]
            if first or (chosenBy[layout.tag] == entry and source.active[layout.tag] == layout.id) then
                chosenBy[layout.tag] = entry
                result.active[layout.tag] = id
            end
        end
    end

    local limit = opts.limit or Blob.MAX_LAYOUTS
    if #result.layouts > limit then
        return nil, ("This needs %d layouts, the game holds %d. Delete %d in the Cooldown Manager first."):format(#result.layouts, limit, #result.layouts - limit)
    end
    return result
end

local function same(a, b)
    if type(a) ~= "table" or type(b) ~= "table" then return a == b end
    for k, v in pairs(a) do
        if not same(v, b[k]) then return false end
    end
    for k in pairs(b) do
        if a[k] == nil then return false end
    end
    return true
end
Blob.Same = same

function Blob.ActiveFor(blob, tag)
    local first
    for _, layout in ipairs(blob.layouts) do
        if layout.tag == tag then
            if layout.id == blob.active[tag] then return layout end
            first = first or layout
        end
    end
    if blob.active[tag] ~= 0 then return first end
end
