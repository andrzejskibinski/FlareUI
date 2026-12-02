local _, ns = ...
local L = ns.L
local S = ns.Settings
local categoryIcon = "Interface\\Icons\\Spell_Holy_HolyGuidance"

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
