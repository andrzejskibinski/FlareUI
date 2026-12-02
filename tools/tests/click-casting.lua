local setup = dofile("tools/tests/fixtures/settings-addon.lua")

local function makeAddon(enabled)
    local character = {}
    local ui, ns = setup(function(ui, ns)
        local env = ui.env
        ns.CharDB = function() return character end
        env.Enum.SpellBookSpellBank = { Player = 1 }
        env.Enum.SpellBookItemType = { FutureSpell = 99 }
        env.C_ClickBindings = {
            CanSpellBeClickBound = function(spellID) return spellID == 101 or spellID == 104 or spellID == 105 end,
        }
        local higherRankLearned = false
        env.C_SpellBook = {
            GetNumSpellBookSkillLines = function() return 3 end,
            GetSpellBookSkillLineInfo = function(line)
                if line == 1 then return { numSpellBookItems = 5, itemIndexOffset = 0 } end
                if line == 2 then return { numSpellBookItems = 1, itemIndexOffset = 5, shouldHide = true } end
                return { numSpellBookItems = 1, itemIndexOffset = 6, offSpecID = 2 }
            end,
            GetSpellBookItemInfo = function(slot)
                local items = {
                    { spellID = 101 }, { spellID = 102, isPassive = true },
                    { spellID = 103, itemType = 99 }, { spellID = 104 },
                    { spellID = 101 }, { spellID = 104 }, { spellID = 104 },
                }
                if slot == 5 and higherRankLearned then return { spellID = 105 } end
                return items[slot]
            end,
        }
        env.C_Spell = {
            GetSpellName = function(spellID)
                return ({ [101] = "Renew", [104] = "Flash Heal", [105] = "Renew" })[spellID]
            end,
            GetSpellSubtext = function(spellID)
                if spellID == 101 then return "Rank 2" end
                if spellID == 105 then return "Rank 3" end
            end,
            GetSpellTexture = function(spellID) return spellID + 1000 end,
        }
        ui.learnHigherRank = function() higherRankLearned = true end
    end)
    ns.db.profile.clickcasting = { enabled = enabled ~= false }
    ui:load("Modules/ClickCasting.lua", ns)
    return ui, ns, character, ui.learnHigherRank
end

do
    local ui, ns, character = makeAddon()
    character.clickCasting = { shift = 101, ctrl = 104, alt = 101 }
    local frame = { attributes = { ["alt-type2"] = "macro", ["alt-spell2"] = "Test" } }
    function frame:SetAttribute(key, value) self.attributes[key] = value end
    ns.ClickCasting.RegisterFrame(frame)
    assert(next(character.clickCasting["1"]) == nil and next(character.clickCasting["2"]) == nil
        and next(character.clickCasting["3"]) == nil, "old shared assignments are cleared")
    assert(frame.attributes["alt-type2"] == "macro" and frame.attributes["alt-spell2"] == "Test",
        "unassigned modifiers leave other frame actions alone")

    ns.ClickCasting.SetSpell("1", "shift", 101)
    ns.ClickCasting.SetSpell("1", "ctrl", 104)
    ns.ClickCasting.SetSpell("2", "shift", 104)
    ns.ClickCasting.SetSpell("2", "alt", 101)
    ns.ClickCasting.SetSpell("3", "ctrl", 101)
    ns.ClickCasting.SetSpell("3", "alt", 104)
    assert(ns.ClickCasting.GetSpell("1", "shift") == 101
        and ns.ClickCasting.GetSpell("2", "shift") == 104
        and ns.ClickCasting.GetSpell("3", "shift") == nil, "each mouse button has independent modifier assignments")
    assert(frame.attributes["shift-type1"] == "spell" and frame.attributes["shift-spell1"] == 101)
    assert(frame.attributes["ctrl-type1"] == "spell" and frame.attributes["ctrl-spell1"] == 104)
    assert(frame.attributes["shift-type2"] == "spell" and frame.attributes["shift-spell2"] == 104)
    assert(frame.attributes["alt-type2"] == "spell" and frame.attributes["alt-spell2"] == 101)
    assert(frame.attributes["ctrl-type3"] == "spell" and frame.attributes["ctrl-spell3"] == 101)
    assert(frame.attributes["alt-type3"] == "spell" and frame.attributes["alt-spell3"] == 104)

    ui.combat = true
    ns.ClickCasting.SetSpell("1", "shift", 104)
    assert(frame.attributes["shift-spell1"] == 101, "secure attributes wait until combat ends")
    ui.combat = false
    ui:emit("PLAYER_REGEN_ENABLED")
    assert(frame.attributes["shift-spell1"] == 104, "pending assignments apply after combat")

    ns.ClickCasting.SetSpell("1", "shift", 0)
    assert(ns.ClickCasting.GetSpell("1", "shift") == nil
        and frame.attributes["shift-type1"] == nil and frame.attributes["shift-spell1"] == nil,
        "clearing one button restores its default click action")
    assert(frame.attributes["shift-spell2"] == 104, "clearing one button leaves other assignments intact")
end

do -- plain Left and Right have a default action; modified and middle clicks have none
    local _, ns = makeAddon()
    assert(ns.ClickCasting.DefaultAction("1", "none").id == "target")
    assert(ns.ClickCasting.DefaultAction("2", "none").id == "menu")
    assert(ns.ClickCasting.DefaultAction("3", "none") == nil and ns.ClickCasting.DefaultAction("1", "shift") == nil)
