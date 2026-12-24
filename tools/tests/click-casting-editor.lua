local setup = dofile("tools/tests/fixtures/settings-addon.lua")

-- Spellbook: Restoration lists Renew (two ranks) before Flash Heal; Balance holds Aura, which
-- would sort first alphabetically.
local SPELLS = {
    [101] = { name = "Renew", rank = "Rank 2" },
    [102] = { name = "Renew", rank = "Rank 3" },
    [103] = { name = "Flash Heal" },
    [104] = { name = "Aura" },
}
local LINES = {
    { name = "Restoration", numSpellBookItems = 3, itemIndexOffset = 0 },
    { name = "Balance", numSpellBookItems = 1, itemIndexOffset = 3 },
}

-- a fresh Settings window open on Click Casting, with its own saved bindings
local function NewEditor()
    local t = {}
    local ui, ns = setup(function(state, addon)
        local env = state.env
        t.env = env
        t.character = {}
        addon.CharDB = function() return t.character end
        env.Enum.SpellBookSpellBank = { Player = 1 }
        env.Enum.SpellBookItemType = { FutureSpell = 99 }
        env.C_ClickBindings = { CanSpellBeClickBound = function() return true end }
        env.C_SpellBook = {
            GetNumSpellBookSkillLines = function() return #LINES end,
            GetSpellBookSkillLineInfo = function(line) return LINES[line] end,
            GetSpellBookItemInfo = function(index) return { spellID = ({ 101, 102, 103, 104 })[index] } end,
        }
        env.C_Spell = {
            GetSpellName = function(spellID) return SPELLS[spellID] and SPELLS[spellID].name end,
            GetSpellSubtext = function(spellID) return SPELLS[spellID] and SPELLS[spellID].rank end,
            GetSpellTexture = function(spellID) return spellID + 1000 end,
        }
        env.GameTooltipTextRight1 = env.UIParent:CreateFontString()
        env.GameTooltip.SetSpellByID = function(tooltip, spellID)
            tooltip.spellID = spellID
            tooltip:SetText(env.C_Spell.GetSpellName(spellID))
            tooltip.lines = { "Full description for " .. spellID }
            env.GameTooltipTextRight1:SetText("")
            env.GameTooltipTextRight1:Hide()
        end
        env.GetCursorPosition = function() return 0, 0 end
        env.GetCursorInfo = function()
            if t.cursorSpell then return "spell", 1, nil, t.cursorSpell end
        end
        env.ClearCursor = function() t.cursorSpell = nil end
    end)
    ns.KeyText = tostring
    ns.db.profile.clickcasting = { enabled = true }
    ui:load("Modules/ClickCasting.lua", ns)
    ui:load("Settings/Pages/ClickCasting.lua", ns)
    ui:load("Settings/PadNav.lua", ns)
    ui:load("Settings/Panel.lua", ns)
    ui:load("Settings/ClickCastingEditor.lua", ns)
    ns.SettingsPanel:Open("cc", "settings")

    t.ui, t.ns = ui, ns
    t.host = assert(ui:find(function(widget) return widget.bindingCells and widget:IsShown() end),
        "the Click Casting tab builds its editor")
    t.info = assert(t.host.infoPanel, "the Click Casting editor uses the right Info Panel")
    t.tooltip = assert(ui:find(function(widget) return widget:GetName() == "GameTooltip" end),
        "the fixture provides Blizzard's game tooltip")
    t.host:SetWidth(900)
    t.host:RunScript("OnSizeChanged")
    t.cc = ns.ClickCasting
    return t
end

-- the grid cell for one binding (not its place in the grid: rows can be added)
local function Cell(t, button, modifier)
    for _, cell in ipairs(t.host.bindingCells) do
        if cell.binding.button == button and cell.binding.modifier == modifier then return cell end
    end
end

local function SpellButton(t, name)
    for _, button in ipairs(t.host.spellButtons) do
        if button:IsShown() and button.group and button.group.name == name then return button end
    end
end

local function RankButton(t, value)
    for _, button in ipairs(t.host.rankButtons) do
        if button:IsShown() and button.choice and button.choice.value == value then return button end
    end
end

