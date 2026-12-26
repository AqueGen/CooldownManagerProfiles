-- Copyright (c) 2026 AqueGen. All rights reserved. See LICENSE.
local _, ns = ...

local Blob = ns.Blob
local UI = LibStub("LibVelvet-1.0")
local T, GAP, PAD = UI.T, UI.GAP, UI.PAD

local WIDTH, HEIGHT = 600, 620
local TITLE_H, FOOTER_H, MENU_W = 30, 34, 108
local GUTTER = 14
local CONTENT_W = WIDTH - MENU_W - PAD - GUTTER - 6
local INNER_W = CONTENT_W - 2 * PAD
local BUTTON_W = { Load = 46, ["Load all"] = 62, Share = 50, Copy = 46, Rename = 58, Delete = 52, ["Share all"] = 62, ["Rename set"] = 78, ["Delete set"] = 72 }
local NEW_SET = "new"

local frame, scroll, content, dialog
local page = "layouts"
local shownClass
local pages, dirty = {}, false
local shared, import, imported

---------------------------------------------------------------------------
-- Small parts
---------------------------------------------------------------------------

local function newText(parent, font, color)
    local text = parent:CreateFontString(nil, "OVERLAY", font)
    text:SetJustifyH("LEFT")
    text:SetTextColor(unpack(color))
    return text
end

local function showWhole(owner, text)
    owner:EnableMouse(true)
    owner:SetScript("OnEnter", function(self)
        if not text:IsTruncated() then return end
        GameTooltip:SetOwner(self, "ANCHOR_TOPLEFT")
        GameTooltip:SetText(text:GetText(), 1, 1, 1, 1, true)
        GameTooltip:Show()
    end)
    owner:SetScript("OnLeave", GameTooltip_Hide)
end

local function say(ok, message)
    if not message then return end
    frame.message:SetText(message)
    frame.message:SetTextColor(unpack(ok and T.text or T.tick))
end

local function run(action, ...)
    say(action(...))
    ns.RefreshUI()
end

---------------------------------------------------------------------------
-- Boxes and rows, drawn from the top on every refresh
---------------------------------------------------------------------------

local function paintBox(owner)
    local rule = UI.PaintGroup(owner, owner.title)
    rule:ClearAllPoints()
    rule:SetPoint("TOPLEFT", PAD, -35)
    rule:SetPoint("TOPRIGHT", -PAD, -35)
end

local boxes, rows = {}, {}
local boxCount, rowCount, cursor = 0, 0, 0
local box

local function setButtons(owner, buttons, top)
    owner.buttons = owner.buttons or {}
    local right = -PAD
    for i = #buttons, 1, -1 do
        local spec = buttons[i]
        local button = owner.buttons[i] or UI.Button(owner, "", 60)
        owner.buttons[i] = button
        button:SetText(spec.text)
        button:SetWidth(spec.width or BUTTON_W[spec.text] or 60)
        UI.SetPrimary(button, spec.primary)
        button:SetScript("OnClick", spec.click)
        button:ClearAllPoints()
        button:SetPoint("TOPRIGHT", right, top)
        button:Show()
        right = right - button:GetWidth() - 6
    end
    for i = #buttons + 1, #owner.buttons do owner.buttons[i]:Hide() end
    return -right
end

local function openBox(title, buttons, note)
    boxCount = boxCount + 1
    box = boxes[boxCount]
    if not box then
        box = CreateFrame("Frame", nil, content, "BackdropTemplate")
        box.title = newText(box, "GameFontNormal", T.title)
        box.title:SetPoint("TOPLEFT", PAD, -13)
        box.title:SetWordWrap(false)
        box.note = newText(box, "GameFontHighlightSmall", T.muted)
        box.note:SetPoint("TOPRIGHT", -PAD, -14)
        showWhole(box, box.title)
        boxes[boxCount] = box
    end
    box:ClearAllPoints()
    box:SetPoint("TOPLEFT", 0, -cursor)
    box:SetWidth(CONTENT_W)
    box.title:SetText(title)
    box.note:SetText(note or "")
    local used = setButtons(box, buttons or {}, -8)
    if note then used = PAD + box.note:GetStringWidth() + GAP end
    box.title:SetWidth(CONTENT_W - PAD - used - 4)
    paintBox(box)
    box.height = 40
    box:Show()
end

local function closeBox()
    box:SetHeight(box.height + 6)
    cursor = cursor + box.height + 6 + GAP
end

local function addRow(height)
    rowCount = rowCount + 1
    local row = rows[rowCount]
    if not row then
        row = CreateFrame("Frame", nil, content)
        row.name = newText(row, "GameFontHighlight", T.text)
        row.name:SetWordWrap(false)
        row.sub = newText(row, "GameFontHighlightSmall", T.muted)
        row.sub:SetSpacing(3)
        row.rule = row:CreateTexture(nil, "ARTWORK")
        row.rule:SetColorTexture(unpack(T.divider))
        row.rule:SetPoint("TOPLEFT", PAD, 0)
        row.rule:SetPoint("TOPRIGHT", -PAD, 0)
        row.rule:SetHeight(1)
        showWhole(row, row.name)
        rows[rowCount] = row
    end
    row:SetParent(box)
    row:SetFrameLevel(box:GetFrameLevel() + 1)
    row:ClearAllPoints()
    row:SetPoint("TOPLEFT", 0, -box.height)
    row:SetSize(CONTENT_W, height)
    row.rule:SetShown(box.height > 40)
    box.height = box.height + height
    row:Show()
    return row
