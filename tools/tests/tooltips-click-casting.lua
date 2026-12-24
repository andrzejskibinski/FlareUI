-- Tooltips > Show Click Casting: a click-casting unit frame's tooltip lists the bindings of the one
-- modifier held, and is built again when a modifier is pressed or let go
local ui = dofile("tools/tests/fixtures/settings-ui.lua").new()
local env = ui.env
local tip = env.GameTooltip
local function noop() end

env.issecretvalue = function() return false end
local secret = false
env.canaccessvalue = function() return not secret end
env.NORMAL_FONT_COLOR = env.CreateColor(1, 0.82, 0, 1)
env.UnitExists = function(unit) return unit == "party1" end
env.UnitName = function() return "Frost" end
env.UnitClass = function() return "Priest", "PRIEST" end
env.UnitIsPlayer = function() return true end
env.GetGuildInfo = function() return nil end
env.UnitIsUnit = function() return false end
env.UnitReaction = function() return 5 end
env.UnitClassification = function() return "normal" end
env.UnitAffectingCombat = function() return false end
local dead = false
env.UnitIsDeadOrGhost = function() return dead end
env.C_ClassColor = { GetClassColor = function() return env.CreateColor(1, 1, 1, 1) end }
env.WorldFrame = env.CreateFrame("Frame", "WorldFrame", env.UIParent)
env.WorldFrame.IsMouseMotionFocus = function() return false end
env.GameTooltipStatusBar = env.CreateFrame("StatusBar", "GameTooltipStatusBar", tip)
env.GameTooltipDefaultContainer = env.CreateFrame("Frame", "GameTooltipDefaultContainer", env.UIParent)
env.ItemRefTooltip = env.CreateFrame("GameTooltip", "ItemRefTooltip", env.UIParent)
for _, name in ipairs({ "GameTooltipHeaderText", "GameTooltipText", "GameTooltipTextSmall" }) do env.CreateFont(name) end

local Widget = getmetatable(tip)
function Widget:GetPadding() return 0, 0, 0, 0 end
function Widget:SetPadding() end
function Widget:SetOwner(owner) self.owner = owner end
function Widget:GetUnit() return "Frost", "party1" end
function Widget:NumLines() return 0 end
function Widget:IsTooltipType() return false end
function Widget:AddDoubleLine(left, right) self:AddLine(left .. " | " .. right) end

local kinds = { Unit = 1, Item = 2, Spell = 3, UnitAura = 4 }
local callbacks = {}
env.Enum = { TooltipDataType = kinds, TooltipDataLineType = {}, ItemClass = { Armor = 4, Weapon = 2 } }
env.TooltipUtil = { GetDisplayedUnit = function() return "Frost", "party1" end }
env.TooltipDataProcessor = {
    AllTypes = "all",
    AddTooltipPostCall = function(kind, callback) callbacks[kind] = callback end,
}
env.GameTooltip_SetDefaultAnchor = noop
env.SharedTooltip_SetBackdropStyle = noop
env.EventUtil = { ContinueOnAddOnLoaded = noop }
env.GetCVar = function() return "1" end
env.SetCVar = noop
env.LibStub = function() return { Fetch = function(_, _, value) return value end } end

env.C_ClickBindings = { CanSpellBeClickBound = function() return true end }
env.C_Spell = {
    GetSpellName = function(id) return ({ [2061] = "Flash Heal", [139] = "Renew" })[id] end,
    GetSpellSubtext = function(id) return id == 139 and "Rank 3" or nil end,
    GetSpellTexture = function(id) return id == "Power Word: Shield" and 135940 or 135907 end,
}
env.Enum.SpellBookSpellBank = { Player = 1 }
env.Enum.SpellBookItemType = { FutureSpell = 99 }
env.C_SpellBook = {
    GetNumSpellBookSkillLines = function() return 1 end,
    GetSpellBookSkillLineInfo = function() return { numSpellBookItems = 0, itemIndexOffset = 0 } end,
}

local character = {
    clickCasting = { ["1"] = { shift = 2061, ctrl = "highest:Power Word: Shield" }, ["2"] = { shift = 139 }, ["3"] = { shift = "action:focus" } },
}
local db = { enabled = true, showClickCasting = true, hideHealthBar = true }
local ns = {
    L = setmetatable({}, { __index = function(_, key) return key end }), modules = {},
    db = { profile = { tooltips = db, clickcasting = { enabled = true } } },
    PALETTE = { ground = { 0.15, 0.1, 0.06 } }, BORDER_COLOR = env.CreateColor(0.8, 0.6, 0.34, 1),
    CharDB = function() return character end,
    Tweaks = { ForcedCVars = function() return {} end },
    auraTipKind = {}, IsGamepadUI = function() return false end,
    BorderEdgeSize = function(_, size) return size end,
    GetFontPath = function(face) return face end,
    SetFontObjectFace = noop, ApplyShadow = noop,
    LevelDifficultyColor = function() return env.CreateColor(1, 1, 1, 1) end,
}
ui:load("Modules/ClickCasting.lua", ns)
ui:load("Modules/Tooltips.lua", ns)
ns.Tooltips:Init()

