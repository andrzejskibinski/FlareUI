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

-- frame groups that can override the shared bindings with their own (the Party and Raid tabs)
local SCOPES = { party = true, raid = true }

local function FillButtons(assignments)
    for _, button in ipairs(MOUSE_BUTTONS) do
        if type(assignments[button]) ~= "table" then assignments[button] = {} end
    end
    return assignments
end

-- a scope's own bindings, { override = bool, ["1"] = { modifier = selection }, ... }, per character
local function ScopeTable(scope)
    local character = ns.CharDB()
    local scopes = character.clickCastingScopes
    if type(scopes) ~= "table" then
        scopes = {}
        character.clickCastingScopes = scopes
    end
    if type(scopes[scope]) ~= "table" then scopes[scope] = {} end
    return FillButtons(scopes[scope])
end

local function Assignments(scope)
    if scope and SCOPES[scope] then
        local own = ScopeTable(scope)
        if own.override == true then return own end
    end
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

-- what a plain click does with nothing bound: the unit frames' own "*type1" / "*type2" (Flag
-- Carriers' right click focuses instead). The editor shows it and warns before it is replaced.
local DEFAULT_CLICKS = { ["1"] = "target", ["2"] = "menu" }

--------------------------------------------------
-- RESURRECTION: one slot becomes a macro that casts the class's resurrection on a dead friendly unit
-- and does the slot's own action on anyone else. The game judges [dead] at the click, so nothing
-- here reads a unit's (possibly secret) health. Resurrection clicks work out of combat; this also
-- lets druids use Rebirth out of combat. (The right-click menu can't run from a macro: plain right
-- click is left out.)
--------------------------------------------------
local RES = {
    spells = { PRIEST = 2006, PALADIN = 7328, SHAMAN = 2008, DRUID = 20484 },  -- rank 1, for the localized name
    fallback = { target = "/target [@mouseover]", focus = "/focus [@mouseover,nodead]",
        assist = "/assist [@mouseover,nodead]" },
}

local function ResSettings()
    local profile = ns.db and ns.db.profile
    local res = profile and profile.clickcasting and profile.clickcasting.resurrect
    return type(res) == "table" and res or {}
end

-- every learned rank of a spell, { spellID, rank text }, in spellbook order
local function LearnedRanks(name)
    local ranks, seen = {}, {}
    local bank = Enum.SpellBookSpellBank.Player
    for line = 1, C_SpellBook.GetNumSpellBookSkillLines() do
        local lineInfo = C_SpellBook.GetSpellBookSkillLineInfo(line)
        for offset = 1, (lineInfo and lineInfo.numSpellBookItems or 0) do
            local item = C_SpellBook.GetSpellBookItemInfo(lineInfo.itemIndexOffset + offset, bank)
            local id = item and (item.actionID or item.spellID)
            if id and not seen[id] and item.itemType ~= Enum.SpellBookItemType.FutureSpell
                and C_Spell.GetSpellName(id) == name then
                seen[id] = true
                local rank = C_Spell.GetSpellSubtext(id)
                ranks[#ranks + 1] = { id, type(rank) == "string" and rank ~= "" and rank or nil }
            end
        end
    end
    return ranks
end

-- the highest of those ranks (its number, else the last in the spellbook): spellID, rank text
local function HighestRank(ranks)
    local best, bestNumber
    for _, rank in ipairs(ranks) do
        local number = rank[2] and tonumber(rank[2]:match("%d+")) or 0
        if not best or number >= bestNumber then best, bestNumber = rank, number end
    end
    if best then return best[1], best[2] end
end

-- the player's resurrection spell, while it is learned: name, spellID (rank 1), ranks (every learned
-- rank, { spellID, rank text }, in spellbook order); nil while unlearned or for other classes
function ClickCasting.ResurrectionSpell()
    local _, class = UnitClass("player")
    local spellID = class and RES.spells[class]
    local name = spellID and C_Spell.GetSpellName(spellID)
    if not name then return end
    local ranks = LearnedRanks(name)
    if #ranks == 0 then return end
    return name, spellID, ranks
end