end

do -- a plain click overrides the frame's own "*type1"; clearing it hands the click back
    local _, ns = makeAddon()
    local frame = { attributes = { ["*type1"] = "target", ["*type2"] = "togglemenu" } }
    function frame:SetAttribute(key, value) self.attributes[key] = value end
    ns.ClickCasting.RegisterFrame(frame)
    ns.ClickCasting.SetSpell("2", "none", 104)
    assert(ns.ClickCasting.GetSpell("2", "none") == 104)
    assert(frame.attributes["type2"] == "spell" and frame.attributes["spell2"] == 104)
    assert(frame.attributes["shift-type2"] == nil, "a plain click binds no modified click")
    ns.ClickCasting.SetSpell("2", "none", nil)
    assert(frame.attributes["type2"] == nil and frame.attributes["spell2"] == nil
        and frame.attributes["*type2"] == "togglemenu", "the frame's menu comes back")
end

do
    local _, ns, character = makeAddon()
    character.clickCasting = { ["1"] = { shift = 101 } }
    local frame = { attributes = {} }
    function frame:SetAttribute(key, value) self.attributes[key] = value end
    ns.ClickCasting.RegisterFrame(frame)
    assert(frame.attributes["shift-spell1"] == 101, "existing per-character spell-ID assignments still apply")
end

do
    local _, ns = makeAddon()
    local choices = ns.ClickCasting.SpellChoices()
    local byValue = {}
    for _, choice in ipairs(choices) do byValue[choice[1]] = choice end
    assert(#choices == 9 and choices[1][1] == 0 and choices[1][2] == "None", "None, the spells, then the four default actions")
    assert(byValue[104][2] == "Flash Heal" and byValue[104].texture == 1104)
    assert(byValue[101][2] == "Renew (Rank 2)" and byValue[101].texture == 1101)
    assert(byValue["highest:Renew"][2] == "Renew (Highest Rank)")
    assert(byValue["highest:Flash Heal"][2] == "Flash Heal (Highest Rank)")
end

do
    local _, ns = makeAddon()
    local expected = { target = "target", menu = "togglemenu", focus = "focus", assist = "assist" }
    for id, clickType in pairs(expected) do
        local frame = { attributes = { ["shift-spell1"] = "Old" } }
        function frame:SetAttribute(key, value) self.attributes[key] = value end
        ns.ClickCasting.SetSpell("1", "shift", "action:" .. id)
        ns.ClickCasting.RegisterFrame(frame)
        assert(frame.attributes["shift-type1"] == clickType and frame.attributes["shift-spell1"] == nil,
            "the " .. id .. " action sets the " .. clickType .. " click type")
    end
    assert(not pcall(ns.ClickCasting.SetSpell, "1", "shift", "action:nonsense"), "unknown actions are refused")
end

do
    local _, ns = makeAddon()
    local frame = { attributes = {} }
    function frame:SetAttribute(key, value) self.attributes[key] = value end
    ns.ClickCasting.SetSpell("2", "ctrl", "action:menu")
    ns.ClickCasting.RegisterFrame(frame)
    ns.ClickCasting.SetSpell("2", "ctrl", 101)
    assert(frame.attributes["ctrl-type2"] == "spell" and frame.attributes["ctrl-spell2"] == 101,
        "changing an action to a spell switches the click type back")
    ns.ClickCasting.SetSpell("2", "ctrl", 0)
    assert(frame.attributes["ctrl-type2"] == nil, "unbinding an action clears its click type")
end

do
    local ui, ns, _, learnHigherRank = makeAddon()
    local frame = { attributes = {} }
    function frame:SetAttribute(key, value) self.attributes[key] = value end
    ns.ClickCasting.SetSpell("1", "shift", "highest:Renew")
    ns.ClickCasting.RegisterFrame(frame)
    assert(frame.attributes["shift-spell1"] == "Renew", "auto-highest assignments use the spell name")
    learnHigherRank()
    local choices = ns.ClickCasting.SpellChoices()
    local highest, rank3
    for _, choice in ipairs(choices) do
        if choice[1] == "highest:Renew" then highest = choice end
        if choice[1] == 105 then rank3 = choice end
    end
    assert(highest and rank3 and rank3[2] == "Renew (Rank 3)", "new ranks appear without changing the saved auto selection")
    ns.ClickCasting.Apply()
    assert(frame.attributes["shift-spell1"] == "Renew", "the secure action continues to resolve the highest rank by name")
    assert(not pcall(ns.ClickCasting.SetSpell, "2", "shift", "highest:Missing"),
        "auto-highest selections must match an available spell")
end

do
    local _, ns = makeAddon(false)
    local frame = { attributes = {} }
    function frame:SetAttribute(key, value) self.attributes[key] = value end
    ns.ClickCasting.SetSpell("1", "shift", 101)
    ns.ClickCasting.RegisterFrame(frame)
    assert(frame.attributes["shift-type1"] == nil, "disabled click casting applies no secure actions")

    ns.db.profile.clickcasting.enabled = true
    ns.ClickCasting.Apply()
    assert(frame.attributes["shift-type1"] == "spell", "enabling applies configured bindings")

    ns.db.profile.clickcasting.enabled = false
    ns.ClickCasting.Apply()
    assert(frame.attributes["shift-type1"] == nil and frame.attributes["shift-spell1"] == nil,
        "disabling clears only click-casting attributes")
end
