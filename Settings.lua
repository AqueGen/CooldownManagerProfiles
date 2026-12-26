-- Copyright (c) 2026 AqueGen. All rights reserved. See LICENSE.
local _, ns = ...

---------------------------------------------------------------------------
-- Minimap Icon (LibDBIcon + LibDataBroker)
---------------------------------------------------------------------------

local LDB = LibStub("LibDataBroker-1.1", true)
local LDBIcon = LibStub("LibDBIcon-1.0", true)

if LDB then
    local cmLDB = LDB:NewDataObject("Cooldown Manager Profiles", {
        type = "launcher",
        icon = "Interface\\Icons\\Spell_Holy_BorrowedTime",
        label = "CM Profiles",
        OnClick = function()
            ns.ToggleUI()
        end,
        OnTooltipShow = function(tip)
            tip:AddLine("|cFF00CCFFCooldown Manager Profiles|r")
            local layout = ns.CurrentLayout()
            if layout then tip:AddLine("In use: " .. ns.LayoutName(layout), 1, 1, 1) end
            tip:AddLine(" ")
            tip:AddLine("|cFFCCCCCCClick|r to toggle window", 0.8, 0.8, 0.8)
        end,
    })
    ns.cmLDB = cmLDB
end

function ns.InitMinimapIcon()
    if not LDBIcon or not ns.cmLDB then return end
    if not ns.db or not ns.db.settings then return end
    LDBIcon:Register("Cooldown Manager Profiles", ns.cmLDB, ns.db.settings.minimapPos)
    if ns.db.settings.showMinimap then
        LDBIcon:Show("Cooldown Manager Profiles")
    else
        LDBIcon:Hide("Cooldown Manager Profiles")
    end
end

function ns.UpdateMinimapIcon()
    if not LDBIcon then return end
    if ns.db and ns.db.settings and ns.db.settings.showMinimap then
        LDBIcon:Show("Cooldown Manager Profiles")
    else
        LDBIcon:Hide("Cooldown Manager Profiles")
    end
end

---------------------------------------------------------------------------
-- ESC → AddOns Settings Panel
---------------------------------------------------------------------------

function ns.RegisterSettings()
    if not Settings or not Settings.RegisterCanvasLayoutCategory then return end
    local panel = CreateFrame("Frame")
    panel:Hide()
    local open = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
    open:SetSize(260, 28)
    open:SetPoint("TOPLEFT", 16, -16)
    open:SetText("Open Cooldown Manager Profiles")
    open:SetScript("OnClick", function() ns.ShowPage("settings") end)
    Settings.RegisterAddOnCategory(Settings.RegisterCanvasLayoutCategory(panel, "Cooldown Manager Profiles"))
end