-- a spell's name with its rank, as /cast takes it ("Renew(Rank 3)")
local function WithRank(name, rank)
    return rank and (name .. "(" .. rank .. ")") or name
end

-- what a binding casts, by name with its rank: Forever's CastSpellByID and a bare name cast the
-- same rank whatever is chosen, only "Name(Rank N)" casts that rank. A ranked spell whose rank
-- text isn't loaded yet stays its spellID (SPELLS_CHANGED applies again once it is).
local function CastName(selection)
    if type(selection) == "number" then
        local name, rank = C_Spell.GetSpellName(selection), C_Spell.GetSpellSubtext(selection)
        if not name then return selection end
        if type(rank) == "string" and rank ~= "" then return WithRank(name, rank) end
        return selection
    end
    local name = type(selection) == "string" and selection:match("^" .. HIGHEST_RANK_PREFIX .. "(.+)$")
    if not name then return end
    -- Highest Rank: the highest rank learned now, so a new rank takes over once it is learned
    local _, rank = HighestRank(LearnedRanks(name))
    return WithRank(name, rank)
end

-- what a rank choice casts: "off" nothing; a learned rank's spellID that rank ("Resurrection(Rank 2)");
-- else ("highest", or a rank no longer learned) the name, the highest rank learned
local function ResurrectionCast(choice)
    if choice == nil or choice == "off" then return end
    local name, spellID, ranks = ClickCasting.ResurrectionSpell()
    if not name then return end
    for _, rank in ipairs(ranks) do
        if rank[1] == choice and rank[2] then return WithRank(name, rank[2]), spellID end
    end
    local _, highest = HighestRank(ranks)
    return WithRank(name, highest), spellID
end

