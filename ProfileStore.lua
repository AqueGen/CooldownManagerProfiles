-- Copyright (c) 2026 AqueGen. All rights reserved. See LICENSE.
local _, ns = ...

local Blob = ns.Blob

---------------------------------------------------------------------------
-- Names behind Blizzard's class and spec tag
---------------------------------------------------------------------------

function ns.TagInfo(tag)
    local classID, specIndex = math.floor(tag / 10), tag % 10
    local className, classToken = GetClassInfo(classID)
    local _, specName = GetSpecializationInfoForClassID(classID, specIndex)
    return classToken, specName or "Unknown spec", className
end

function ns.LayoutName(layout)
    return layout.name or (select(2, ns.TagInfo(layout.tag)))
end

local readCache = setmetatable({}, { __mode = "k" })

function ns.EntryLayouts(entry)
    local cached = readCache[entry]
    if not cached or cached.data ~= entry.data then
        local blob = Blob.Read(entry.data)
        cached = { data = entry.data, layouts = blob and blob.layouts or {} }
        readCache[entry] = cached
    end
    return cached.layouts
end

function ns.CaptureLayoutMeta()
    local blob = ns.CurrentBlob()
    if not blob or #blob.layouts == 0 then return nil end
    local meta = {}
    for i, layout in ipairs(blob.layouts) do
        meta[i] = { id = layout.id, name = ns.LayoutName(layout), specTag = tostring(layout.tag), specTagNum = layout.tag }
    end
    return meta
end

---------------------------------------------------------------------------
-- Whole-character copies (/cm save, /cm load)
---------------------------------------------------------------------------

--- Save current Blizzard state as a named profile
function ns.SaveProfile(name, overwrite)
    if not name or name == "" then return false, "Name cannot be empty." end
    if #name > 50 then return false, "Name too long (max 50)." end
    if not ns.charKey then return false, "Character not ready." end
    if not C_CooldownViewer then return false, "CDM not available." end

    ns.EnsureCharTables()
    local profiles = ns.db.profiles[ns.charKey]
    if profiles[name] and not overwrite then
        return false, "Profile '" .. name .. "' already exists."
    end

    local data = C_CooldownViewer.GetLayoutData()
    if not data or data == "" then
        return false, "No layout data. Configure the Cooldown Manager first."
    end

    profiles[name] = {
        data = data,
        created = profiles[name] and profiles[name].created or time(),
        modified = time(),
        layoutInfo = ns.CaptureLayoutMeta(),
    }
    ns.db.activeProfile[ns.charKey] = name

    if ns.RefreshUI then ns.RefreshUI() end
    return true
end

function ns.DeleteProfile(name)
    if not name or not ns.charKey then return false, "Invalid." end
    ns.EnsureCharTables()
    if not ns.db.profiles[ns.charKey][name] then
        return false, "Profile not found."
    end
    if ns.db.activeProfile[ns.charKey] == name then
        return false, "Cannot delete active profile. Switch first."
    end
    ns.db.profiles[ns.charKey][name] = nil
    if ns.undo and ns.undo.copy == name then ns.undo = nil end
    if ns.RefreshUI then ns.RefreshUI() end
    return true
end

function ns.GetActiveProfileName()
    if not ns.charKey then return nil end
    return ns.db.activeProfile[ns.charKey]
end

