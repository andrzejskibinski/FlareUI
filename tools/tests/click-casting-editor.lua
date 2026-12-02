local setup = dofile("tools/tests/fixtures/settings-addon.lua")
local character
local cursorSpell
local ui, ns = setup(function(state, addon)
    local env = state.env
    character = {}
    addon.CharDB = function() return character end
    env.Enum.SpellBookSpellBank = { Player = 1 }
    env.Enum.SpellBookItemType = { FutureSpell = 99 }
    env.C_ClickBindings = { CanSpellBeClickBound = function() return true end }
    env.C_SpellBook = {
        GetNumSpellBookSkillLines = function() return 1 end,
        GetSpellBookSkillLineInfo = function()
            return { numSpellBookItems = 3, itemIndexOffset = 0 }
        end,
        GetSpellBookItemInfo = function(index)
            return { spellID = ({ 101, 102, 103 })[index] }
        end,
    }
    env.C_Spell = {
        GetSpellName = function(spellID)
            return ({ [101] = "Renew", [102] = "Renew", [103] = "Flash Heal" })[spellID]
        end,
        GetSpellSubtext = function(spellID)
            return spellID == 101 and "Rank 2" or spellID == 102 and "Rank 3" or nil
        end,
        GetSpellTexture = function(spellID) return spellID + 1000 end,
    }
    env.GetCursorPosition = function() return 0, 0 end
    env.GetCursorInfo = function()
        if cursorSpell then return "spell", 1, nil, cursorSpell end
    end
    env.ClearCursor = function() cursorSpell = nil end
end)

ns.KeyText = tostring
ns.db.profile.clickcasting = { enabled = true }
ui:load("Modules/ClickCasting.lua", ns)
ui:load("Settings/Pages/ClickCasting.lua", ns)
ui:load("Settings/PadNav.lua", ns)
ui:load("Settings/Panel.lua", ns)
ui:load("Settings/ClickCastingEditor.lua", ns)
ns.SettingsPanel:Open("cc", "settings")

local host = assert(ui:find(function(widget) return widget.bindingCells and widget:IsShown() end),
    "the Click Casting tab builds its stacked editor")
local gameTooltip = assert(ui:find(function(widget) return widget:GetName() == "GameTooltip" end),
    "the fixture provides Blizzard's game tooltip")
host:SetWidth(900)
host:RunScript("OnSizeChanged")
assert(#host.bindingCells == 9, "all nine bindings remain together above the spell controls")
assert(#host.visibleSpellGroups == 2,
    "the spell list groups learned ranks under one entry per spell")

local firstBinding, secondBinding = host.bindingCells[1], host.bindingCells[2]
firstBinding:Click()
assert(host.bindingBadgeText:GetText() == "Shift + Left Click",
    "the spell section identifies the selected binding")

local function FindSpellButton(name)
    for _, button in ipairs(host.spellButtons) do
        if button:IsShown() and button.group and button.group.name == name then return button end
    end
end

local function FindRankButton(value)
    for _, button in ipairs(host.rankButtons) do
        if button:IsShown() and button.choice and button.choice.value == value then return button end
    end
end

local function DragRank(value, target)
    local button = FindRankButton(value)
    if not button then return false end
    for _, cell in ipairs(host.bindingCells) do cell.mouseOver = false end
    target.mouseOver = true
    button:RunScript("OnDragStart")
    button:RunScript("OnDragStop")
    target.mouseOver = false
    return true
end

host.searchBox:SetText("Renew")
assert(#host.visibleSpellGroups == 1 and host.visibleSpellGroups[1].name == "Renew",
    "search filters the spell list without splitting ranks into separate entries")
assert(not host.rankPanel:IsShown(), "an unbound slot has no rank panel until a spell is chosen")

local renewButton = FindSpellButton("Renew")
assert(renewButton, "the spell list contains one button for the ranked spell")
assert(renewButton.Icon:IsShown() and not renewButton.Text:IsShown(),
    "spell choices display icons without name labels")
renewButton:RunScript("OnEnter")
assert(gameTooltip:IsShown() and gameTooltip:GetText() == "Renew",
    "hovering an icon reveals the spell name")
renewButton:RunScript("OnLeave")
assert(not gameTooltip:IsShown(), "leaving an icon hides its tooltip")
renewButton:Click()
assert(ns.ClickCasting.GetSpell("1", "shift") == "highest:Renew"
    and host.rankPanel:IsShown()
    and firstBinding.AssignmentDetail:GetText() == "Highest Rank",
    "selecting a ranked spell assigns its highest rank and reveals rank choices")

local rankTwo = FindRankButton(101)
assert(rankTwo, "the rank panel offers each learned explicit rank")
rankTwo:Click()
assert(ns.ClickCasting.GetSpell("1", "shift") == 101
    and firstBinding.AssignmentText:GetText() == "Renew"
    and firstBinding.AssignmentDetail:GetText() == "Rank 2",
    "choosing a rank immediately updates the selected slot")

assert(DragRank("highest:Renew", secondBinding),
    "the rank panel supports dragging a rank directly onto another slot")
assert(ns.ClickCasting.GetSpell("2", "shift") == "highest:Renew"
    and secondBinding.AssignmentDetail:GetText() == "Highest Rank",
    "dragging a rank applies it to the cell under the pointer")

host.noneButton:Click()
assert(ns.ClickCasting.GetSpell("2", "shift") == nil
    and not host.rankPanel:IsShown()
    and host.noneButton.isSelected,
    "None unbinds the selected slot and hides the rank panel")

host.searchBox:SetText("flash")
assert(#host.visibleSpellGroups == 1 and host.visibleSpellGroups[1].name == "Flash Heal",
    "spell search remains usable after switching slots")
FindSpellButton("Flash Heal"):Click()
assert(ns.ClickCasting.GetSpell("2", "shift") == 103
    and not host.rankPanel:IsShown(),
    "a spell without ranks assigns directly and does not show an empty rank section")

cursorSpell = 103
host.bindingCells[3]:RunScript("OnReceiveDrag")
assert(ns.ClickCasting.GetSpell("3", "shift") == 103 and cursorSpell == nil,
    "dropping a spell directly from Blizzard's spellbook assigns it and clears the cursor")

host.searchBox:SetText("no matching spell")
assert(host.empty:IsShown(), "an empty search explains that no spells match")

ns.ClickCasting.SetSpell("1", "shift", 101)
ns.ClickCasting.SetSpell("2", "ctrl", "highest:Renew")
host.resetAll:Click()
for _, mouse in ipairs({ "1", "2", "3" }) do
    for _, modifier in ipairs({ "shift", "ctrl", "alt" }) do
        assert(ns.ClickCasting.GetSpell(mouse, modifier) == nil,
            "Reset All Slots clears every mouse and modifier combination")
    end
end

print("PASS: click-casting stacked spell selection, ranks, and drag-and-drop")