local function ShownRankButtons(t)
    local count = 0
    for _, button in ipairs(t.host.rankButtons) do
        if button:IsShown() then count = count + 1 end
    end
    return count
end

local function Contains(text, part) return (text or ""):find(part, 1, true) ~= nil end

local cases = {}
local function case(name, fn) cases[#cases + 1] = { name = name, fn = fn } end

case("the navigation entry and Info Panel show the category icon", function()
    local t = NewEditor()
    local nav = assert(t.ui:find(function(widget)
        return widget.dot and widget.text and widget.text:GetText() == "Click Casting"
    end), "the Click Casting navigation entry exists")
    assert(nav.dot:IsShown() and nav.dot:GetTexture() == t.ns.Settings.modules.cc.navIcon)
    assert(t.info:IsShown() and t.info.categoryIcon == nil, "the Info Panel has no header of its own")
end)

case("the selected binding sits in its own box below the text box", function()
    local t = NewEditor()
    assert(t.info.summaryBox and t.info.savedHelp:GetParent() == t.info.summaryBox
        and t.info.savedHelp:GetText() == "Bindings auto-save per character.")
    assert(t.info.summaryBox:GetHeight() == 78)
end)

case("the grid holds twelve slots in left, middle, right column order", function()
    local t = NewEditor()
    assert(#t.host.bindingCells == 12)
    assert(t.host.mouseHeaders[1]:GetText() == "Left Click"
        and t.host.mouseHeaders[2]:GetText() == "Middle Click"
        and t.host.mouseHeaders[3]:GetText() == "Right Click")
    assert(t.host.grid:GetParent() == t.host.assignmentPanel)
end)

case("the No Key row comes first and names plain clicks", function()
    local t = NewEditor()
    assert(t.host.modifierLabels[1].Text:GetText() == "No Key")
    assert(t.host.bindingCells[1].binding.modifier == "none")
    t.cc.SetSpell("2", "none", 103)
    Cell(t, "2", "none"):RunScript("OnEnter")
    assert(t.info.title:GetText() == "Right Click")
    Cell(t, "2", "none"):RunScript("OnLeave")
    Cell(t, "2", "none"):Click()
    assert(Contains(t.host.spellHeading:GetText(), "Right Click"))
end)

case("empty plain Left and Right slots show their default action", function()
    local t = NewEditor()
    assert(Cell(t, "1", "none").AssignmentText:GetText() == "Target Unit (Default)")
    assert(Cell(t, "2", "none").AssignmentText:GetText() == "Open Menu (Default)")
    assert(Cell(t, "3", "none").AssignmentText:GetText() == "Unbound", "middle click has no default")
    assert(Cell(t, "1", "shift").AssignmentText:GetText() == "Unbound")
end)

case("an empty plain slot notes the default a spell would override", function()
    local t = NewEditor()
    Cell(t, "2", "none"):RunScript("OnEnter")
    local text = t.info.desc:GetText()
    assert(Contains(text, "Default action: Open Menu. Binding a spell here overrides it."))
    assert(not Contains(text, "|T"), "no warning icon while the default still works")
end)

case("a bound plain slot warns exactly what is lost and how to restore it", function()
    local t = NewEditor()
    t.cc.SetSpell("1", "none", 103)
    t.ns.ClickCastingEditor.Refresh(t.host)
    Cell(t, "1", "none"):RunScript("OnEnter")
    local text = t.info.desc:GetText()
    assert(text:find("^|TInterface\\DialogFrame\\UI%-Dialog%-Icon%-AlertNew:16:16|t "),
        "the warning leads, with the slot's warning icon")
    assert(Contains(text, "The default action, Target Unit, is overridden. Choose None or right-click the slot to restore it."))
end)

case("modified slots have no default to warn about, and spells name what they replace", function()
    local t = NewEditor()
    Cell(t, "1", "shift"):RunScript("OnEnter")
    assert(not Contains(t.info.desc:GetText(), "Default action"), "modified slots have no default")
    Cell(t, "1", "shift"):RunScript("OnLeave")
    Cell(t, "1", "none"):Click()
    SpellButton(t, "Renew"):RunScript("OnEnter")
    assert(Contains(t.info.desc:GetText(), "Replaces Target Unit."))
end)

case("a spell on a plain Left or Right click shows a warning icon", function()
    local t = NewEditor()
    t.cc.SetSpell("1", "none", 103)
    t.cc.SetSpell("3", "none", 103)
    t.cc.SetSpell("1", "shift", 103)
    t.ns.ClickCastingEditor.Refresh(t.host)
    assert(Cell(t, "1", "none").Warning:IsShown(), "the default target is replaced")
    assert(not Cell(t, "2", "none").Warning:IsShown(), "an empty slot keeps its default")
    assert(not Cell(t, "3", "none").Warning:IsShown(), "middle click has no default")
    assert(not Cell(t, "1", "shift").Warning:IsShown(), "modified clicks have no default")
    t.cc.SetSpell("1", "none", nil)
    t.ns.ClickCastingEditor.Refresh(t.host)
    assert(not Cell(t, "1", "none").Warning:IsShown(), "unbinding gives the default back")
end)

case("spells are grouped by spellbook tab in spellbook order", function()
    local t = NewEditor()
    local groups = t.host.visibleSpellGroups
    assert(#groups == 7, "the four default actions, then one entry per spell with ranks folded together")
    assert(groups[5].name == "Renew" and groups[6].name == "Flash Heal" and groups[7].name == "Aura",
        "Restoration's spells in book order, then Balance's")
    assert(t.host.tabHeaders[2]:IsShown() and t.host.tabHeaders[2]:GetText() == "Restoration"
        and t.host.tabHeaders[3]:IsShown() and t.host.tabHeaders[3]:GetText() == "Balance")
    local renew = SpellButton(t, "Renew")
    assert(renew.Icon:IsShown() and not renew.Text:IsShown(), "spell choices stay icon-only")
end)

case("default actions sit first under General and can be assigned to a slot", function()
    local t = NewEditor()
    assert(t.host.tabHeaders[1]:GetText() == "General")
    local menu = SpellButton(t, "Open Menu")
    assert(menu and menu.group.line == 0)
    menu:Click()
    assert(t.cc.GetSpell("1", "shift") == "action:menu")
    assert(Cell(t, "1", "shift").AssignmentText:GetText() == "Open Menu")
    assert(t.host.selectedStrip.Name:GetText() == "Open Menu" and ShownRankButtons(t) == 0)
end)

case("hovering a default action explains what it does", function()
    local t = NewEditor()
    SpellButton(t, "Target Unit"):RunScript("OnEnter")
    assert(Contains(t.info.title:GetText(), "Target Unit") and t.info.meta:GetText() == "General")
    assert(Contains(t.info.desc:GetText(), "Targets the unit you click."))
end)

case("the Info Panel always shows How It Works, with the hover area empty at rest", function()
    local t = NewEditor()
    assert(t.info.howHeading:GetText() == "How It Works")
    assert(Contains(t.info.howText:GetText(), "binding slot"))
    assert(t.info.howText:IsShown() and not t.info.title:IsShown() and not t.info.tip:IsShown())
end)

case("hovering a slot describes it, leaving empties the hover area", function()
    local t = NewEditor()
    t.cc.SetSpell("3", "ctrl", 103)
    Cell(t, "3", "ctrl"):RunScript("OnEnter")
    assert(t.info.title:IsShown() and t.info.title:GetText() == "Control + Middle Click")
    assert(not t.info.meta:IsShown(), "the slot's own spell is not repeated")
    assert(Contains(t.info.tip:GetText(), "Right-click"), "a bound slot mentions right-click to unbind")
    assert(not t.info.howHeading:IsShown() and not t.info.howText:IsShown(),
        "the hovered slot replaces How It Works")
    Cell(t, "3", "ctrl"):RunScript("OnLeave")
    assert(not t.info.title:IsShown() and t.info.howText:IsShown())
end)

case("hovering a spell says which slot it goes to and what it replaces", function()
    local t = NewEditor()
    Cell(t, "1", "shift"):Click()
    t.cc.SetSpell("1", "shift", 103)
    Cell(t, "1", "shift"):Click()
    local renew = SpellButton(t, "Renew")
    renew:RunScript("OnEnter")
    assert(Contains(t.info.title:GetText(), "Renew"))
    assert(Contains(t.info.meta:GetText(), "Restoration") and Contains(t.info.meta:GetText(), "2 ranks learned"))
    assert(Contains(t.info.desc:GetText(), "Click to assign it to the selected slot.")
        and Contains(t.info.desc:GetText(), "Replaces Flash Heal."))
    assert(t.tooltip:IsShown() and t.tooltip.spellID == 102
        and t.tooltip.lines[2] == "Highest Rank"
        and t.env.GameTooltipTextRight1:GetText() == "Rank 3",
        "Blizzard's spell tooltip still shows the highest rank")
    renew:RunScript("OnLeave")
    assert(not t.tooltip:IsShown() and not t.info.title:IsShown())
end)

case("hovering None and Reset All explains them", function()
    local t = NewEditor()
    t.host.noneButton:RunScript("OnEnter")
    assert(t.info.title:GetText() == "None (Unbind)"
        and t.info.desc:GetText() == "Unbinds the selected slot.")
    t.host.noneButton:RunScript("OnLeave")
    t.host.resetAll:RunScript("OnEnter")
    assert(t.info.title:GetText() == "Reset All Slots" and not t.info.meta:IsShown())
end)

case("choosing a ranked spell marks it clearly and offers its ranks", function()
    local t = NewEditor()
    local renew = SpellButton(t, "Renew")
    renew:Click()
    assert(t.cc.GetSpell("1", "shift") == "highest:Renew")
    assert(renew.Ring:IsShown() and renew.Glow:IsShown() and not renew.dimmed,
        "the chosen icon has a gold ring and glow")
    assert(SpellButton(t, "Flash Heal").dimmed and SpellButton(t, "Aura").dimmed,
        "the other icons are dimmed")
    assert(t.host.selectedStrip.Name:GetText() == "Renew" and t.host.selectedStrip.Icon:IsShown())
    assert(ShownRankButtons(t) == 3 and RankButton(t, "highest:Renew").isSelected)
    assert(Cell(t, "1", "shift").AssignmentDetail:GetText() == "Highest Rank")
    assert(t.host.selectedStrip.Sub:GetText() == "Highest Rank")
    assert(Contains(t.host.spellHeading:GetText(), "Shift + Left Click"))
end)

case("an unbound slot dims nothing and shows the empty spell strip", function()
    local t = NewEditor()
    for _, button in ipairs(t.host.spellButtons) do
        assert(not button.dimmed and not button.Ring:IsShown())
    end
    assert(t.host.noneButton.isSelected)
    assert(t.host.selectedStrip.Name:GetText() == "No Spell" and not t.host.selectedStrip.Icon:IsShown())
    assert(ShownRankButtons(t) == 0)
end)

case("choosing a rank updates the slot, its cell and the summary", function()
    local t = NewEditor()
    SpellButton(t, "Renew"):Click()
    local rankTwo = RankButton(t, 101)
    rankTwo:RunScript("OnEnter")
    assert(t.tooltip.spellID == 101 and t.env.GameTooltipTextRight1:GetText() == "Rank 2")
    assert(Contains(t.info.title:GetText(), "Renew - Rank 2")
        and Contains(t.info.desc:GetText(), "Always casts this rank"))
    rankTwo:RunScript("OnLeave")
    rankTwo:Click()
    assert(t.cc.GetSpell("1", "shift") == 101)
    assert(Cell(t, "1", "shift").AssignmentText:GetText() == "Renew"
        and Cell(t, "1", "shift").AssignmentDetail:GetText() == "Rank 2")
    assert(t.host.selectedStrip.Sub:GetText() == "Rank 2")
end)

case("a spell bound to another slot carries a pip", function()
    local t = NewEditor()
    t.cc.SetSpell("2", "alt", 103)
    t.ns.ClickCastingEditor.Refresh(t.host)
    assert(SpellButton(t, "Flash Heal").UsedPip:IsShown())
    assert(not SpellButton(t, "Renew").UsedPip:IsShown())
    SpellButton(t, "Flash Heal"):RunScript("OnEnter")
    assert(Contains(t.info.desc:GetText(), "Also bound to Alt + Right Click."))
end)

case("empty slots read Unbound and invite assignment on hover", function()
    local t = NewEditor()
    local cell = Cell(t, "1", "ctrl")
    assert(not cell.Icon:IsShown() and cell.AssignmentText:GetText() == "Unbound")
    cell:RunScript("OnEnter")
    assert(cell.AssignmentText:GetText() == "+ Assign")
    cell:RunScript("OnLeave")
    assert(cell.AssignmentText:GetText() == "Unbound")
end)

case("the selected slot glows once it holds a spell", function()
    local t = NewEditor()
    local cell = Cell(t, "1", "shift")
    assert(cell.ActiveFill:IsShown() and not cell.IconGlow:IsShown())
    SpellButton(t, "Flash Heal"):Click()
    assert(cell.IconGlow:IsShown() and cell.Icon:IsShown())
    assert(not Cell(t, "3", "shift").IconGlow:IsShown())
end)

case("right-clicking a slot unbinds it without moving the selection", function()
    local t = NewEditor()
    t.cc.SetSpell("3", "shift", 103)
    Cell(t, "3", "shift"):Click("RightButton")
    assert(t.cc.GetSpell("3", "shift") == nil)
    assert(Cell(t, "1", "shift").ActiveFill:IsShown() and not Cell(t, "3", "shift").ActiveFill:IsShown())
end)

case("None unbinds the selected slot", function()
    local t = NewEditor()
    SpellButton(t, "Renew"):Click()
    t.host.noneButton:Click()
    assert(t.cc.GetSpell("1", "shift") == nil and ShownRankButtons(t) == 0 and t.host.noneButton.isSelected)
end)

case("dragging a rank onto another slot assigns it there", function()
    local t = NewEditor()
    SpellButton(t, "Renew"):Click()
    local target = Cell(t, "3", "shift")
    target.mouseOver = true
    local rank = RankButton(t, "highest:Renew")
    rank:RunScript("OnDragStart")
    rank:RunScript("OnDragStop")
    target.mouseOver = false
    assert(t.cc.GetSpell(target.binding.button, "shift") == "highest:Renew"
        and target.AssignmentDetail:GetText() == "Highest Rank")
end)

case("dropping a spell from Blizzard's spellbook assigns it", function()
    local t = NewEditor()
    t.cursorSpell = 103
    local cell = Cell(t, "2", "shift")
    cell:RunScript("OnReceiveDrag")
    assert(t.cc.GetSpell(cell.binding.button, "shift") == 103 and t.cursorSpell == nil)
end)

case("Reset All Slots clears every combination", function()
    local t = NewEditor()
    t.cc.SetSpell("1", "shift", 101)
    t.cc.SetSpell("2", "ctrl", "highest:Renew")
    t.cc.SetSpell("3", "none", 103)
    t.host.resetAll:Click()
    for _, mouse in ipairs({ "1", "2", "3" }) do
        for _, modifier in ipairs({ "none", "shift", "ctrl", "alt" }) do
            assert(t.cc.GetSpell(mouse, modifier) == nil)
        end
    end
end)

local failed = 0
for _, c in ipairs(cases) do
    local ok, err = pcall(c.fn)
    if not ok then
        failed = failed + 1
        print("FAIL: " .. c.name .. "\n  " .. tostring(err))
    end
end
if failed > 0 then error(failed .. " click-casting editor case(s) failed", 0) end
print("PASS: click-casting editor (" .. #cases .. " cases)")

do -- the Party tab is locked to the shared bindings until its switch is on
    local t = NewEditor()
    t.cc.SetSpell("1", "shift", 103)
    t.ns.SettingsPanel:Open("cc", "party")
    local party = assert(t.ui:find(function(widget) return widget.scope == "party" and widget:IsShown() end),
        "the Party tab builds its own editor")
    assert(party.shield:IsShown() and not party.overrideSwitch:GetChecked(), "locked while the override is off")
    party.overrideSwitch:SetChecked(true)
    party.overrideSwitch:RunScript("OnClick")
    assert(t.cc.IsOverridden("party") and not party.shield:IsShown(), "the switch unlocks the editor")
    assert(t.cc.GetSpell("1", "shift", "party") == 103, "it starts from the shared bindings")
end
