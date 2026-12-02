local _, ns = ...
local L = ns.L

local ClickCasting = {}
ns.ClickCasting = ClickCasting

local MODIFIERS = { "shift", "ctrl", "alt" }
local MOUSE_BUTTONS = { "1", "2", "3" }
local registered = {}
local applied = setmetatable({}, { __mode = "k" })
local pending

local function Assignments()
    local character = ns.CharDB()
    local assignments = character.clickCasting
    if type(assignments) ~= "table" then
        assignments = {}
    end

    for _, modifier in ipairs(MODIFIERS) do
        if assignments[modifier] ~= nil and type(assignments[modifier]) ~= "table" then
            assignments[modifier] = nil
        end
    end
    for _, button in ipairs(MOUSE_BUTTONS) do
        if type(assignments[button]) ~= "table" then assignments[button] = {} end
    end
    character.clickCasting = assignments
    return assignments
end

local function IsEnabled()
    local profile = ns.db and ns.db.profile
    return profile and profile.clickcasting and profile.clickcasting.enabled == true
end

local function ApplyFrame(frame)
    local assignments = Assignments()
    local enabled = IsEnabled()
    local owned = applied[frame]
    for _, button in ipairs(MOUSE_BUTTONS) do
        local buttonAssignments = assignments[button]
        for _, modifier in ipairs(MODIFIERS) do
            local spellID = enabled and buttonAssignments[modifier]
            local key = button .. modifier
            if spellID then
                frame:SetAttribute(modifier .. "-type" .. button, "spell")
                frame:SetAttribute(modifier .. "-spell" .. button, spellID)
                if not owned then
                    owned = {}
                    applied[frame] = owned
                end
                owned[key] = true
            elseif owned and owned[key] then
                frame:SetAttribute(modifier .. "-type" .. button, nil)
                frame:SetAttribute(modifier .. "-spell" .. button, nil)
                owned[key] = nil
            end
        end
    end
    if owned and not next(owned) then applied[frame] = nil end
end

function ClickCasting.GetSpell(button, modifier)
    return Assignments()[button][modifier]
end

function ClickCasting.SetSpell(button, modifier, spellID)
    if button ~= "1" and button ~= "2" and button ~= "3" then
        error("Unknown click-casting mouse button: " .. tostring(button), 2)
    end
    if modifier ~= "shift" and modifier ~= "ctrl" and modifier ~= "alt" then
        error("Unknown click-casting modifier: " .. tostring(modifier), 2)
    end
    if spellID == 0 then spellID = nil end
    if spellID ~= nil and (type(spellID) ~= "number" or not C_ClickBindings.CanSpellBeClickBound(spellID)) then
        error("Invalid click-casting spell ID: " .. tostring(spellID), 2)
    end

    Assignments()[button][modifier] = spellID
    ClickCasting.Apply()
end

function ClickCasting.SpellChoices()
    local spells, seen = {}, {}
    local bank = Enum.SpellBookSpellBank.Player
    for line = 1, C_SpellBook.GetNumSpellBookSkillLines() do
        local lineInfo = C_SpellBook.GetSpellBookSkillLineInfo(line)
        if lineInfo and not lineInfo.shouldHide and not lineInfo.offSpecID then
            for offset = 1, lineInfo.numSpellBookItems do
                local item = C_SpellBook.GetSpellBookItemInfo(lineInfo.itemIndexOffset + offset, bank)
                local spellID = item and (item.actionID or item.spellID)
                if spellID and not seen[spellID] and not item.isPassive
                    and item.itemType ~= Enum.SpellBookItemType.FutureSpell
                    and C_ClickBindings.CanSpellBeClickBound(spellID) then
                    local name = C_Spell.GetSpellName(spellID)
                    if name then
                        seen[spellID] = true
                        local rank = C_Spell.GetSpellSubtext(spellID)
                        if type(rank) == "string" and rank ~= "" then name = name .. " (" .. rank .. ")" end
                        spells[#spells + 1] = { spellID, name }
                    end
                end
            end
        end
    end
    table.sort(spells, function(a, b)
        local first, second = a[2]:lower(), b[2]:lower()
        if first == second then return a[1] < b[1] end
        return first < second
    end)

    local choices = { { 0, L["None"] } }
    for _, spell in ipairs(spells) do choices[#choices + 1] = spell end
    return choices
end

function ClickCasting.RegisterFrame(frame)
    assert(frame and type(frame.SetAttribute) == "function", "Click casting requires a secure unit button")
    registered[frame] = true
    if InCombatLockdown() then
        pending = true
    else
        ApplyFrame(frame)
    end
end

function ClickCasting.Apply()
    if InCombatLockdown() then
        pending = true
        return false
    end

    for frame in pairs(registered) do ApplyFrame(frame) end
    pending = nil
    return true
end

local events = CreateFrame("Frame")
events:RegisterEvent("PLAYER_REGEN_ENABLED")
events:SetScript("OnEvent", function(_, event)
    if event == "PLAYER_REGEN_ENABLED" and pending then ClickCasting.Apply() end
end)
