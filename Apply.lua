-- Copyright (c) 2026 AqueGen. All rights reserved. See LICENSE.
local _, ns = ...

local Blob = ns.Blob

local NOT_READY = "The Cooldown Manager is not loaded yet. Try again in a moment."
local UNSAVED = "Blizzard's Cooldown Manager window has unsaved changes. Save or discard them first."
local FAILED = "The game did not take the layouts. Check the Cooldown Manager before you try again."

function ns.CurrentTag()
    local spec = C_SpecializationInfo.GetSpecialization()
    return spec and ns.GetClassID() * 10 + spec or nil
end

function ns.CurrentBlob()
    if not ns.charKey or not ns.dataLoaded or not C_CooldownViewer then return nil, NOT_READY end
    local blob, reason = Blob.Read(C_CooldownViewer.GetLayoutData())
    if not blob then return nil, reason end
    local overrides = ns.db.layoutNameOverrides[ns.charKey] or {}
    for _, layout in ipairs(blob.layouts) do
        layout.name = layout.name or overrides[layout.id]
    end
    return blob
end

-- Without an active entry in the string the game takes any layout of the spec, so ask it first.
function ns.ActiveLayout(blob)
    local tag, lm = ns.CurrentTag(), ns.GetLayoutManager()
    if not tag then return nil end
    if lm and lm.layouts then
        local id = lm:GetActiveLayoutID()
        if not id then return nil end
        for _, layout in ipairs(blob.layouts) do
            if layout.id == id and layout.tag == tag then return layout end
        end
    end
    return Blob.ActiveFor(blob, tag)
end

function ns.WhyBlocked()
    local lm = ns.GetLayoutManager()
    if not ns.charKey or not ns.dataLoaded or not lm or not lm.layouts
        or not C_CooldownViewer.IsCooldownViewerAvailable() then
        return NOT_READY
    end
    if CooldownViewerSettings:IsShown() and lm:HasPendingChanges() then return UNSAVED end
end

local function rememberBookkeeping()
    ns.EnsureCharTables()
    local key, char = ns.charKey, ns.db.characters[ns.charKey]
    local copy, set = ns.db.activeProfile[key], char.activeGlobalProfile
    local applied, muted = CopyTable(ns.GetAutoSyncAppliedTable(char)), CopyTable(ns.GetAutoSyncMuteTable(char))
    return function()
        ns.db.activeProfile[key] = copy
        char.activeGlobalProfile, char.autoSyncApplied, char.autoSyncMuted = set, applied, muted
    end, copy
end

local function gameRuns(data, blob)
    if C_CooldownViewer.GetLayoutData() ~= data then return false end
    if not ns.HOT_LOAD then return true end
    local lm, count = ns.GetLayoutManager(), 0
    for _ in lm:EnumerateLayouts() do count = count + 1 end
    local tag = ns.CurrentTag()
    local wanted = tag and blob.active[tag]
    if wanted == 0 then wanted = nil elseif not wanted then return count == #blob.layouts end
    return count == #blob.layouts and lm:GetActiveLayoutID() == wanted
end

local function write(data, blob)
    ns.db.layoutNameOverrides[ns.charKey] = {}
    if ns.HOT_LOAD then
        C_CooldownViewer.SetLayoutData(data, true)
    else
        C_CooldownViewer.SetLayoutData(data)
    end
    return gameRuns(data, blob)
end

-- request = { label, build(current) -> blob or nil, reason; before(), done() }
function ns.Apply(request, reloadNow)
    local blocked = ns.WhyBlocked()
    if blocked then return false, blocked end
    if InCombatLockdown() then
        ns.pendingApply = request
        return false, ("You are in combat. \"%s\" loads when the fight ends."):format(request.label)
    end

    local current, reason = ns.CurrentBlob()
    if not current then return false, reason end
    local blob
    blob, reason = request.build(current)
    if not blob then return false, reason end

    if Blob.Same(current, blob) then
        if request.before then request.before() end
        if request.done then request.done() end
        if ns.RefreshUI then ns.RefreshUI() end
        return true, ("\"%s\" is already on this character."):format(request.label)
    end
    if not ns.HOT_LOAD and not reloadNow then
        StaticPopup_Show("CMP_RELOAD", request.label, nil, request)
        return true
    end

    local before, data, restore, copy = C_CooldownViewer.GetLayoutData(), Blob.Write(blob), rememberBookkeeping()
    if request.before then request.before() end
    local ok = write(data, blob)
    if ok then
        if request.done then request.done() end
    elseif C_CooldownViewer.GetLayoutData() ~= data then
        restore()
    end
    if ns.HOT_LOAD then ns.undo = { label = request.label, before = before, after = C_CooldownViewer.GetLayoutData(), restore = restore, copy = copy } end
    if ns.RefreshUI then ns.RefreshUI() end
    if not ok then return false, FAILED end
    if not ns.HOT_LOAD then ReloadUI() end
    return true, ("Loaded: %s."):format(request.label)
