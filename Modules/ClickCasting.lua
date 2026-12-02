local _, ns = ...
local L = ns.L

local ClickCasting = {}
ns.ClickCasting = ClickCasting

-- "none": the plain click (its "type1" comes before the frames' own "*type1", so clearing it gives
-- target and menu back)
local MODIFIERS = { "none", "shift", "ctrl", "alt" }
local MOUSE_BUTTONS = { "1", "2", "3" }
local HIGHEST_RANK_PREFIX = "highest:"
local ACTION_PREFIX = "action:"
-- the unit frame's own clicks, as secure click types (type = the secure "type" attribute)
local ACTIONS = {
    { id = "target", type = "target", name = L["Target Unit"], desc = L["Targets the unit you click."],
      texture = "Interface\\Icons\\Ability_Marksmanship" },
    { id = "menu", type = "togglemenu", name = L["Open Menu"], desc = L["Opens the unit's right-click menu."],
      texture = "Interface\\Icons\\INV_Misc_Note_01" },
    { id = "focus", type = "focus", name = L["Set Focus"], desc = L["Sets the unit you click as your focus."],
      texture = "Interface\\Icons\\Ability_Hunter_MarkedForDeath" },
    { id = "assist", type = "assist", name = L["Assist"], desc = L["Targets what the unit you click is targeting."],
      texture = "Interface\\Icons\\Ability_Warrior_Charge" },
}
local ACTION_BY_VALUE = {}
for _, action in ipairs(ACTIONS) do ACTION_BY_VALUE[ACTION_PREFIX .. action.id] = action end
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
            local selection = enabled and buttonAssignments[modifier]
            local spell = type(selection) == "number" and selection
                or type(selection) == "string" and selection:match("^" .. HIGHEST_RANK_PREFIX .. "(.+)$")
            local key = button .. modifier
            local prefix = modifier == "none" and "" or modifier .. "-"
            local action = type(selection) == "string" and ACTION_BY_VALUE[selection]
            if spell or action then
                frame:SetAttribute(prefix .. "type" .. button, action and action.type or "spell")
                frame:SetAttribute(prefix .. "spell" .. button, spell or nil)
                if not owned then
                    owned = {}
                    applied[frame] = owned
                end
                owned[key] = true
            elseif owned and owned[key] then
                frame:SetAttribute(prefix .. "type" .. button, nil)
                frame:SetAttribute(prefix .. "spell" .. button, nil)
                owned[key] = nil
            end
        end
    end
    if owned and not next(owned) then applied[frame] = nil end
end

-- what a plain click does with nothing bound: the unit frames' own "*type1" / "*type2" (Flag
-- Carriers' right click focuses instead). The editor shows it and warns before it is replaced.
local DEFAULT_CLICKS = { ["1"] = "target", ["2"] = "menu" }
function ClickCasting.DefaultAction(button, modifier)
    if modifier ~= "none" or not DEFAULT_CLICKS[button] then return end
    return ACTION_BY_VALUE[ACTION_PREFIX .. DEFAULT_CLICKS[button]]
end

function ClickCasting.GetSpell(button, modifier)
    return Assignments()[button][modifier]
end

function ClickCasting.SetSpell(button, modifier, selection)
    if button ~= "1" and button ~= "2" and button ~= "3" then
        error("Unknown click-casting mouse button: " .. tostring(button), 2)
    end
    if modifier ~= "none" and modifier ~= "shift" and modifier ~= "ctrl" and modifier ~= "alt" then
        error("Unknown click-casting modifier: " .. tostring(modifier), 2)
    end
    if selection == 0 then selection = nil end
    local valid = selection == nil
    if type(selection) == "number" then
        valid = C_ClickBindings.CanSpellBeClickBound(selection)
    elseif type(selection) == "string" and ACTION_BY_VALUE[selection] then
        valid = true
    elseif type(selection) == "string" and selection:match("^" .. HIGHEST_RANK_PREFIX .. ".+$") then
        for _, choice in ipairs(ClickCasting.SpellChoices()) do
            if choice[1] == selection then valid = true break end
        end
    end
    if not valid then
        error("Invalid click-casting spell selection: " .. tostring(selection), 2)
    end

    Assignments()[button][modifier] = selection
    ClickCasting.Apply()
end

function ClickCasting.SpellChoices()
    local spells, seen, seenNames = {}, {}, {}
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
                        local label = name
                        if type(rank) == "string" and rank ~= "" then label = label .. " (" .. rank .. ")" end
                        -- (line, lineName, order: the spellbook tab and place, for the editor's groups)
                        local order = lineInfo.itemIndexOffset + offset
                        spells[#spells + 1] = {
                            spellID,
                            label,
                            name = name,
                            rank = rank,
                            texture = C_Spell.GetSpellTexture(spellID),
                            line = line, lineName = lineInfo.name, order = order,
                        }
                        if not seenNames[name] then
                            seenNames[name] = true
                            spells[#spells + 1] = {
                                HIGHEST_RANK_PREFIX .. name,
                                name .. " (" .. L["Highest Rank"] .. ")",
                                name = name,
                                highestRank = true,
                                texture = C_Spell.GetSpellTexture(spellID),
                                line = line, lineName = lineInfo.name, order = order,
                            }
                        end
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
    -- the default actions come first, in a General group of their own (line 0)
    for index, action in ipairs(ACTIONS) do
        choices[#choices + 1] = {
            ACTION_PREFIX .. action.id,
            action.name,
            name = action.name,
            texture = action.texture,
            action = true, desc = action.desc,
            line = 0, lineName = L["General"], order = index,
        }
    end
    return choices
end

-- Tooltips > Show Click Casting: what each mouse button does with one modifier held, Left, Right,
-- then Middle ({ button, name, texture }); nothing while the module is off
function ClickCasting.Bindings(modifier)
    local list = {}
    if not IsEnabled() then return list end
    local assignments = Assignments()
    for _, button in ipairs(MOUSE_BUTTONS) do
        local selection = assignments[button][modifier]
        local action = type(selection) == "string" and ACTION_BY_VALUE[selection]
        local name, texture
        if action then
            name, texture = action.name, action.texture
        elseif type(selection) == "number" then
            name, texture = C_Spell.GetSpellName(selection), C_Spell.GetSpellTexture(selection)
            local rank = C_Spell.GetSpellSubtext(selection)
            if name and type(rank) == "string" and rank ~= "" then name = name .. " (" .. rank .. ")" end
        elseif type(selection) == "string" then
            name = selection:match("^" .. HIGHEST_RANK_PREFIX .. "(.+)$")
            texture = name and C_Spell.GetSpellTexture(name)
        end
        if name then list[#list + 1] = { button = button, name = name, texture = texture } end
    end
    return list
end

-- a unit frame whose clicks cast (the owner of a unit tooltip, for Tooltips.lua)
function ClickCasting.IsRegistered(frame)
    return registered[frame] == true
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
