local setup = dofile("tools/tests/fixtures/settings-addon.lua")

local function makeAddon(enabled)
    local character = {}
    local ui, ns = setup(function(ui, ns)
        local env = ui.env
        ns.CharDB = function() return character end
        env.Enum.SpellBookSpellBank = { Player = 1 }
        env.Enum.SpellBookItemType = { FutureSpell = 99 }
        env.C_ClickBindings = {
            CanSpellBeClickBound = function(spellID) return spellID == 101 or spellID == 104 end,
        }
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
                return items[slot]
            end,
        }
        env.C_Spell = {
            GetSpellName = function(spellID)
                return ({ [101] = "Renew", [104] = "Flash Heal" })[spellID]
            end,
            GetSpellSubtext = function(spellID) return spellID == 101 and "Rank 2" or nil end,
        }
    end)
    ns.db.profile.clickcasting = { enabled = enabled ~= false }
    ui:load("Modules/ClickCasting.lua", ns)
    return ui, ns, character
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

do
    local _, ns = makeAddon()
    local choices = ns.ClickCasting.SpellChoices()
    assert(#choices == 3 and choices[1][1] == 0 and choices[1][2] == "None")
    assert(choices[2][1] == 104 and choices[2][2] == "Flash Heal")
    assert(choices[3][1] == 101 and choices[3][2] == "Renew (Rank 2)")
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