end

function ns.RunPendingApply()
    local request = ns.pendingApply
    ns.pendingApply = nil
    if not request then return end
    local _, message = ns.Apply(request)
    if message then ns.Print(message) end
end

function ns.CanUndo()
    if ns.undo and C_CooldownViewer.GetLayoutData() == ns.undo.after then return ns.undo.label end
    ns.undo = nil
end

function ns.Undo()
    if not ns.CanUndo() then return false, "There is nothing to undo." end
    local blocked = ns.WhyBlocked() or InCombatLockdown() and "You are in combat. Undo when the fight ends."
    if blocked then return false, blocked end
    local undo = ns.undo
    local blob, reason = Blob.Read(undo.before)
    if not blob then return false, reason end
    ns.undo = nil
    undo.restore()
    local ok = write(undo.before, blob)
    if ns.RefreshUI then ns.RefreshUI() end
    if not ok then return false, FAILED end
    return true, "Your layouts are back as they were."
end

---------------------------------------------------------------------------
-- What can be loaded
---------------------------------------------------------------------------

local GONE = "It was deleted."

local function getSet(uuid)
    return ns.IsPresetProfile(uuid) and ns.GetPresetProfile(uuid) or ns.GetGlobalProfile(uuid)
end

local function put(getEntry)
    return function(current)
        local entry = getEntry()
        if not entry then return nil, GONE end
        return Blob.Put(current, { entry }, { classID = ns.GetClassID() })
    end
end

function ns.LoadLayout(uuid, class, entry)
    return ns.Apply({
        label = entry.name,
        build = put(function()
            local set = getSet(uuid)
            for _, present in ipairs(set and set.layouts[class] or {}) do
                if present == entry then return entry end
            end
        end),
    })
end

function ns.LoadTemplate(uuid)
    local template = ns.GetTemplateByUUID(uuid)
    if not template then return false, GONE end
    return ns.Apply({ label = template.name, build = put(function() return ns.GetTemplateByUUID(uuid) end) })
end

local function buildSet(uuid)
    local set = getSet(uuid)
    if not set then return nil, GONE end
    local entries = set.layouts[ns.GetClassToken()] or {}
    if #entries == 0 then return nil, "This set has no layouts for your class." end
    return Blob.Put({ layouts = {}, active = {} }, entries, { classID = ns.GetClassID(), replaceAll = true })
end

local function savedState(layout)
    local older
    for _, set in ipairs(ns.GetGlobalProfileList()) do
        for _, entry in ipairs(ns.GetGlobalProfile(set.uuid).layouts[ns.GetClassToken()] or {}) do
            for _, other in ipairs(ns.EntryLayouts(entry)) do
                if other.tag == layout.tag then
                    if Blob.Same(other.body, layout.body) then return "saved in " .. set.name, true end
                    older = older or entry.name == layout.name
                end
            end
        end
    end
    return older and "changed after you saved it" or "not saved", false
end

-- returns the lines to show, and true when at least one of the layouts is saved nowhere
function ns.LayoutsLostBy(uuid)
    local current, new, lost, unsaved = ns.CurrentBlob(), buildSet(uuid), {}, false
    if not current or not new then return lost, unsaved end
    for _, layout in ipairs(current.layouts) do
        local kept = false
        for _, other in ipairs(new.layouts) do
            kept = kept or other.tag == layout.tag and other.name == layout.name
        end
        if not kept then
            local state, saved = savedState(layout)
            unsaved = unsaved or not saved
            lost[#lost + 1] = ("%s (%s)"):format(ns.LayoutName(layout), state)
        end
    end
    return lost, unsaved
end

function ns.LoadGlobalProfile(uuid, reloadNow)
    local set = getSet(uuid)
    if not set then return false, GONE end
    return ns.Apply({
        label = set.name,
        build = function() return buildSet(uuid) end,
        done = function() ns.MarkSetApplied(uuid) end,
    }, reloadNow)
end

function ns.LoadProfile(name, reloadNow)
    local function profile()
        ns.EnsureCharTables()
        return ns.db.profiles[ns.charKey][name]
    end
    if not ns.charKey then return false, NOT_READY end
    if not profile() then return false, ("There is no copy named \"%s\" on this character."):format(name) end
    return ns.Apply({
        label = name,
        build = function()
            if not profile() then return nil, GONE end
            local blob, reason = Blob.Read(profile().data)
            if not blob then return nil, reason end
            if #blob.layouts > Blob.MAX_LAYOUTS then return nil, "It holds more layouts than the game can take." end
            for _, layout in ipairs(blob.layouts) do
                if math.floor(layout.tag / 10) ~= ns.GetClassID() then return nil, "It is for another class." end
            end
            return blob
        end,
        before = function()
            ns.AutoSaveActiveProfile()
            ns.db.activeProfile[ns.charKey] = name
        end,
    }, reloadNow)
end