local partyFrame = env.CreateFrame("Button", "FlarePartyFrame1", env.UIParent)
partyFrame:SetAttribute("unit", "party1")
ns.ClickCasting.RegisterFrame(partyFrame)
local plainFrame = env.CreateFrame("Button", "SomeOtherFrame", env.UIParent)

local function hover(owner, modifiers)
    ui.shift, ui.control, ui.alt = modifiers.shift, modifiers.ctrl, modifiers.alt
    tip.lines = {}
    tip:SetOwner(owner)
    tip:Show()
    callbacks[kinds.Unit](tip)
    return tip.lines
end

do -- Shift held: each button's Shift binding, in Left, Middle, Right order
    local lines = hover(partyFrame, { shift = true })
    assert(#lines == 3, "one line per bound button")
    assert(lines[1] == "Shift + Left Click | |T135907:0|t Flash Heal")
    assert(lines[2]:find("^Shift %+ Middle Click | |T.-|t Set Focus$"))
    assert(lines[3] == "Shift + Right Click | |T135907:0|t Renew (Rank 3)")
end

do -- a highest-rank binding shows the spell's name
    local lines = hover(partyFrame, { ctrl = true })
    assert(#lines == 1 and lines[1] == "Control + Left Click | |T135940:0|t Power Word: Shield")
end

do -- no modifier, two modifiers, or a modifier with nothing bound: no lines
    assert(#hover(partyFrame, {}) == 0)
    assert(#hover(partyFrame, { shift = true, ctrl = true }) == 0)
    assert(#hover(partyFrame, { alt = true }) == 0)
end

do -- only click-casting frames, only with the option and the Click Casting module on
    assert(#hover(plainFrame, { shift = true }) == 0)
    db.showClickCasting = false
    assert(#hover(partyFrame, { shift = true }) == 0)
    db.showClickCasting = true
    ns.db.profile.clickcasting.enabled = false
    assert(#hover(partyFrame, { shift = true }) == 0)
    ns.db.profile.clickcasting.enabled = true
end

do -- a modifier pressed over a click-casting frame builds the tooltip again
    local watch = assert(ui:find(function(w) return w.events and w.events.MODIFIER_STATE_CHANGED end))
    local refreshed = 0
    tip.RefreshData = function() refreshed = refreshed + 1 end
    hover(partyFrame, {})
    watch:RunScript("OnEvent", "MODIFIER_STATE_CHANGED")
    assert(refreshed == 1)
    hover(plainFrame, {})
    watch:RunScript("OnEvent", "MODIFIER_STATE_CHANGED")
    assert(refreshed == 1, "other tooltips are left alone")
    db.showClickCasting = false
    hover(partyFrame, {})
    watch:RunScript("OnEvent", "MODIFIER_STATE_CHANGED")
    assert(refreshed == 1, "nothing is rebuilt with the option off")
    db.showClickCasting = true
    tip:Hide()
    watch:RunScript("OnEvent", "MODIFIER_STATE_CHANGED")
    assert(refreshed == 1, "a hidden tooltip is not rebuilt")
    tip.RefreshData = nil
end

-- Resurrection tab: the resurrect click joins its slot's lines; a plain one shows only over the dead
env.Enum.SpellBookSpellBank = { Player = 1 }
env.Enum.SpellBookItemType = { FutureSpell = 99 }
env.C_Spell.GetSpellName = function(id) return ({ [2061] = "Flash Heal", [139] = "Renew", [2006] = "Resurrection" })[id] end
env.C_SpellBook.GetSpellBookSkillLineInfo = function() return { numSpellBookItems = 1, itemIndexOffset = 0 } end
env.C_SpellBook.GetSpellBookItemInfo = function() return { spellID = 2006 } end

do -- a Shift slot: after that click's binding
    ns.db.profile.clickcasting.resurrect = { enabled = true, button = "1", shift = "highest" }
    local lines = hover(partyFrame, { shift = true })
    assert(#lines == 4, "the resurrect line is added")
    assert(lines[2] == "Shift + Left Click | |T135907:0|t Resurrection (Dead Allies)", lines[2])
end

do -- a plain slot: no key held, over a dead unit only, and only the resurrect line
    ns.db.profile.clickcasting.resurrect = { enabled = true, button = "1", none = "highest" }
    assert(#hover(partyFrame, {}) == 0, "nothing over the living")
    dead = true
    local lines = hover(partyFrame, {})
    assert(#lines == 1 and lines[1] == "Left Click | |T135907:0|t Resurrection (Dead Allies)", lines[1])
    secret = true
    assert(#hover(partyFrame, {}) == 0, "a secret dead state shows nothing")
    secret = false
    dead = false
    ns.db.profile.clickcasting.resurrect = nil
end

print("PASS: tooltip click-casting lines")