function ns.GetProfileList()
    if not ns.charKey then return {} end
    ns.EnsureCharTables()
    local list = {}
    for name, info in pairs(ns.db.profiles[ns.charKey]) do
        list[#list + 1] = { name = name, created = info.created or 0, modified = info.modified or 0 }
    end
    table.sort(list, function(a, b) return a.name < b.name end)
    return list
end

function ns.SyncFromBlizzard(silent)
    if not ns.charKey then return false, "Character not ready." end
    if not C_CooldownViewer then return false, "CDM not available." end
    local data = C_CooldownViewer.GetLayoutData()
    if not data or data == "" then return false, "No layout data from Blizzard." end

    ns.EnsureCharTables()
    local active = ns.db.activeProfile[ns.charKey]
    local meta = ns.CaptureLayoutMeta()
    if not active or not ns.db.profiles[ns.charKey][active] then
        active = active or "Default"
        ns.db.profiles[ns.charKey][active] = {
            data = data, created = time(), modified = time(),
            layoutInfo = meta,
        }
        ns.db.activeProfile[ns.charKey] = active
        if not silent then ns.Print(("Created the copy \"%s\" from the layouts in the game."):format(active)) end
    else
        ns.db.profiles[ns.charKey][active].data = data
        ns.db.profiles[ns.charKey][active].modified = time()
        ns.db.profiles[ns.charKey][active].layoutInfo = meta
        if not silent then ns.Print("Synced Blizzard state into profile: " .. active) end
    end
    if ns.RefreshUI then ns.RefreshUI() end
    return true
end

function ns.AutoSaveActiveProfile()
    if not ns.charKey or not ns.dataLoaded then return end
    local name = ns.db.activeProfile[ns.charKey]
    if not name then return end
    local profile = ns.db.profiles[ns.charKey] and ns.db.profiles[ns.charKey][name]
    if not profile then return end
    local data = C_CooldownViewer.GetLayoutData()
    if data and data ~= "" then
        profile.data = data
        profile.modified = time()
        profile.layoutInfo = ns.CaptureLayoutMeta()
    end
end

---------------------------------------------------------------------------
-- Templates saved by versions before 3.0
---------------------------------------------------------------------------

function ns.DeleteTemplate(uuid)
    if not uuid or not ns.db.templateLibrary[uuid] then
        return false, "Template not found."
    end
    ns.db.templateLibrary[uuid] = nil
    if ns.RefreshUI then ns.RefreshUI() end
    return true
end

function ns.GetTemplateByUUID(uuid)
    return ns.db.templateLibrary[uuid]
end

function ns.GetTemplateList()
    local list = {}
    for uuid, template in pairs(ns.db.templateLibrary) do
        local first = ns.EntryLayouts(template)[1]
        list[#list + 1] = {
            uuid = uuid, name = template.name, spec = template.spec, data = template.data,
            class = first and ns.TagInfo(first.tag) or nil,
        }
    end
    table.sort(list, function(a, b)
        if a.name ~= b.name then return a.name < b.name end
        return a.uuid < b.uuid
    end)
    return list
end

function ns.AddTemplateToProfile(profileUUID, templateUUID)
    local template = ns.db.templateLibrary[templateUUID]
    if not template then return false, "Template not found." end
    local first = ns.EntryLayouts(template)[1]
    if not first then return false, "This template cannot be read." end
    return ns.AddLayoutToProfile(profileUUID, ns.TagInfo(first.tag), template.name, template.spec, template.data, templateUUID)
end

---------------------------------------------------------------------------
-- Sets (account-wide, layouts by class)
---------------------------------------------------------------------------

function ns.CreateGlobalProfile(name, description)
    if not name or name == "" then return nil, "Name cannot be empty." end
    if #name > 50 then return nil, "Name too long (max 50)." end

    local uuid = ns.GenerateUUID()
    ns.db.globalProfiles[uuid] = {
        name = name,
        description = description or "",
        created = time(),
        modified = time(),
        layouts = {},
    }
    if ns.RefreshUI then ns.RefreshUI() end
    return uuid
end

function ns.DeleteGlobalProfile(uuid)
    if not uuid or not ns.db.globalProfiles[uuid] then
        return false, "Profile not found."
    end
    -- Clear activeGlobalProfile references and applied fingerprints
    for charKey, charData in pairs(ns.db.characters) do
        if charData.activeGlobalProfile == uuid then
            charData.activeGlobalProfile = nil
        end
        if charData.autoSyncMuted then
            charData.autoSyncMuted[uuid] = nil
        end
        if charData.autoSyncApplied then
            charData.autoSyncApplied[uuid] = nil
        end
    end
    -- Drop dangling auto-sync target so it doesn't reference a deleted profile
    if ns.db.autoSyncProfile == uuid then
        ns.db.autoSyncProfile = nil
    end
    ns.db.globalProfiles[uuid] = nil
    if ns.RefreshUI then ns.RefreshUI() end
    return true
end

function ns.RenameGlobalProfile(uuid, newName)
    if not newName or newName == "" then return false, "Empty name." end
    if #newName > 50 then return false, "Name too long (max 50)." end
    local profile = ns.db.globalProfiles[uuid]
    if not profile then return false, "Profile not found." end
    profile.name = newName
    profile.modified = time()
    if ns.RefreshUI then ns.RefreshUI() end
    return true
end

function ns.GetGlobalProfileList()
    local list = {}
    for uuid, profile in pairs(ns.db.globalProfiles) do
        list[#list + 1] = { uuid = uuid, name = profile.name, layouts = profile.layouts }
    end
    table.sort(list, function(a, b)
        if a.name ~= b.name then return a.name < b.name end
        return a.uuid < b.uuid
    end)
    return list
end

function ns.GetGlobalProfile(uuid)
    return ns.db.globalProfiles[uuid]
end

--- Add a layout directly to a profile (copies data)
function ns.AddLayoutToProfile(profileUUID, class, name, spec, data, sourceTemplate)
    local profile = ns.db.globalProfiles[profileUUID]
    if not profile then return false, "Profile not found." end
    if not class or not ns.CLASS_TOKEN_SET[class] then return false, "Invalid class." end
    if not data or data == "" then return false, "No data." end

    if not profile.layouts[class] then profile.layouts[class] = {} end
    local layouts = profile.layouts[class]

    layouts[#layouts + 1] = {
        name = name or "Layout",
        spec = spec,
        sourceTemplate = sourceTemplate,
        data = data,
        created = time(),
        modified = time(),
    }
    profile.modified = time()
    if ns.RefreshUI then ns.RefreshUI() end
    return true
end

--- Remove a layout from a profile
function ns.RemoveLayoutFromProfile(profileUUID, class, index)
    local profile = ns.db.globalProfiles[profileUUID]
    if not profile then return false, "Profile not found." end
    local layouts = profile.layouts[class]
    if not layouts or not layouts[index] then return false, "Layout not found." end

    table.remove(layouts, index)
    if #layouts == 0 then profile.layouts[class] = nil end
    profile.modified = time()
    if ns.RefreshUI then ns.RefreshUI() end
    return true
end

--- Rename a layout within a profile
function ns.RenameLayoutInProfile(profileUUID, class, index, newName)
    if not newName or newName == "" then return false, "Empty name." end
    if #newName > 50 then return false, "Name too long (max 50)." end
    local profile = ns.db.globalProfiles[profileUUID]
    if not profile then return false, "Profile not found." end
    local layouts = profile.layouts[class]
    if not layouts or not layouts[index] then return false, "Layout not found." end

    layouts[index].name = newName
    layouts[index].modified = time()
    profile.modified = time()
    if ns.RefreshUI then ns.RefreshUI() end
    return true
end

local function entryFor(layout, name)
    local alone = { id = 1, tag = layout.tag, name = name, body = layout.body }
    return {
        name = name,
        spec = select(2, ns.TagInfo(layout.tag)),
        specTagNum = layout.tag,
        data = Blob.Write({ layouts = { alone }, active = {} }),
        created = time(),
        modified = time(),
    }
end

function ns.FindSetLayout(uuid, class, name, tag)
    local profile = ns.db.globalProfiles[uuid]
    for i, entry in ipairs(profile and profile.layouts[class] or {}) do
        local first = ns.EntryLayouts(entry)[1]
        if entry.name == name and first and first.tag == tag then return i, entry end
    end
end

function ns.CurrentLayout()
    local blob, reason = ns.CurrentBlob()
    if not blob then return nil, reason end
    return ns.ActiveLayout(blob), "This character uses Blizzard's default layout. Change something in the Cooldown Manager first."
end

function ns.SaveCurrentLayout(uuid, name)
    local blocked = ns.WhyBlocked()
    if blocked then return false, blocked end
    if not name or name == "" then return false, "Give the layout a name." end
    if #name > 50 then return false, "The name is too long (50 characters at most)." end
    local layout, reason = ns.CurrentLayout()
    if not layout then return false, reason end
    local profile = ns.db.globalProfiles[uuid]
    if not profile then return false, "This set does not exist." end

    local class = ns.GetClassToken()
    local entry = entryFor(layout, name)
    local index, present = ns.FindSetLayout(uuid, class, name, layout.tag)
    profile.layouts[class] = profile.layouts[class] or {}
    if index then
        entry.created, entry.sourceTemplate = present.created, present.sourceTemplate
        profile.layouts[class][index] = entry
    else
        table.insert(profile.layouts[class], entry)
    end
    profile.modified = time()
    if ns.RefreshUI then ns.RefreshUI() end
    return true, ("Saved \"%s\" to %s."):format(name, profile.name)
end

function ns.SyncBlizzardToGlobalProfile(uuid)
    local blocked = ns.WhyBlocked()
    if blocked then return false, blocked end
    local profile = ns.db.globalProfiles[uuid]
    if not profile then return false, "This set does not exist." end
    local blob, reason = ns.CurrentBlob()
    if not blob then return false, reason end
    if #blob.layouts == 0 then return false, "This character has no layouts of its own yet." end

    local entries = {}
    for i, layout in ipairs(blob.layouts) do entries[i] = entryFor(layout, ns.LayoutName(layout)) end
    profile.layouts[ns.GetClassToken()] = entries
    profile.modified = time()
    ns.MarkSetApplied(uuid)
    if ns.RefreshUI then ns.RefreshUI() end
    return true, ("Saved %d %s to %s."):format(#entries, #entries == 1 and "layout" or "layouts", profile.name)
end

---------------------------------------------------------------------------
-- Ready-made sets
---------------------------------------------------------------------------

--- Check if an ID refers to a preset profile
function ns.IsPresetProfile(id)
    if not id then return false end
    return id:sub(1, 7) == "preset:" and ns.presets[id] ~= nil
end

--- Get a preset profile by ID (same shape as globalProfiles entry)
function ns.GetPresetProfile(presetId)
    return ns.presets[presetId]
end

function ns.GetPresetProfileList()
    local list = {}
    for _, id in ipairs(ns.presetOrder or {}) do
        local preset = ns.presets[id]
        if preset then
            list[#list + 1] = { uuid = id, name = preset.name, author = preset.author, layouts = preset.layouts, isPreset = true }
        end
    end
    return list
end

--- Copy an entire preset profile into a new editable user profile
function ns.CopyPresetToUserProfile(presetId)
    local preset = ns.presets[presetId]
    if not preset then return nil, "Preset not found." end

    local name = preset.name .. " (Copy)"
    local uuid, err = ns.CreateGlobalProfile(name, preset.description)
    if not uuid then return nil, err end

    local profile = ns.db.globalProfiles[uuid]
    local totalLayouts = 0

    for classToken, classLayouts in pairs(preset.layouts) do
        profile.layouts[classToken] = {}
        for _, entry in ipairs(classLayouts) do
            if entry.data and entry.data ~= "" then
                profile.layouts[classToken][#profile.layouts[classToken] + 1] = {
                    name = entry.name or "Layout",
                    spec = entry.spec,
                    data = entry.data,
                    created = time(),
                    modified = time(),
                }
                totalLayouts = totalLayouts + 1
            end
        end
    end

    if ns.RefreshUI then ns.RefreshUI() end
    return uuid, totalLayouts
end

---------------------------------------------------------------------------
-- Auto-sync
---------------------------------------------------------------------------

function ns.MarkSetApplied(uuid)
    ns.EnsureCharTables()
    local char = ns.db.characters[ns.charKey]
    local profile = ns.IsPresetProfile(uuid) and ns.GetPresetProfile(uuid) or ns.GetGlobalProfile(uuid)
    char.activeGlobalProfile = uuid
    ns.GetAutoSyncAppliedTable(char)[uuid] = ns.ProfileDataHash(profile, ns.GetClassToken())
    ns.GetAutoSyncMuteTable(char)[uuid] = nil
end

--- Per-character map { [profileUUID] = true } of auto-sync targets the user has MUTED
--- on this character. Muted targets never prompt until un-muted (the "Mute" checkbox
--- next to the Auto-Sync dropdown). Cleared automatically when the profile is applied.
function ns.GetAutoSyncMuteTable(charData)
    if not charData.autoSyncMuted then charData.autoSyncMuted = {} end
    return charData.autoSyncMuted
end

--- Per-character map { [profileUUID] = dataHash } recording the VERSION of a target
--- profile at the moment it was last applied/adopted on this character. Lets us detect
--- "the profile was edited since I applied it" (push profile updates to alts).
function ns.GetAutoSyncAppliedTable(charData)
    if not charData.autoSyncApplied then charData.autoSyncApplied = {} end
    return charData.autoSyncApplied
end

--- Content hash (djb2) of a profile's stored layouts for one class: name + spec + data.
--- This is a stored-vs-stored fingerprint (never re-serializes live CDM), so it is
--- robust to Blizzard's unstable layout IDs. It changes only when the profile is
--- genuinely edited (layout added/removed/renamed/reconfigured) or a preset is bumped.
function ns.ProfileDataHash(profile, classToken)
    local layouts = profile and profile.layouts and profile.layouts[classToken]
    if not layouts or #layouts == 0 then return nil end
    local MODULUS = 2147483648  -- 2^31, keeps the running hash within double precision
    local hash = 5381           -- djb2 seed
    local total = 0
    for _, entry in ipairs(layouts) do
        local sig = (entry.name or "") .. "\30" .. (entry.spec or "") .. "\31" .. (entry.data or "")
        total = total + #sig
        for i = 1, #sig do
            hash = (hash * 33 + sig:byte(i)) % MODULUS
        end
        hash = (hash * 33 + 1) % MODULUS  -- per-layout separator: fixes order and count
    end
    return string.format("%d:%x", total, hash)
end

local function missingFrom(blob, layouts)
    local missing = {}
    for _, entry in ipairs(layouts) do
        local parts = ns.EntryLayouts(entry)
        for _, part in ipairs(parts) do
            local name, found = #parts == 1 and entry.name or part.name or entry.name, false
            for _, layout in ipairs(blob.layouts) do
                found = found or layout.tag == part.tag and layout.name == name
            end
            if not found then missing[#missing + 1] = name end
        end
    end
    return missing
end

-- info.decision: "no-target", "missing-profile", "no-class-layouts", "too-many", "not-ready", "in-sync" or "prompt"
function ns.EvaluateAutoSync()
    local uuid = ns.db and ns.db.autoSyncProfile
    local info = { charKey = ns.charKey, uuid = uuid, class = ns.GetClassToken() }
    if not uuid or not ns.charKey then info.decision = "no-target"; return info end

    info.isPreset = ns.IsPresetProfile(uuid)
    local profile = info.isPreset and ns.GetPresetProfile(uuid) or ns.GetGlobalProfile(uuid)
    if not profile then info.decision = "missing-profile"; return info end
    info.name = profile.name

    local layouts = profile.layouts and profile.layouts[info.class] or {}
    if #layouts == 0 then info.decision = "no-class-layouts"; return info end
    if #layouts > Blob.MAX_LAYOUTS then info.decision = "too-many"; return info end

    local blob = ns.CurrentBlob()
    if not blob then info.decision = "not-ready"; return info end

    ns.EnsureCharTables()
    local char = ns.db.characters[ns.charKey]
    info.missing = missingFrom(blob, layouts)
    info.targetHash = ns.ProfileDataHash(profile, info.class)
    info.appliedVer = ns.GetAutoSyncAppliedTable(char)[uuid]
    info.muted = ns.GetAutoSyncMuteTable(char)[uuid] == true

    local edited = info.appliedVer ~= nil and info.appliedVer ~= info.targetHash
    if #info.missing == 0 and not edited then
        info.decision = "in-sync"
        info.adoptVersion = info.appliedVer == nil
    elseif info.muted then
        info.decision = "in-sync"
    else
        info.decision = "prompt"
        info.reason = edited and "the set was edited" or "layouts are missing"
    end
    return info
end

function ns.CheckAutoSync()
    if ns.autoSyncCheckedThisSession then return end
    local info = ns.EvaluateAutoSync()
    if info.decision == "not-ready" then return end
    ns.autoSyncCheckedThisSession = true
    if info.adoptVersion then
        ns.GetAutoSyncAppliedTable(ns.db.characters[ns.charKey])[info.uuid] = info.targetHash
    end
    if info.decision == "prompt" then
        StaticPopup_Show("CMP_AUTO_SYNC", info.name, nil, { uuid = info.uuid })
    end
end

function ns.IsAutoSyncMuted()
    local uuid = ns.db.autoSyncProfile
    if not uuid or not ns.charKey then return false end
    ns.EnsureCharTables()
    return ns.GetAutoSyncMuteTable(ns.db.characters[ns.charKey])[uuid] == true
end

function ns.SetAutoSyncMuted(muted)
    local uuid = ns.db.autoSyncProfile
    if not uuid or not ns.charKey then return end
    ns.EnsureCharTables()
    ns.GetAutoSyncMuteTable(ns.db.characters[ns.charKey])[uuid] = muted and true or nil
    if not muted then
        ns.autoSyncCheckedThisSession = false
        ns.CheckAutoSync()
    end
end

function ns.ResetAppliedHashes()
    if not ns.charKey then ns.Print("No character ready."); return end
    ns.EnsureCharTables()
    local char = ns.db.characters[ns.charKey]
    char.autoSyncMuted, char.autoSyncApplied = {}, {}
    ns.Print("Cleared the auto-sync state of this character.")
    ns.PrintAutoSyncDebug()
end

function ns.SimulateAutoSyncCheck()
    ns.autoSyncCheckedThisSession = false
    ns.CheckAutoSync()
    ns.PrintAutoSyncDebug()
end

function ns.PrintAutoSyncDebug()
    local info = ns.EvaluateAutoSync()
    ns.Print("Auto-sync: " .. info.decision .. (info.reason and " (" .. info.reason .. ")" or ""))
    print("  character: " .. tostring(info.charKey) .. ", class: " .. info.class)
    print("  set: " .. tostring(info.name) .. " (" .. tostring(info.uuid) .. ")")
    print("  missing here: " .. table.concat(info.missing or {}, ", "))
    print("  set version: " .. tostring(info.targetHash) .. ", loaded here: " .. tostring(info.appliedVer))
    print("  do not ask here: " .. tostring(info.muted))
end

---------------------------------------------------------------------------
-- Chat list and popups
---------------------------------------------------------------------------

function ns.PrintAll()
    ns.Print("Copies of this character:")
    local active, copies = ns.GetActiveProfileName(), ns.GetProfileList()
    for _, copy in ipairs(copies) do
        print("  " .. copy.name .. (copy.name == active and " (follows your changes)" or ""))
    end
    if #copies == 0 then print("  none") end
    ns.Print("Sets:")
    local sets = ns.GetGlobalProfileList()
    for _, set in ipairs(sets) do
        print(("  %s (%d for your class)"):format(set.name, #(set.layouts[ns.GetClassToken()] or {})))
    end
    if #sets == 0 then print("  none") end
    ns.Print("Layouts in the game now:")
    local blob = ns.CurrentBlob()
    for _, layout in ipairs(blob and blob.layouts or {}) do
        print(("  %s (%s)"):format(ns.LayoutName(layout), (select(2, ns.TagInfo(layout.tag)))))
    end
    if not blob or #blob.layouts == 0 then print("  none") end
end

local function report(_, message)
    if message then ns.Print(message) end
end

StaticPopupDialogs["CMP_RELOAD"] = {
    text = "Cooldown Manager Profiles\n\nLoad \"%s\"? The game has to reload the interface for this.",
    button1 = "Reload now", button2 = CANCEL,
    timeout = 0, whileDead = true, hideOnEscape = true,
    OnAccept = function(_, request) report(ns.Apply(request, true)) end,
}

StaticPopupDialogs["CMP_AUTO_SYNC"] = {
    text = "Cooldown Manager Profiles\n\nThis character differs from your set \"%s\". Load the set? It replaces all layouts of this character.",
    button1 = ns.HOT_LOAD and "Load" or "Load and reload",
    button2 = "Don't ask again",
    timeout = 0, whileDead = true, hideOnEscape = true,
    OnAccept = function(_, data) report(ns.LoadGlobalProfile(data.uuid, true)) end,
    OnCancel = function(_, data)
        ns.EnsureCharTables()
        ns.GetAutoSyncMuteTable(ns.db.characters[ns.charKey])[data.uuid] = true
        if ns.RefreshUI then ns.RefreshUI() end
    end,
}