-- what one click resurrects with: { button, modifier, name (with its rank), texture }; nil while click
-- casting or the resurrection is off, the click isn't the chosen button or its modifier is Off.
-- Settings: resurrect.button ("1", "2", "3") and a rank per modifier (resurrect.none, .shift, .ctrl, .alt).
-- Plain right click stays the menu (a macro can't open it).
function ClickCasting.Resurrection(button, modifier)
    if not IsEnabled() then return end
    local res = ResSettings()
    if res.enabled ~= true or tostring(res.button or "1") ~= button then return end
    if button == "2" and modifier == "none" then return end
    local cast, spellID = ResurrectionCast(res[modifier])
    if not cast then return end
    return { button = button, modifier = modifier, name = cast, texture = C_Spell.GetSpellTexture(spellID) }
end

-- every resurrect click, plain first, then Shift, Control and Alt
function ClickCasting.Resurrections()
    local list = {}
    for _, modifier in ipairs(MODIFIERS) do
        local entry = ClickCasting.Resurrection(tostring(ResSettings().button or "1"), modifier)
        if entry then list[#list + 1] = entry end
    end
    return list
end

-- the macro for a resurrection click: its own selection after the resurrection (nil: not one)
local function ResurrectionMacro(button, modifier, selection)
    local entry = ClickCasting.Resurrection(button, modifier)
    if not entry then return end
    local res = "[@mouseover,dead,help,nocombat] " .. entry.name
    if selection == nil and modifier == "none" then selection = ACTION_PREFIX .. (DEFAULT_CLICKS[button] or "") end
    local action = type(selection) == "string" and ACTION_BY_VALUE[selection]
    local spell = CastName(selection)
    if type(spell) == "number" then spell = C_Spell.GetSpellName(spell) end
    if spell then return "/cast " .. res .. "; [@mouseover] " .. spell end
    local line = action and RES.fallback[action.id]
    return "/cast " .. res .. (line and ("\n" .. line) or "")
end

local function ApplyFrame(frame)
    local assignments = Assignments(registered[frame])
    local enabled = IsEnabled()
    local owned = applied[frame]
    for _, button in ipairs(MOUSE_BUTTONS) do
        local buttonAssignments = assignments[button]
        for _, modifier in ipairs(MODIFIERS) do
            local selection = enabled and buttonAssignments[modifier]
            local spell = selection and CastName(selection)
            local key = button .. modifier
            local prefix = modifier == "none" and "" or modifier .. "-"
            local action = type(selection) == "string" and ACTION_BY_VALUE[selection]
            local macro = enabled and ResurrectionMacro(button, modifier, buttonAssignments[modifier])
            if macro or spell or action then
                frame:SetAttribute(prefix .. "type" .. button, macro and "macro" or action and action.type or "spell")
                frame:SetAttribute(prefix .. "spell" .. button, not macro and spell or nil)
                frame:SetAttribute(prefix .. "macrotext" .. button, macro or nil)
                if not owned then
                    owned = {}
                    applied[frame] = owned
                end
                owned[key] = true
            elseif owned and owned[key] then
                frame:SetAttribute(prefix .. "type" .. button, nil)
                frame:SetAttribute(prefix .. "spell" .. button, nil)
                frame:SetAttribute(prefix .. "macrotext" .. button, nil)
                owned[key] = nil
            end
        end
    end
    if owned and not next(owned) then applied[frame] = nil end
end
function ClickCasting.DefaultAction(button, modifier)
    if modifier ~= "none" or not DEFAULT_CLICKS[button] then return end
    return ACTION_BY_VALUE[ACTION_PREFIX .. DEFAULT_CLICKS[button]]
end

-- scope ("party", "raid" or nil): the bindings that group's frames use (the shared ones unless overridden)
function ClickCasting.GetSpell(button, modifier, scope)
    return Assignments(scope)[button][modifier]
end

function ClickCasting.IsOverridden(scope)
    return SCOPES[scope] ~= nil and ScopeTable(scope).override == true
end

-- turning an override on starts it from the shared bindings, unless it already has its own
function ClickCasting.SetOverridden(scope, on)
    if not SCOPES[scope] then error("Unknown click-casting scope: " .. tostring(scope), 2) end
    local own = ScopeTable(scope)
    if on and own.override ~= true then
        local empty = true
        for _, button in ipairs(MOUSE_BUTTONS) do
            if next(own[button]) then empty = false end
        end
        if empty then
            local shared = Assignments()
            for _, button in ipairs(MOUSE_BUTTONS) do
                for modifier, selection in pairs(shared[button]) do own[button][modifier] = selection end
            end
        end
    end
    own.override = on == true or nil
    ClickCasting.Apply()
end

-- (scope: writes that group's own bindings, which count only while its override is on)
function ClickCasting.SetSpell(button, modifier, selection, scope)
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

    if scope ~= nil and not SCOPES[scope] then
        error("Unknown click-casting scope: " .. tostring(scope), 2)
    end
    local target = scope and ScopeTable(scope) or Assignments()
    target[button][modifier] = selection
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
-- (scope: the hovered frame's group, ClickCasting.ScopeOf)
function ClickCasting.Bindings(modifier, scope)
    local list = {}
    if not IsEnabled() then return list end
    local assignments = Assignments(scope)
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
        -- the resurrect click, after what the same click does on the living
        local res = ClickCasting.Resurrection(button, modifier)
        if res then
            list[#list + 1] = { button = button, name = L["%s (Dead Allies)"]:format(res.name),
                texture = res.texture, resurrect = true }
        end
    end
    return list
end

-- a unit frame whose clicks cast (the owner of a unit tooltip, for Tooltips.lua)
function ClickCasting.IsRegistered(frame)
    return registered[frame] ~= nil
end

-- a registered frame's group: "party", "raid", or nil for the shared bindings
function ClickCasting.ScopeOf(frame)
    local scope = registered[frame]
    if scope ~= true then return scope end
end

-- scope: "party" or "raid" for frames whose group can override the shared bindings
function ClickCasting.RegisterFrame(frame, scope)
    assert(frame and type(frame.SetAttribute) == "function", "Click casting requires a secure unit button")
    registered[frame] = SCOPES[scope] and scope or true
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
-- (a new rank learned at a trainer moves Highest Rank bindings to it; a resurrection's name is known
-- only once the spellbook loads)
events:RegisterEvent("SPELLS_CHANGED")
events:SetScript("OnEvent", function(_, event)
    if event == "PLAYER_REGEN_ENABLED" and pending then
        ClickCasting.Apply()
    elseif event == "SPELLS_CHANGED" and IsEnabled() then
        ClickCasting.Apply()
    end
end)