end

local function layoutRow(name, sub, buttons, highlight)
    local row = addRow(38)
    row.name:ClearAllPoints()
    row.name:SetPoint("TOPLEFT", PAD, sub == "" and -13 or -5)
    row.name:SetText(name)
    row.sub:ClearAllPoints()
    row.sub:SetPoint("TOPLEFT", PAD, -21)
    row.sub:SetWordWrap(false)
    row.sub:SetText(sub)
    row.sub:SetTextColor(unpack(highlight and T.selLabel or T.muted))
    local used = setButtons(row, buttons, -8)
    row.name:SetWidth(CONTENT_W - PAD - used - 4)
    row.sub:SetWidth(CONTENT_W - PAD - used - 4)
end

local function noteRow(text)
    local row = addRow(10)
    row.name:SetText("")
    row.rule:Hide()
    row.sub:ClearAllPoints()
    row.sub:SetPoint("TOPLEFT", PAD, -4)
    row.sub:SetWidth(INNER_W)
    row.sub:SetWordWrap(true)
    row.sub:SetText(text)
    row.sub:SetTextColor(unpack(T.muted))
    setButtons(row, {}, 0)
    local height = math.ceil(row.sub:GetStringHeight()) + 10
    row:SetHeight(height)
    box.height = box.height + height - 10
    return row
end

local function place(widget, x, y, height)
    widget:SetParent(box)
    widget:SetFrameLevel(box:GetFrameLevel() + 2)
    widget:ClearAllPoints()
    widget:SetPoint("TOPLEFT", x, -(box.height + y))
    widget:Show()
    if height then box.height = box.height + height end
end

---------------------------------------------------------------------------
-- Question on top of the window
---------------------------------------------------------------------------

local function closeDialog()
    UI.CloseDropdown(dialog)
    dialog:Hide()
end

local function acceptDialog()
    local ask = dialog.ask
    local name = dialog.name:GetText():match("^%s*(.-)%s*$")
    local setName = dialog.setName:GetText():match("^%s*(.-)%s*$")
    if ask.name and name == "" then return dialog.name:SetFocus() end
    local uuid = dialog.uuid
    if ask.pickSet and uuid == NEW_SET then
        if setName == "" then return dialog.setName:SetFocus() end
        local reason
        uuid, reason = ns.CreateGlobalProfile(setName)
        if not uuid then return say(false, reason) end
    end
    closeDialog()
    run(ask.accept, name, uuid)
end

local function layoutDialog()
    local ask, y = dialog.ask, 44
    local function put(label, widget, shown)
        label:SetShown(shown)
        widget:SetShown(shown)
        if not shown then return end
        label:SetPoint("TOPLEFT", PAD, -(y + 5))
        widget:SetPoint("TOPLEFT", 110, -y)
        y = y + 30
    end
    put(dialog.nameLabel, dialog.name, ask.name ~= nil)
    put(dialog.setLabel, dialog.set, ask.pickSet ~= nil and dialog.hasSets)
    put(dialog.setNameLabel, dialog.setName, ask.pickSet ~= nil and dialog.uuid == NEW_SET)

    local text = ask.text
    if type(text) == "function" then text = text(dialog.name:GetText(), dialog.uuid) end
    dialog.text:SetText(text or "")
    dialog.text:SetPoint("TOPLEFT", PAD, -(y + 2))
    if text then y = y + math.ceil(dialog.text:GetStringHeight()) + 12 end
    dialog.box:SetHeight(y + 22 + PAD)
end

