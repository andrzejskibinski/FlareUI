local _, ns = ...
local L = ns.L
local S = ns.Settings
local categoryIcon = "Interface\\Icons\\Spell_Holy_HolyGuidance"

-- a resurrect click's label: "Left Click", "Shift + Middle Click"
local RES_MOUSE = { ["1"] = "Left", ["2"] = "Right", ["3"] = "Middle" }
local RES_MODIFIER = { none = "", shift = "Shift + ", ctrl = "Control + ", alt = "Alt + " }
local function ResClickLabel(button, modifier)
    return L[RES_MODIFIER[modifier] .. RES_MOUSE[button] .. " Click"]
end

-- the Resurrection tab's Info Panel with nothing hovered: what the click does now
local function ResInfo()
    local CC = ns.ClickCasting
    local list = CC and CC.Resurrections() or {}
    local tip = L["Turn on Show Click Casting in Tooltips to see the click on a dead ally's tooltip."]
    if #list == 0 then
        return L["How It Works"], L["* Turn on Click to Resurrect, pick a mouse button, and a rank for each modifier.\n* That click on a dead group member's frame casts your resurrection spell.\n* On anyone alive it does what it always does."], tip
    end
    -- one line per click, then what they share
    local lines = {}
    for _, res in ipairs(list) do
        lines[#lines + 1] = L["* %s: %s"]:format(ResClickLabel(res.button, res.modifier), res.name)
    end
    lines[#lines + 1] = L["* On anyone alive each click does what it always does."]
    lines[#lines + 1] = L["* Out of combat only. In combat the click does its usual action."]
    return L["How It Works"], table.concat(lines, "\n"), tip
end

S:Module{
    key = "cc", group = "combat", order = 21, enabled = "clickcasting.enabled",
    navIcon = categoryIcon, navIconRound = "ring", navIconTint = false,
    tabs = {
        {
            key = "settings",
            wide = true,
            preview = true,
            previewFooter = 78,   -- (ClickCastingEditor LAYOUT.infoFooter)
            custom = function(host, previewHost) ns.ClickCastingEditor.Build(host, previewHost) end,
            refresh = function(host, previewHost) ns.ClickCastingEditor.Refresh(host, previewHost) end,
        },
        -- the same editor for one frame group, with a switch to give it bindings of its own
        {
            key = "party",
            wide = true,
            preview = true,
            previewFooter = 78,
            custom = function(host, previewHost) ns.ClickCastingEditor.Build(host, previewHost, "party") end,
            refresh = function(host, previewHost) ns.ClickCastingEditor.Refresh(host, previewHost) end,
        },
        -- the same editor for one frame group, with a switch to give it bindings of its own
        {
            key = "raid",
            wide = true,
            preview = true,
            previewFooter = 78,
            custom = function(host, previewHost) ns.ClickCastingEditor.Build(host, previewHost, "raid") end,
            refresh = function(host, previewHost) ns.ClickCastingEditor.Refresh(host, previewHost) end,
        },
        { key = "resurrection", idle = ResInfo },
    },
}

for _, mouse in ipairs({
    { button = "1", key = "Left", label = L["Left Click"] },
    { button = "2", key = "Right", label = L["Right Click"] },
    { button = "3", key = "Middle", label = L["Middle Click"] },
}) do
    for _, modifier in ipairs({
        { key = "", modifier = "none" },
        { key = "Shift", label = L["Shift"], modifier = "shift" },
        { key = "Control", label = L["Control"], modifier = "ctrl" },
        { key = "Alt", label = L["Alt"], modifier = "alt" },
    }) do
        local button, mod = mouse.button, modifier.modifier
        local label = mod == "none" and mouse.label or L[modifier.key .. " + " .. mouse.key .. " Click"]
        S:Row{
            key = "cc.clickCast" .. mouse.key .. modifier.key,
            kind = "button",
            section = "cc.assignments",
            buttonText = L["Open"],
            labelFn = function() return label end,
            beforeJump = function() ns.ClickCastingEditor.SelectBinding(button, mod) end,
            apply = function()
                ns.ClickCastingEditor.SelectBinding(button, mod)
                ns.SettingsPanel:Open("cc", "settings")
            end,
        }
    end
end

-- RESURRECTION: a click on a dead friendly unit frame casts your resurrection (Modules/ClickCasting.lua)
local function ApplyRes() if ns.ClickCasting then ns.ClickCasting.Apply() end end
local function ResSpell() return ns.ClickCasting and ns.ClickCasting.ResurrectionSpell() end
local function ResOff() return not ResSpell() or S:GetPath("clickcasting.resurrect.enabled") ~= true end

S:Row{ key = "cc.resNote", kind = "text", noTitle = true, tab = "resurrection", lead = true,
    hidden = function() return ResSpell() ~= nil end,
    textFn = function()
        local _, class = UnitClass("player")
        if class == "PRIEST" or class == "PALADIN" or class == "SHAMAN" then
            return L["You haven't learned your resurrection spell yet."]
        end
        return L["Your class has no resurrection spell."]
    end }
-- (lead: the switch first, then the dropdowns it turns on)
S:Row{ key = "cc.resurrect", tab = "resurrection", lead = true, path = "clickcasting.resurrect.enabled", apply = ApplyRes,
    disabled = function() return not ResSpell() end }
S:Row{ key = "cc.resButton", kind = "choice", tab = "resurrection", path = "clickcasting.resurrect.button",
    apply = ApplyRes, disabled = ResOff, choices = { "1", "3", "2" } }
-- a rank per modifier with that button: Off, Highest Rank, or a lower one learned (cheaper mana); a rank
-- no longer learned casts the highest. Plain right click stays the menu (a macro can't open it).
local function RankChoices()
    local list = { { "off", L["Off"] }, { "highest", L["Highest Rank"] } }
    local _, _, ranks = ResSpell()
    for _, rank in ipairs(ranks or {}) do
        if rank[2] then list[#list + 1] = { rank[1], rank[2] } end
    end
    return list
end
for _, mod in ipairs({ { "none", "cc.resRankPlain" }, { "shift", "cc.resRankShift" },
    { "ctrl", "cc.resRankControl" }, { "alt", "cc.resRankAlt" } }) do
    local modifier = mod[1]
    S:Row{ key = mod[2], kind = "dropdown", tab = "resurrection", path = "clickcasting.resurrect." .. modifier,
        apply = ApplyRes, choices = RankChoices,
        disabled = function()
            return ResOff() or (modifier == "none" and tostring(S:GetPath("clickcasting.resurrect.button")) == "2")
        end }
end
