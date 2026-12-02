local _, ns = ...
local L = ns.L
local S = ns.Settings

--------------------------------------------------
-- CLICK CASTING
-- Its own combat category and module switch; assignments are per character.
--------------------------------------------------
S:Module{
    key = "cc", group = "combat", order = 21, enabled = "clickcasting.enabled",
    tabs = { { key = "settings" } },
}

for _, mouseButton in ipairs({
    { key = "left", button = "1" },
    { key = "right", button = "2" },
    { key = "middle", button = "3" },
}) do
    local button = mouseButton.button
    local buttonName = mouseButton.key:gsub("^%l", string.upper)
    local section = "cc." .. mouseButton.key .. "Click"
    for _, binding in ipairs({
        { key = "Shift", modifier = "shift" },
        { key = "Control", modifier = "ctrl" },
        { key = "Alt", modifier = "alt" },
    }) do
        local modifier = binding.modifier
        S:Row{
            key = "cc.clickCast" .. buttonName .. binding.key,
            kind = "choice", section = section,
            choices = function() return ns.ClickCasting.SpellChoices() end,
            get = function() return ns.ClickCasting.GetSpell(button, modifier) or 0 end,
            set = function(spellID) ns.ClickCasting.SetSpell(button, modifier, spellID) end,
        }
    end
end