local function setOptions(withNew)
    local options = {}
    for _, set in ipairs(ns.GetGlobalProfileList()) do options[#options + 1] = { text = set.name, value = set.uuid } end
    if withNew then options[#options + 1] = { text = "New set...", value = NEW_SET } end
    return options
end

local function defaultSet(except)
    local char = ns.charKey and ns.db.characters[ns.charKey]
    local uuid = char and char.activeGlobalProfile
    if uuid and uuid ~= except and ns.GetGlobalProfile(uuid) then return uuid end
    for _, set in ipairs(ns.GetGlobalProfileList()) do
        if set.uuid ~= except then return set.uuid end
    end
    return NEW_SET
end

local function open(ask)
    dialog.ask = ask
    dialog.title:SetText(ask.title)
    paintBox(dialog.box)
    dialog.box:SetBackdropBorderColor(unpack(T.control))
    dialog.yes:SetText(ask.yes)
    dialog.name:SetText(ask.name or "")
    if ask.pickSet then
        dialog.uuid = defaultSet(ask.from)
        dialog.hasSets = #ns.GetGlobalProfileList() > 0
        dialog.set:SetOptions(setOptions(true))
        dialog.set:Select(dialog.uuid)
        dialog.setName:SetText(dialog.hasSets and "" or "My layouts")
    end
    layoutDialog()
    dialog:Show()
    if ask.name then
        dialog.name:SetFocus()
        dialog.name:HighlightText()
    end
end

local function buildDialog()
    dialog = CreateFrame("Frame", nil, frame)
    dialog:SetAllPoints()
    dialog:SetFrameLevel(frame:GetFrameLevel() + 50)
    dialog:EnableMouse(true)
    dialog:EnableMouseWheel(true)
    dialog:SetScript("OnMouseWheel", function() end)
    local shade = dialog:CreateTexture(nil, "BACKGROUND")
    shade:SetPoint("TOPLEFT", 1, -1)
    shade:SetPoint("BOTTOMRIGHT", -1, 1)
    shade:SetColorTexture(0, 0, 0, 0.6)

    dialog.box = CreateFrame("Frame", nil, dialog, "BackdropTemplate")
    dialog.box:SetWidth(400)
    dialog.box:SetPoint("TOP", 0, -150)
    dialog.title = newText(dialog.box, "GameFontNormal", T.title)
    dialog.box.title = dialog.title
    dialog.title:SetPoint("TOPLEFT", PAD, -13)
    dialog.title:SetWidth(400 - 2 * PAD)
    dialog.title:SetWordWrap(false)
    dialog.text = newText(dialog.box, "GameFontHighlightSmall", T.muted)
    dialog.text:SetWidth(400 - 2 * PAD)
    dialog.text:SetSpacing(3)

    local function label(text)
        local fs = newText(dialog.box, "GameFontHighlightSmall", T.text)
        fs:SetText(text)
        return fs
    end
    local function input()
        local box = UI.Input(dialog.box, 400 - 110 - PAD)
        box:SetMaxBytes(51)
        box:SetScript("OnEnterPressed", acceptDialog)
        box:SetScript("OnEscapePressed", closeDialog)
        box:SetScript("OnTextChanged", function(_, typed) if typed then layoutDialog() end end)
        return box
    end
    dialog.nameLabel, dialog.name = label("Name"), input()
    dialog.setLabel = label("Set")
    dialog.set = UI.Dropdown(dialog.box, {}, 400 - 110 - PAD, 22, function(value)
        dialog.uuid = value
        layoutDialog()
        if value == NEW_SET then dialog.setName:SetFocus() end
    end)
    dialog.setNameLabel, dialog.setName = label("Name of the set"), input()

    local no = UI.Button(dialog.box, "Cancel", 80)
    no:SetPoint("BOTTOMRIGHT", -PAD, PAD)
    no:SetScript("OnClick", closeDialog)
    dialog.yes = UI.Button(dialog.box, "", 130, true)
    dialog.yes:SetPoint("RIGHT", no, "LEFT", -GAP, 0)
    dialog.yes:SetScript("OnClick", acceptDialog)
    dialog:Hide()
end

---------------------------------------------------------------------------
-- Layouts page
---------------------------------------------------------------------------

local LOAD = ns.HOT_LOAD and "Load" or "Load and reload"

local function className(token)
    return LOCALIZED_CLASS_NAMES_MALE[token] or token
end

local function classOptions()
    local own, options = ns.GetClassToken(), {}
    for _, token in ipairs(ns.CLASS_TOKENS) do
        if token ~= own then options[#options + 1] = { text = className(token), value = token } end
    end
    table.sort(options, function(a, b) return a.text < b.text end)
    table.insert(options, 1, { text = className(own), value = own })
    return options
end

local function share(title, entries, scope)
    if #entries == 0 then return say(false, "There is nothing to share here.") end
    local text, reason = ns.ShareString(entries)
    if not text then return say(false, reason) end
    shared = { title = title, text = text, count = #entries, scope = scope }
    ns.ShowPage("share")
end

local function shareSet(set, class, all)
    local own, every = ns.SetEntries(set, class), ns.SetEntries(set, class, true)
    share(("%s (%s)"):format(set.isPreset and set.author or set.name, all and "all classes" or className(class)), all and every or own,
        #every > #own and { set = set, class = class, all = all })
end

local function askLoadSet(set)
    local lost, unsaved = ns.LayoutsLostBy(set.uuid)
    if #lost == 0 then return run(ns.LoadGlobalProfile, set.uuid) end
    open({
        title = set.isPreset and ("Load all layouts by %s?"):format(set.author) or ("Load all of \"%s\"?"):format(set.name),
        text = "This removes from this character:\n\n- " .. table.concat(lost, "\n- ") .. (unsaved and "\n\nSave what you still need first." or ""),
        yes = LOAD,
        accept = function() return ns.LoadGlobalProfile(set.uuid, true) end,
    })
end

local function askSave()
    local layout, reason = ns.CurrentLayout()
    if not layout then return say(false, reason) end
    open({
        title = "Save my current layout",
        name = ns.LayoutName(layout),
        pickSet = true,
        yes = "Save",
        text = function(name, uuid)
            if uuid ~= NEW_SET and ns.FindSetLayout(uuid, ns.GetClassToken(), name, layout.tag) then
                return ("\"%s\" is already in this set. It will be replaced."):format(name)
            end
        end,
        accept = function(name, uuid) return ns.SaveCurrentLayout(uuid, name) end,
    })
end

local function askSaveAll(count)
    open({
        title = ("Save all %d layouts of this character"):format(count),
        pickSet = true,
        yes = "Save all",
        text = function(_, uuid)
            local names = {}
            for _, entry in ipairs(uuid ~= NEW_SET and ns.GetGlobalProfile(uuid).layouts[ns.GetClassToken()] or {}) do
                names[#names + 1] = entry.name
            end
            if #names > 0 then
                return ("They replace what this set has for %s now: %s."):format(className(ns.GetClassToken()), table.concat(names, ", "))
            end
        end,
        accept = function(_, uuid) return ns.SyncBlizzardToGlobalProfile(uuid) end,
    })
end

local function askDelete(what, detail, delete)
    open({ title = ("Delete \"%s\"?"):format(what), text = detail, yes = "Delete", accept = function()
        local ok, reason = delete()
        return ok, ok and ("Deleted \"%s\"."):format(what) or reason
    end })
end

local function askRename(old, rename)
    open({ title = ("Rename \"%s\""):format(old), name = old, yes = "Rename", accept = function(name)
        local ok, reason = rename(name)
        return ok, ok and ("Renamed to %s."):format(name) or reason
    end })
end

local function askCopy(entry, from)
    open({ title = ("Copy \"%s\" to a set"):format(entry.name), pickSet = true, from = from, yes = "Copy", accept = function(_, uuid) return ns.CopyToSet(uuid, entry) end })
end

local function openCooldownManager()
    if InCombatLockdown() then return say(false, "The Cooldown Manager cannot be opened in combat.") end
    if ns.EnsureCDMLoaded() then CooldownViewerSettings:Show() end
end

local function describe(tag, name, own, active, shown)
    local spec = select(2, ns.TagInfo(tag))
    local named = (shown or name) == spec
    if not own then return named and "" or spec end
    if active and active.tag == tag and active.name == name then return named and "In use" or spec .. ", in use", true end
    if tag ~= ns.CurrentTag() then return named and "For another spec" or spec .. ", other spec" end
    return named and "For your spec" or spec
end

local function drawCurrent(blob, active)
    local count = blob and #blob.layouts or 0
    local spec = ns.CurrentTag() and select(2, ns.TagInfo(ns.CurrentTag())) or ""
    openBox(("On this character: %s (%s)"):format(className(ns.GetClassToken()), spec), nil, ("%d of %d slots"):format(count, Blob.MAX_LAYOUTS))
    if not blob then
        noteRow("The Cooldown Manager is not loaded yet.")
    elseif not active then
        noteRow("You use Blizzard's default layout, so there is nothing to save yet. Open the Cooldown Manager, arrange your icons, then come back and save. Or load a ready-made layout below.")
    end
    for _, layout in ipairs(blob and blob.layouts or {}) do
        local sub, highlight = describe(layout.tag, layout.name, true, active)
        layoutRow(ns.LayoutName(layout), sub, {}, highlight)
    end
    local row = addRow(34)
    row.name:SetText("")
    row.sub:SetText("")
    row.rule:SetShown(count > 0)
    local buttons = { { text = "Open Cooldown Manager", width = 150, click = openCooldownManager } }
    if count > 1 then table.insert(buttons, 1, { text = "Save all", width = 70, click = function() askSaveAll(count) end }) end
    if active then table.insert(buttons, 1, { text = "Save my current layout", width = 160, primary = true, click = askSave }) end
    setButtons(row, buttons, -8)
    closeBox()
end

local function otherClasses(set)
    local names = {}
    for _, token in ipairs(ns.CLASS_TOKENS) do
        if set.layouts[token] and #set.layouts[token] > 0 then names[#names + 1] = className(token) end
    end
    return #names > 0 and " It has layouts for: " .. table.concat(names, ", ") .. "." or ""
end

local function drawSet(set, own, active)
    local class = shownClass
    local entries = set.layouts[class] or {}
    local buttons = {}
    if #entries > 0 then
        if own then buttons[1] = { text = "Load all", click = function() askLoadSet(set) end } end
        buttons[#buttons + 1] = { text = "Share all", click = function() shareSet(set, class) end }
    end
    if set.isPreset then
        buttons[#buttons + 1] = { text = "Copy to my sets", width = 104, click = function()
            local uuid, reason = ns.CopyPresetToUserProfile(set.uuid)
            say(uuid, uuid and ("Copied to %s."):format(ns.GetGlobalProfile(uuid).name) or reason)
        end }
    else
        buttons[#buttons + 1] = { text = "Rename set", click = function()
            askRename(set.name, function(name) return ns.RenameGlobalProfile(set.uuid, name) end)
        end }
        buttons[#buttons + 1] = { text = "Delete set", click = function()
            askDelete(set.name, "The set and all its layouts go away for every character." .. otherClasses(set), function() return ns.DeleteGlobalProfile(set.uuid) end)
        end }
    end
    openBox(set.isPreset and "Ready-made by " .. set.author or set.name, buttons)

    if #entries == 0 then noteRow(("Nothing for %s here yet.%s"):format(className(class), otherClasses(set))) end
    for i, entry in ipairs(entries) do
        local first = ns.EntryLayouts(entry)[1]
        local row = {}
        if own and first then row[1] = { text = "Load", click = function() run(ns.LoadLayout, set.uuid, class, entry) end } end
        if first then
            row[#row + 1] = { text = "Share", click = function() share(entry.name, { entry }) end }
            row[#row + 1] = { text = "Copy", click = function() askCopy(entry, set.uuid) end }
        end
        if not set.isPreset then
            row[#row + 1] = { text = "Rename", click = function()
                askRename(entry.name, function(name) return ns.RenameLayoutInProfile(set.uuid, class, i, name) end)
            end }
            row[#row + 1] = { text = "Delete", click = function()
                askDelete(entry.name, ("It goes away from the set \"%s\". The game keeps what it has now."):format(set.name), function() return ns.RemoveLayoutFromProfile(set.uuid, class, i) end)
            end }
        end
        local sub, highlight = "This layout cannot be read.", nil
        local shown = set.isPreset and entry.name:gsub("^" .. set.author .. " %- ", "") or entry.name
        if first then sub, highlight = describe(first.tag, entry.name, own, active, shown) end
        layoutRow(shown, sub, row, highlight)
    end
    closeBox()
end

local function drawTemplates(own, active)
    local list = {}
    for _, template in ipairs(ns.GetTemplateList()) do
        if not template.class or template.class == shownClass then list[#list + 1] = template end
    end
    if #list == 0 then return end
    openBox("Templates from older versions")
    for _, template in ipairs(list) do
        local first, row = ns.EntryLayouts(ns.GetTemplateByUUID(template.uuid))[1], {}
        if first and own then row[1] = { text = "Load", click = function() run(ns.LoadTemplate, template.uuid) end } end
        if first then
            row[#row + 1] = { text = "Share", click = function() share(template.name, { template }) end }
            row[#row + 1] = { text = "Copy", click = function() askCopy(template) end }
        end
        row[#row + 1] = { text = "Delete", click = function()
            askDelete(template.name, "The template goes away for every character. Copies of it in your sets stay.", function() return ns.DeleteTemplate(template.uuid) end)
        end }
        local sub, highlight = "This template cannot be read.", nil
        if first then sub, highlight = describe(first.tag, template.name, own, active) end
        layoutRow(template.name, sub, row, highlight)
    end
    closeBox()
end

local function drawCopies()
    local list, active = ns.GetProfileList(), ns.GetActiveProfileName()
    if #list < 2 then return end
    openBox("Copies of all layouts here (/cm save)")
    for _, copy in ipairs(list) do
        local row = {}
        if copy.name ~= active then
            row[1] = { text = "Load", click = function()
                open({
                    title = ("Load the copy \"%s\"?"):format(copy.name),
                    text = "It replaces all layouts of this character. The copy you use now keeps the present ones.",
                    yes = LOAD,
                    accept = function() return ns.LoadProfile(copy.name, true) end,
                })
            end }
            row[2] = { text = "Delete", click = function()
                askDelete(copy.name, "Only this copy goes away. The game keeps what it has now.", function() return ns.DeleteProfile(copy.name) end)
            end }
        end
        layoutRow(copy.name, copy.name == active and "Kept up to date with this character" or date("Saved on %Y-%m-%d", copy.modified), row)
    end
    closeBox()
end

pages.layouts = {
    title = "Layouts",
    build = function(self)
        self.label = newText(content, "GameFontHighlightSmall", T.text)
        self.label:SetText("Class")
        self.label:SetPoint("TOPLEFT", 2, -5)
        self.class = UI.Dropdown(content, classOptions(), 160, 22, function(value)
            shownClass = value
            frame.message:SetText("")
            ns.RefreshUI()
        end)
        self.class:SetPoint("TOPLEFT", 42, 0)
        self.class:Select(shownClass)
    end,
    show = function(self, on)
        self.label:SetShown(on)
        self.class:SetShown(on)
    end,
    draw = function()
        local own = shownClass == ns.GetClassToken()
        local blob = ns.CurrentBlob()
        local active = blob and ns.ActiveLayout(blob)
        cursor = 22 + GAP
        if own then
            drawCurrent(blob, active)
        else
            openBox("Layouts for another class")
            noteRow("To load these layouts, log in on a character of this class.")
            closeBox()
        end
        local sets = ns.GetGlobalProfileList()
        for _, set in ipairs(sets) do drawSet(set, own, active) end
        if #sets == 0 then
            openBox("My layouts")
            noteRow("Nothing saved yet. Layouts you save appear here, on all your characters.")
            closeBox()
        end
        for _, set in ipairs(ns.GetPresetProfileList()) do drawSet(set, own, active) end
        drawTemplates(own, active)
        if own then drawCopies() end
    end,
}

---------------------------------------------------------------------------
-- Share page
---------------------------------------------------------------------------

local function readOnlyInput(parent, width)
    local input = UI.Input(parent, width)
    input:SetMaxLetters(0)
    input:SetScript("OnTextChanged", function(self, typed)
        if typed then
            self:Fill(self.value or "")
            self:HighlightText()
        end
    end)
    input:HookScript("OnEditFocusGained", function(self) self:HighlightText() end)
    input:HookScript("OnEditFocusLost", function(self) self:HighlightText(0, 0) end)
    function input:Fill(text)
        self.value = text
        self:SetText((text:gsub("|", "||")))
        self:SetCursorPosition(0)
    end
    return input
end

local function describeImport()
    local byClass, order = {}, {}
    for _, entry in ipairs(import.entries) do
        if not byClass[entry.class] then
            byClass[entry.class] = 0
            order[#order + 1] = entry.class
        end
        byClass[entry.class] = byClass[entry.class] + 1
    end
    local count = #import.entries
    local text = count == 1 and ("1 layout: %s (%s, %s)"):format(import.entries[1].name, className(order[1]), import.entries[1].spec)
        or #order == 1 and ("%d layouts for %s"):format(count, className(order[1]))
        or ("%d layouts for %d classes"):format(count, #order)
    if import.skipped > 0 then text = text .. (". %d cannot be read and will be left out"):format(import.skipped) end
    return text .. "."
end

pages.share = {
    title = "Share",
    build = function(self)
        self.out = readOnlyInput(content, INNER_W)
        self.scope = UI.Segments(content, { { text = "This class", value = "class" }, { text = "All classes", value = "all" } }, 200, 22, function(value)
            shareSet(shared.scope.set, shared.scope.class, value == "all")
        end)

        self.well = CreateFrame("Frame", nil, content, "BackdropTemplate")
        self.well:SetSize(INNER_W, 83)
        self.well:SetBackdrop(UI.FLAT)
        self.well:SetBackdropColor(unpack(T.well))
        self.well:SetBackdropBorderColor(unpack(T.control))
        self.well:EnableMouse(true)
        self.pasteScroll = UI.ScrollFrame(self.well)
        self.pasteScroll:SetPoint("TOPLEFT", 6, -6)
        self.pasteScroll:SetPoint("BOTTOMRIGHT", -GUTTER - 4, 6)
        self.paste = CreateFrame("EditBox", nil, self.pasteScroll)
        self.paste:SetMultiLine(true)
        self.paste:SetAutoFocus(false)
        self.paste:SetMaxLetters(0)
        self.paste:SetFontObject("GameFontHighlightSmall")
        self.paste:SetWidth(INNER_W - 24 - GUTTER)
        self.pasteScroll:SetScrollChild(self.paste)
        self.well:SetScript("OnMouseDown", function() self.paste:SetFocus() end)
        self.paste:SetScript("OnEditFocusGained", function() self.well:SetBackdropBorderColor(unpack(T.underline)) end)
        self.paste:SetScript("OnEditFocusLost", function() self.well:SetBackdropBorderColor(unpack(T.control)) end)
        self.paste:SetScript("OnEscapePressed", self.paste.ClearFocus)
        self.paste:SetScript("OnTextChanged", function(edit)
            local text = edit:GetText()
            if text == self.text then return end
            self.text, imported, import, self.reason = text, nil, nil, nil
            if text:match("%S") then import, self.reason = ns.ReadImport(text) end
            if import then
                self.uuid = defaultSet()
                for _, set in ipairs(import.name and ns.GetGlobalProfileList() or {}) do
                    if set.name == import.name then self.uuid = set.uuid end
                end
                if import.name and ns.GetGlobalProfile(self.uuid or "") and ns.GetGlobalProfile(self.uuid).name ~= import.name then self.uuid = NEW_SET end
                self.setName:SetText(ns.Shorten(import.name or "My layouts", 50))
            end
            ns.RefreshUI()
        end)

        self.intoLabel = newText(content, "GameFontHighlightSmall", T.text)
        self.intoLabel:SetText("Import into")
        self.into = UI.Dropdown(content, {}, 170, 22, function(value)
            self.uuid = value
            ns.RefreshUI()
        end)
        self.setName = UI.Input(content, INNER_W - 80 - 170 - GAP)
        self.setName:SetMaxBytes(51)
        self.mode = UI.Segments(content, { { text = "Replace", value = "replace" }, { text = "Keep both", value = "both" } }, 170, 22, function(value) self.replace = value == "replace" end)
        self.replace = true
        self.mode:Select("replace")
        self.modeLabel = newText(content, "GameFontHighlightSmall", T.text)
        self.modeLabel:SetText("If it exists")
        self.go = UI.Button(content, "Import", 90, true)
        self.go:SetScript("OnClick", function()
            local uuid = self.uuid
            if uuid == NEW_SET then
                local reason
                uuid, reason = ns.CreateGlobalProfile(self.setName:GetText():match("^%s*(.-)%s*$"))
                if not uuid then return say(false, reason) end
            end
            local ok, message, stored = ns.ApplyImport(import, uuid, self.replace)
            say(ok, ok and "" or message)
            if not ok then return end
            imported = { uuid = uuid, stored = stored, message = message }
            import, self.text = nil, ""
            self.paste:SetText("")
            self.paste:ClearFocus()
            ns.RefreshUI()
        end)
        self.parts = { self.out, self.scope, self.well, self.intoLabel, self.into, self.setName, self.mode, self.modeLabel, self.go }
    end,
    show = function(self)
        for _, part in ipairs(self.parts) do part:Hide() end
    end,
    draw = function(self)
        cursor = 0
        local focused = self.out:HasFocus() and self.out or self.paste:HasFocus() and self.paste or self.setName:HasFocus() and self.setName
        self:show()
        if shared then
            openBox(("Share: %s"):format(shared.title))
            noteRow("Press Ctrl+C to copy the text. " .. (shared.count == 1 and "Blizzard's own import can read it too." or "Blizzard's own import reads only the first layout."))
            if shared.scope then
                self.scope:Select(shared.scope.all and "all" or "class")
                place(self.scope, PAD, 6, 36)
            end
            place(self.out, PAD, 2, 32)
            if self.shown ~= shared then
                self.shown = shared
                self.out:Fill(shared.text)
                focused = self.out
            end
            closeBox()
        end

        openBox("Import a text")
        noteRow("Paste the text here with Ctrl+V. Nothing is saved until you press Import.")
        place(self.well, PAD, 2, 92)
        if self.reason then
            noteRow(self.reason).sub:SetTextColor(unpack(T.tick))
        elseif imported then
            local mine = {}
            for _, item in ipairs(imported.stored) do
                if item.class == ns.GetClassToken() then mine[#mine + 1] = item end
            end
            local row = noteRow(imported.message)
            row.sub:SetWidth(INNER_W - 130)
            local uuid = imported.uuid
            setButtons(row, { #mine == 1 and { text = "Load it", width = 76, click = function() run(ns.LoadLayout, uuid, mine[1].class, mine[1].entry) end }
                or { text = "Show in Layouts", width = 110, click = function() ns.ShowPage("layouts") end } }, 0)
            row:SetHeight(26)
            box.height = box.height + 8
        elseif import then
            noteRow(describeImport()).sub:SetTextColor(unpack(T.text))
            self.into:SetOptions(setOptions(true))
            self.into:Select(self.uuid)
            self.intoLabel:SetParent(box)
            self.intoLabel:ClearAllPoints()
            self.intoLabel:SetPoint("TOPLEFT", PAD, -(box.height + 7))
            self.intoLabel:Show()
            if self.uuid == NEW_SET then place(self.setName, PAD + 80 + 170 + GAP, 2) end
            place(self.into, PAD + 80, 2, 30)

            local conflicts = self.uuid ~= NEW_SET and ns.ImportConflicts(import, self.uuid) or {}
            if #conflicts > 0 then
                noteRow("Already in this set: " .. table.concat(conflicts, ", ") .. ".")
                self.modeLabel:SetParent(box)
                self.modeLabel:ClearAllPoints()
                self.modeLabel:SetPoint("TOPLEFT", PAD, -(box.height + 7))
                self.modeLabel:Show()
                place(self.mode, PAD + 80, 2, 30)
            end
            place(self.go, PAD, 4, 32)
        end
        closeBox()
        if not shared then
            openBox("Share my layouts")
            noteRow("Open Layouts and press Share next to a layout or a set. The text appears here, ready to copy.")
            closeBox()
        end
        if focused and focused:IsVisible() then focused:SetFocus() end
    end,
}

---------------------------------------------------------------------------
-- Settings page
---------------------------------------------------------------------------

local function checkbox(label, click)
    local box = UI.Checkbox(content, 18)
    box.text = newText(box, "GameFontHighlightSmall", T.text)
    box.text:SetPoint("LEFT", box, "RIGHT", 8, 0)
    box.text:SetText(label)
    box:SetHitRectInsets(0, -box.text:GetStringWidth() - 10, -2, -2)
    box:SetScript("OnClick", function(self) click(self:GetChecked() and true or false) end)
    return box
end

pages.settings = {
    title = "Settings",
    build = function(self)
        self.sync = UI.Dropdown(content, {}, 220, 22, function(value)
            ns.db.autoSyncProfile = value ~= "" and value or nil
            ns.RefreshUI()
        end)
        self.muted = checkbox("Don't ask again on this character", ns.SetAutoSyncMuted)
        self.minimap = checkbox("Show the minimap button", function(on)
            ns.db.settings.showMinimap = on
            ns.UpdateMinimapIcon()
        end)
        self.link = readOnlyInput(content, 220)
        self.parts = { self.sync, self.muted, self.minimap, self.link }
    end,
    show = function(self, on)
        for _, part in ipairs(self.parts) do part:SetShown(on) end
    end,
    draw = function(self)
        cursor = 0
        openBox("One set on all my characters")
        noteRow("You are asked at login to load this set if this character is missing layouts from it or the set has changed. If you answer \"Don't ask again\", the box below gets ticked.")
        local options = { { text = "Off (no set)", value = "" } }
        for _, option in ipairs(setOptions()) do options[#options + 1] = option end
        for _, preset in ipairs(ns.GetPresetProfileList()) do options[#options + 1] = { text = "Ready-made by " .. preset.author, value = preset.uuid } end
        self.sync:SetOptions(options)
        self.sync:Select(ns.db.autoSyncProfile or "")
        place(self.sync, PAD, 4, 34)
        place(self.muted, PAD, 2, 26)
        self.muted:SetEnabled(ns.db.autoSyncProfile ~= nil)
        self.muted.text:SetTextColor(unpack(ns.db.autoSyncProfile and T.text or T.muted))
        self.muted:SetChecked(ns.IsAutoSyncMuted())
        closeBox()

        openBox("Minimap")
        place(self.minimap, PAD, 4, 28)
        self.minimap:SetChecked(ns.db.settings.showMinimap)
        closeBox()

        openBox("About")
        local preset = ns.presets[ns.presetOrder[1]]
        noteRow(("The ready-made layouts are by %s. Website (press Ctrl+C to copy):"):format(preset.author))
        self.link:Fill(preset.url)
        place(self.link, PAD, 2, 32)
        closeBox()
    end,
}

---------------------------------------------------------------------------
-- Window
---------------------------------------------------------------------------

local ORDER = { "layouts", "share", "settings" }

local function draw()
    dirty = false
    UI.CloseDropdown(content)
    boxCount, rowCount = 0, 0
    pages[page]:draw()
    for i = boxCount + 1, #boxes do boxes[i]:Hide() end
    for i = rowCount + 1, #rows do rows[i]:Hide() end
    content:SetHeight(math.max(cursor, 1))
    local label = ns.HOT_LOAD and ns.CanUndo()
    frame.undo:SetShown(label ~= nil and label ~= false)
end

local function savePosition()
    frame:StopMovingOrSizing()
    local point, _, relative, x, y = frame:GetPoint()
    ns.db.settings.windowPoint = { point, relative, x, y }
end

local function build()
    shownClass = ns.GetClassToken()
    frame = CreateFrame("Frame", "CooldownManagerProfilesFrame", UIParent, "BackdropTemplate")
    frame:Hide()
    frame:SetSize(WIDTH, HEIGHT)
    frame:SetFrameStrata("DIALOG")
    frame:SetToplevel(true)
    frame:SetClampedToScreen(true)
    frame:SetBackdrop(UI.FLAT)
    frame:SetBackdropColor(unpack(T.bg))
    frame:SetBackdropBorderColor(unpack(T.border))
    local point = ns.db.settings.windowPoint
    if point then frame:SetPoint(point[1], UIParent, point[2], point[3], point[4]) else frame:SetPoint("CENTER") end
    frame:SetMovable(true)
    frame:EnableMouse(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", frame.StartMoving)
    frame:SetScript("OnDragStop", savePosition)
    tinsert(UISpecialFrames, "CooldownManagerProfilesFrame")

    local title = newText(frame, "GameFontNormal", T.title)
    title:SetPoint("TOPLEFT", PAD, -9)
    title:SetText("Cooldown Manager Profiles")
    local close = UI.Button(frame, "X", 22)
    close:SetPoint("TOPRIGHT", -4, -4)
    close:SetScript("OnClick", function() frame:Hide() end)

    local function line(...)
        local texture = frame:CreateTexture(nil, "ARTWORK")
        texture:SetColorTexture(unpack(T.border))
        for _, anchor in ipairs({ ... }) do texture:SetPoint(unpack(anchor)) end
        return texture
    end
    line({ "TOPLEFT", 1, -TITLE_H }, { "TOPRIGHT", -1, -TITLE_H }):SetHeight(1)
    line({ "BOTTOMLEFT", 1, FOOTER_H }, { "BOTTOMRIGHT", -1, FOOTER_H }):SetHeight(1)
    line({ "TOPLEFT", MENU_W, -TITLE_H }, { "BOTTOMLEFT", MENU_W, FOOTER_H }):SetWidth(1)

    for i, key in ipairs(ORDER) do
        local entry = UI.NavEntry(frame, pages[key].title, MENU_W - 1, 26)
        entry:SetPoint("TOPLEFT", 1, -(TITLE_H + 8 + (i - 1) * 26))
        entry:SetScript("OnClick", function() ns.ShowPage(key) end)
        pages[key].nav = entry
    end

    frame.undo = UI.Button(frame, "Undo last load", 100)
    frame.undo:SetPoint("BOTTOMRIGHT", -PAD, 6)
    frame.undo:SetScript("OnClick", function() run(ns.Undo) end)
    local made = newText(frame, "GameFontHighlightSmall", T.muted)
    made:SetPoint("LEFT", frame, "BOTTOMLEFT", PAD, FOOTER_H / 2)
    made:SetText("|cFF4C8FD9Made|r |cFFFFD700in Ukraine|r")
    frame.message = newText(frame, "GameFontHighlightSmall", T.text)
    frame.message:SetPoint("LEFT", frame, "BOTTOMLEFT", MENU_W + PAD, FOOTER_H / 2)
    frame.message:SetPoint("RIGHT", frame.undo, "LEFT", -2 * GAP, 0)
    frame.message:SetMaxLines(2)

    scroll = UI.ScrollFrame(frame)
    scroll:SetPoint("TOPLEFT", MENU_W + PAD, -(TITLE_H + GAP))
    scroll:SetPoint("BOTTOMRIGHT", -GUTTER - 6, FOOTER_H + GAP)
    content = CreateFrame("Frame", nil, scroll)
    content:SetSize(CONTENT_W, 1)
    scroll:SetScrollChild(content)

    buildDialog()
    for _, key in ipairs(ORDER) do
        pages[key]:build()
        pages[key]:show(false)
    end
    frame:SetScript("OnUpdate", function() if dirty then draw() end end)
    frame:SetScript("OnShow", function() ns.RefreshUI() end)
    frame:SetScript("OnHide", function()
        closeDialog()
        frame.message:SetText("")
    end)
end

function ns.ShowPage(key)
    if not ns.charKey then return ns.Print("The character is not loaded yet. Try again in a moment.") end
    if not frame then build() end
    if key ~= page then
        pages[page]:show(false)
        scroll:SetVerticalScroll(0)
        frame.message:SetText("")
    end
    page = key
    for _, other in ipairs(ORDER) do UI.PaintNav(pages[other].nav, other == key and "selected" or "normal") end
    pages[key]:show(true)
    frame:Show()
    draw()
end

function ns.ToggleUI()
    if frame and frame:IsShown() then return frame:Hide() end
    ns.ShowPage(page)
end

function ns.RefreshUI()
    if frame and frame:IsShown() then dirty = true end
end
