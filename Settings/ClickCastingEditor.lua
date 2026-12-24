local ADDON_NAME, ns = ...
local L = ns.L
local S = ns.Settings
local Panel = ns.SettingsPanel

local mouseButtons = {
    { button = "1", key = "Left", label = L["Left Click"] },
    { button = "3", key = "Middle", label = L["Middle Click"] },
    { button = "2", key = "Right", label = L["Right Click"] },
}
-- (No Key first: the plain click, which replaces the frame's own target or menu)
local modifiers = {
    { key = "", label = L["No Key"], modifier = "none" },
    { key = "Shift", label = L["Shift"], modifier = "shift" },
    { key = "Control", label = L["Control"], modifier = "ctrl" },
    { key = "Alt", label = L["Alt"], modifier = "alt" },
}
local selectedButton, selectedModifier = "1", "shift"
local draggedChoice, dragGhost
-- every size in one table (the main chunk keeps few locals)
local LAYOUT = {
    rowLabelW = 76, cellH = 48, cellGap = 6, gridHeaderH = 24, gridTop = 40,
    spellH = 38, spellIcon = 26, spellIconSelected = 30, rankH = 26, gap = 8,
    tabLabelW = 104, inlineLabelMin = 420, headingH = 40, stripIcon = 36, infoPad = 14, infoFooter = 78,
    -- (the replaced-default warning: on the slot and in the Info Panel)
    warnIcon = "Interface\\DialogFrame\\UI-Dialog-Icon-AlertNew",
}
local GOLD = { 1, 0.82, 0.28 }
local BRONZE = { 0.65, 0.49, 0.27 }
-- the classic action-slot glow, in gold: the selected slot and the selected spell share it
local GLOW = "Interface\\Buttons\\UI-ActionButton-Border"
local RefreshEditor, ShowInfo

local function Text(key) return S:ModuleText("cc", key) end

local function ButtonLabel(modifier, mouse)
    if modifier.modifier == "none" then return mouse.label end
    return L[modifier.key .. " + " .. mouse.key .. " Click"]
end

local function BindingLabel(button, modifier)
    for _, mod in ipairs(modifiers) do
        if mod.modifier == modifier then
            for _, mouse in ipairs(mouseButtons) do
                if mouse.button == button then return ButtonLabel(mod, mouse) end
            end
        end
    end
end

local function SelectedLabel() return BindingLabel(selectedButton, selectedModifier) end

-- (scope: the tab's frame group, "party" or "raid"; nil for the shared bindings)
local function AssignedValue(button, modifier, scope)
    local value = ns.ClickCasting.GetSpell(button, modifier, scope)
    if value == 0 then return nil end
    return value
end

local function SpellChoices()
    local choices = {}
    for _, choice in ipairs(ns.ClickCasting.SpellChoices()) do
        choices[#choices + 1] = {
            value = choice[1],
            text = choice[2],
            name = choice.name or choice[2],
            rank = type(choice.rank) == "string" and choice.rank ~= "" and choice.rank or nil,
            highestRank = choice.highestRank,
            texture = choice.texture,
            line = choice.line,
            lineName = type(choice.lineName) == "string" and choice.lineName ~= "" and choice.lineName or nil,
            order = choice.order,
            action = choice.action, desc = choice.desc,
        }
    end
    return choices
end

local function FindChoice(choices, value)
    if value == nil then return nil end
    for _, choice in ipairs(choices) do
        if choice.value == value then return choice end
    end
end

-- "Healing Touch - Highest Rank", or the raw value of a spell no longer in the book
local function ChoiceText(choice, value)
    if choice then
        local detail = choice.highestRank and L["Highest Rank"] or choice.rank
        return detail and (choice.name .. " - " .. detail) or choice.name
    end
    return value and tostring(value) or L["Unbound"]
end

local function IconText(texture, text)
    return ("|T%s:18:18:0:0:64:64:5:59:5:59|t %s"):format(tostring(texture or 134400), text)
end

local function SetButtonText(button, text)
    if button.Text then
        button.Text:SetText(text)
    else
        button:SetText(text)
    end
end

local function ButtonWidth(button, text, minimum, padding)
    SetButtonText(button, text)
    local label = button.Text or button:GetFontString()
    return math.max(minimum, math.ceil(label:GetUnboundedStringWidth() or 0) + padding)
end

local function BuildGroups(choices)
    local byName, groups = {}, {}
    for _, choice in ipairs(choices) do
        if choice.value ~= 0 then
            local group = byName[choice.name]
            if not group then
                group = {
                    name = choice.name,
                    texture = choice.texture,
                    line = choice.line or 0,
                    lineName = choice.lineName,
                    order = choice.order or 0,
                    desc = choice.desc,
                    choices = {},
                }
                byName[choice.name] = group
                groups[#groups + 1] = group
            end
            if choice.order and choice.order < group.order then group.order = choice.order end
            group.choices[#group.choices + 1] = choice
        end
    end

    for _, group in ipairs(groups) do
        table.sort(group.choices, function(a, b)
            if a.highestRank ~= b.highestRank then return a.highestRank == true end
            local rankA = a.rank and tonumber(a.rank:match("(%d+)"))
            local rankB = b.rank and tonumber(b.rank:match("(%d+)"))
            if rankA and rankB and rankA ~= rankB then return rankA > rankB end
            return a.text:lower() < b.text:lower()
        end)

        group.defaultChoice = group.choices[1]
        local explicitRanks, hasRankText = 0, false
        for _, choice in ipairs(group.choices) do
            if choice.highestRank then
                group.highestChoice = choice
            else
                explicitRanks = explicitRanks + 1
                if choice.rank then hasRankText = true end
            end
        end
        group.rankCount = explicitRanks
        group.hasRanks = explicitRanks > 1 or hasRankText
        if group.hasRanks and group.highestChoice then
            group.defaultChoice = group.highestChoice
        elseif not group.hasRanks then
            for _, choice in ipairs(group.choices) do
                if not choice.highestRank then
                    group.defaultChoice = choice
                    break
                end
            end
        end
    end

    -- the spellbook's own order: tab by tab, then as the book lists them
    table.sort(groups, function(a, b)
        if a.line ~= b.line then return a.line < b.line end
        if a.order ~= b.order then return a.order < b.order end
        return a.name:lower() < b.name:lower()
    end)
    return groups
end

-- a rank's label: Highest Rank, the book's "Rank 3", else its place among the ranks
local function RankLabel(group, choice)
    if choice.highestRank then return L["Highest Rank"] end
    if choice.rank then return choice.rank end
    local number = 0
    for _, candidate in ipairs(group.choices) do
        if not candidate.highestRank then
            number = number + 1
            if candidate == choice then break end
        end
    end
    return L["Rank %d"]:format(number)
end

-- the other slots each spell is bound to (the selected slot is left out)
local function UsedElsewhere(choices, scope)
    local used = {}
    for _, modifier in ipairs(modifiers) do
        for _, mouse in ipairs(mouseButtons) do
            if not (mouse.button == selectedButton and modifier.modifier == selectedModifier) then
                local choice = FindChoice(choices, AssignedValue(mouse.button, modifier.modifier, scope))
                if choice then
                    used[choice.name] = used[choice.name] or {}
                    table.insert(used[choice.name], ButtonLabel(modifier, mouse))
                end
            end
        end
    end
    return used
end

local function PlaceButtons(parent, buttons, left, right, top, buttonHeight)
    local x, row = left, 0
    for _, button in ipairs(buttons) do
        local buttonWidth = button:GetWidth()
        if x > left and x + buttonWidth > right then
            row = row + 1
            x = left
        end
        button:ClearAllPoints()
        button:SetPoint("TOPLEFT", parent, "TOPLEFT",
            x, -(top + row * (buttonHeight + LAYOUT.gap)))
        button:Show()
        x = x + buttonWidth + LAYOUT.gap
    end
    return row + 1
end

local function StartDrag(choice)
    draggedChoice = choice
    if not dragGhost then
        dragGhost = CreateFrame("Frame", nil, UIParent)
        dragGhost:SetSize(34, 34)
        dragGhost:SetFrameStrata("TOOLTIP")
        dragGhost.Icon = dragGhost:CreateTexture(nil, "OVERLAY")
        dragGhost.Icon:SetAllPoints()
        dragGhost:SetScript("OnUpdate", function(self)
            local scale = UIParent:GetEffectiveScale()
            local x, y = GetCursorPosition()
            self:ClearAllPoints()
            self:SetPoint("CENTER", UIParent, "BOTTOMLEFT", x / scale, y / scale)
        end)
    end
    dragGhost.Icon:SetTexture(choice.texture or 134400)
    dragGhost:Show()
end

local function FinishDrag(host)
    local choice = draggedChoice
    draggedChoice = nil
    if dragGhost then dragGhost:Hide() end
    if not choice then return end

    for _, cell in ipairs(host.bindingCells) do
        if cell:IsShown() and cell:IsMouseOver() then
            selectedButton, selectedModifier = cell.binding.button, cell.binding.modifier
            ns.ClickCasting.SetSpell(selectedButton, selectedModifier, choice.value, host.scope)
            RefreshEditor(host)
            return
        end
    end
end

local function DropCursorSpell(host, cell)
    local cursorType, _, _, spellID = GetCursorInfo()
    if cursorType ~= "spell" or not spellID then return end
    local choice = FindChoice(SpellChoices(), spellID)
    if not choice then return end
    ClearCursor()
    selectedButton, selectedModifier = cell.binding.button, cell.binding.modifier
    ns.ClickCasting.SetSpell(selectedButton, selectedModifier, choice.value, host.scope)
    RefreshEditor(host)
end

local function SpellTooltip(owner, group, choice)
    if not group then return end
    choice = choice or group.defaultChoice
    local spellID = choice and choice.value
    if type(spellID) ~= "number" then
        for _, candidate in ipairs(group.choices) do
            if type(candidate.value) == "number" then
                spellID = candidate.value
                break
            end
        end
    end
    if type(spellID) ~= "number" then return end

    ns.OwnGameTooltip(owner, "ANCHOR_RIGHT")
    GameTooltip:SetSpellByID(spellID)
    local subtext = C_Spell.GetSpellSubtext(spellID)
    local right = _G.GameTooltipTextRight1
    -- Forever leaves ranks out of SetSpellByID's tooltip.
    if right and type(subtext) == "string" and subtext:find("%d") then
        right:SetText(subtext)
        right:SetTextColor(0.5, 0.5, 0.5)
        right:Show()
    end
    if choice and choice.highestRank then
        GameTooltip:AddLine(L["Highest Rank"], 1, 0.82, 0)
    end
    GameTooltip:Show()
end

-- an icon not chosen goes grey while another is (lit: under the pointer, shown in full)
local function PaintSpellButton(button, lit)
    local dim = button.dimmed and not lit
    button.Icon:SetDesaturated(dim and true or false)
    button.Icon:SetAlpha(dim and 0.55 or 1)
end

local function AddGlow(parent, size)
    local glow = parent:CreateTexture(nil, "BACKGROUND", nil, 1)
    glow:SetTexture(GLOW)
    glow:SetBlendMode("ADD")
    glow:SetVertexColor(GOLD[1], GOLD[2], GOLD[3], 0.9)
    glow:SetSize(size, size)
    glow:Hide()
    return glow
end

local function CreateSpellButton(host)
    local button = Panel.Plate(host.spellPanel, "GameFontHighlightSmall")
    button:SetSize(LAYOUT.spellH, LAYOUT.spellH)
    button.Icon = button:CreateTexture(nil, "ARTWORK")
    button.Icon:SetSize(LAYOUT.spellIcon, LAYOUT.spellIcon)
    button.Icon:SetPoint("CENTER", button, "CENTER")
    button.Icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    button.Text:Hide()
    button.Glow = AddGlow(button, LAYOUT.spellH * 1.75)
    button.Glow:SetPoint("CENTER", button, "CENTER")
    button.Ring = Panel.ThickEdge(button)
    button.Ring:SetBackdropBorderColor(GOLD[1], GOLD[2], GOLD[3], 1)
    button.Ring:Hide()
    -- a gold pip: this spell is already bound to another slot
    button.UsedPip = button:CreateTexture(nil, "OVERLAY")
    button.UsedPip:SetSize(8, 8)
    button.UsedPip:SetPoint("BOTTOMRIGHT", button, "BOTTOMRIGHT", -5, 5)
    -- (our smooth disc, not a square fill)
    button.UsedPip:SetTexture("Interface\\AddOns\\" .. ADDON_NAME .. "\\Media\\Panel\\Circle.tga")
    button.UsedPip:SetVertexColor(GOLD[1], GOLD[2], GOLD[3], 1)
    button.UsedPip:Hide()
    -- (hooked: the plate's own face lights up on the pointer too)
    button:HookScript("OnEnter", function(self)
        if not self.group then return end
        PaintSpellButton(self, true)
        ShowInfo(host, { kind = "spell", name = self.group.name })
        SpellTooltip(self, self.group, self.dragChoice)
    end)
    button:HookScript("OnLeave", function(self)
        PaintSpellButton(self)
        GameTooltip:Hide()
        ShowInfo(host, nil)
    end)
    button:SetScript("OnHide", function() GameTooltip:Hide() end)
    button:RegisterForDrag("LeftButton")
    button:SetScript("OnClick", function(self)
        local group = self.group
        if not group then return end
        host.selectedSpellName = group.name
        local choice = FindChoice(group.choices, host.rankSelections[group.name])
            or group.defaultChoice
        if not choice then return end
        ns.ButtonSound()
        ns.ClickCasting.SetSpell(selectedButton, selectedModifier, choice.value, host.scope)
        RefreshEditor(host)
    end)
    button:SetScript("OnDragStart", function(self)
        if self.dragChoice then StartDrag(self.dragChoice) end
    end)
    button:SetScript("OnDragStop", function() FinishDrag(host) end)
    return button
end

local function CreateRankButton(host)
    local button = Panel.Plate(host.selectedStrip, "GameFontHighlightSmall")
    button:SetHeight(LAYOUT.rankH)
    button:RegisterForDrag("LeftButton")
    button:HookScript("OnEnter", function(self)
        if not (self.group and self.choice) then return end
        ShowInfo(host, { kind = "rank", name = self.group.name, value = self.choice.value })
        SpellTooltip(self, self.group, self.choice)
    end)
    button:HookScript("OnLeave", function()
        GameTooltip:Hide()
        ShowInfo(host, nil)
    end)
    button:SetScript("OnHide", function() GameTooltip:Hide() end)
    button:SetScript("OnClick", function(self)
        local group, choice = self.group, self.choice
        if not group or not choice then return end
        host.selectedSpellName = group.name
        host.rankSelections[group.name] = choice.value
        ns.ButtonSound()
        ns.ClickCasting.SetSpell(selectedButton, selectedModifier, choice.value, host.scope)
        RefreshEditor(host)
    end)
    button:SetScript("OnDragStart", function(self)
        if self.choice then StartDrag(self.choice) end
    end)
    button:SetScript("OnDragStop", function() FinishDrag(host) end)
    return button
end

-- the selected slot's spell, large, with its ranks beside it (returns its height)
local function LayoutStrip(host, choices, width)
    local strip = host.selectedStrip
    strip:SetWidth(width)
    local value = AssignedValue(selectedButton, selectedModifier, host.scope)
    local choice = FindChoice(choices, value)
    local group = host.groupByName[host.selectedSpellName]

    strip.Icon:SetTexture(choice and choice.texture or group and group.texture or 134400)
    strip.Icon:SetShown(value ~= nil)
    strip.Glow:SetShown(value ~= nil)
    strip.Slot:SetBackdropBorderColor(value and GOLD[1] or BRONZE[1], value and GOLD[2] or BRONZE[2],
        value and GOLD[3] or BRONZE[3], value and 1 or 0.45)
    if value then
        strip.Name:SetText(choice and choice.name or tostring(value))
        strip.Name:SetTextColor(1, 1, 1)
        strip.Sub:SetText(choice and (choice.highestRank and L["Highest Rank"] or choice.rank) or "")
    else
        strip.Name:SetText(Text("noSpell"))
        strip.Name:SetTextColor(0.55, 0.55, 0.55)
        strip.Sub:SetText(Text("stripEmpty"))
    end

    local textLeft = 12 + LAYOUT.stripIcon + 10
    local room = math.max(1, width - textLeft - 12)
    strip.Name:SetTextScale(1)
    local textW = math.min(room, math.ceil(math.max(strip.Name:GetUnboundedStringWidth() or 0,
        strip.Sub:GetUnboundedStringWidth() or 0)))
    strip.Name:SetWidth(math.max(1, textW))
    strip.Sub:SetWidth(math.max(1, textW))
    Panel.FitText(strip.Name, textW, 1)
    Panel.FitText(strip.Sub, textW, 1)

    local height = LAYOUT.stripIcon
    if not (choice and group and group.hasRanks) then
        for _, button in ipairs(host.rankButtons) do button:Hide() end
        strip:SetHeight(height)
        return height
    end

    local current = FindChoice(group.choices, host.rankSelections[group.name])
    if not current then
        current = group.defaultChoice
        host.rankSelections[group.name] = current.value
    end
    local rankButtons, total = {}, 0
    for i, rank in ipairs(group.choices) do
        local button = host.rankButtons[i]
        if not button then
            button = CreateRankButton(host)
            host.rankButtons[i] = button
        end
        button.group, button.choice = group, rank
        button:SetWidth(math.min(math.max(66, room), ButtonWidth(button, RankLabel(group, rank), 66, 24)))
        button:SetSelected(rank.value == current.value)
        rankButtons[#rankButtons + 1] = button
        total = total + button:GetWidth() + LAYOUT.gap
    end
    for i = #group.choices + 1, #host.rankButtons do host.rankButtons[i]:Hide() end

    -- beside the name when the row has room, else under it
    local chipsLeft = textLeft + textW + 20
    if chipsLeft + total - LAYOUT.gap <= width - 12 then
        PlaceButtons(strip, rankButtons, chipsLeft, width - 12,
            (LAYOUT.stripIcon - LAYOUT.rankH) / 2, LAYOUT.rankH)
    else
        local rows = PlaceButtons(strip, rankButtons, textLeft, width - 12,
            LAYOUT.stripIcon + 8, LAYOUT.rankH)
        height = LAYOUT.stripIcon + 8 + rows * (LAYOUT.rankH + LAYOUT.gap) - LAYOUT.gap
    end
    strip:SetHeight(height)
    return height
end

local function LayoutChoices(host, groups, choices)
    local width = math.max(1, host.lowerScroll:GetWidth())
    local panel = host.spellPanel
    host.lowerContent:SetWidth(width)
    panel:ClearAllPoints()
    panel:SetPoint("TOPLEFT", host.lowerContent, "TOPLEFT", 0, 0)
    panel:SetWidth(width)
    host.visibleSpellGroups = groups

    host.noneButton:SetWidth(ButtonWidth(host.noneButton, Text("noneUnbind"), 96, 24))
    host.noneButton:SetSelected(host.selectedSpellName == nil)
    host.spellHeading:SetText(Text("chooseSpellFor"):format("|cffffffff" .. SelectedLabel() .. "|r"))
    Panel.FitText(host.spellHeading, width - host.noneButton:GetWidth() - 36, 1)

    local used = UsedElsewhere(choices, host.scope)
    host.usedBy = used
    local labelled = false
    for _, group in ipairs(groups) do
        if group.lineName then labelled = true break end
    end
    local inline = labelled and width >= LAYOUT.inlineLabelMin
    local iconLeft = inline and (12 + LAYOUT.tabLabelW) or 12

    local y, index, headerIndex, i = LAYOUT.headingH, 0, 0, 1
    while i <= #groups do
        local line, lineName = groups[i].line, groups[i].lineName
        local sectionButtons = {}
        while i <= #groups and groups[i].line == line do
            local group = groups[i]
            index = index + 1
            local button = host.spellButtons[index]
            if not button then
                button = CreateSpellButton(host)
                host.spellButtons[index] = button
            end
            local isSelected = group.name == host.selectedSpellName
            button.group = group
            button.Icon:SetTexture(group.texture or 134400)
            local iconSize = isSelected and LAYOUT.spellIconSelected or LAYOUT.spellIcon
            button.Icon:SetSize(iconSize, iconSize)
            button:SetSelected(isSelected)
            button.Glow:SetShown(isSelected)
            button.Ring:SetShown(isSelected)
            button.dimmed = host.selectedSpellName ~= nil and not isSelected
            PaintSpellButton(button)
            button.usedBy = used[group.name]
            button.UsedPip:SetShown(button.usedBy ~= nil)
            button.dragChoice = FindChoice(group.choices, host.rankSelections[group.name])
                or group.defaultChoice
            sectionButtons[#sectionButtons + 1] = button
            i = i + 1
        end

        if labelled then
            headerIndex = headerIndex + 1
            local header = host.tabHeaders[headerIndex]
            if not header then
                header = panel:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
                header:SetJustifyH("LEFT")
                header:SetTextColor(0.85, 0.70, 0.45)
                header:SetWordWrap(false)
                host.tabHeaders[headerIndex] = header
            end
            header:SetText(lineName or "")
            header:ClearAllPoints()
            header:SetPoint("TOPLEFT", panel, "TOPLEFT", 12, -y)
            if inline then
                header:SetSize(LAYOUT.tabLabelW - 8, LAYOUT.spellH)
                header:SetJustifyV("MIDDLE")
            else
                header:SetSize(width - 24, 16)
                header:SetJustifyV("TOP")
                y = y + 18
            end
            Panel.FitText(header, header:GetWidth(), 1)
            header:Show()
        end
        local rows = PlaceButtons(panel, sectionButtons, iconLeft, width - 12, y, LAYOUT.spellH)
        y = y + rows * (LAYOUT.spellH + LAYOUT.gap) + 4
    end
    for n = index + 1, #host.spellButtons do host.spellButtons[n]:Hide() end
    for n = headerIndex + 1, #host.tabHeaders do host.tabHeaders[n]:Hide() end

    host.stripDivider:ClearAllPoints()
    host.stripDivider:SetPoint("TOPLEFT", panel, "TOPLEFT", 12, -(y + 2))
    host.stripDivider:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -12, -(y + 2))
    y = y + 14
    host.selectedStrip:ClearAllPoints()
    host.selectedStrip:SetPoint("TOPLEFT", panel, "TOPLEFT", 0, -y)
    y = y + LayoutStrip(host, choices, width) + 14

    -- the box reaches the bottom of the page even when its content is short
    local total = math.max(y, host.lowerScroll:GetHeight() or 0)
    panel:SetHeight(total)
    host.lowerContent:SetHeight(total)
    host.lowerScroll:UpdateScrollChildRect()
end

-- an empty slot: "Unbound" (or a plain click's default action) in grey, "+ Assign" in gold under the pointer
local function PaintEmptyCell(cell)
    if not cell.empty then return end
    local default = ns.ClickCasting.DefaultAction(cell.binding.button, cell.binding.modifier)
    local rest = default and Text("defaultSlot"):format(default.name) or L["Unbound"]
    cell.AssignmentText:SetText(cell.hovered and Text("assignHover") or rest)
    if cell.hovered then
        cell.AssignmentText:SetTextColor(GOLD[1], GOLD[2], GOLD[3])
    else
        cell.AssignmentText:SetTextColor(0.5, 0.5, 0.5)
    end
end

local function SetCell(cell, choice, value, active)
    cell.empty = value == nil
    cell.ActiveFill:SetShown(active)
    cell.Background:SetShown(value ~= nil)
    local edge = active and GOLD or BRONZE
    cell.edge:SetBackdropBorderColor(edge[1], edge[2], edge[3], (active or value) and 1 or 0.35)
    cell.Icon:SetTexture(choice and choice.texture or 134400)
    cell.Icon:SetShown(value ~= nil)
    cell.IconGlow:SetShown(active and value ~= nil)
    -- a plain Left or Right click bound to a spell: its target or menu is gone (warning at the right)
    local overridden = value ~= nil and ns.ClickCasting.DefaultAction(cell.binding.button, cell.binding.modifier) ~= nil
    cell.Warning:SetShown(overridden)
    local right = overridden and -30 or -8

    local text, detail = cell.AssignmentText, cell.AssignmentDetail
    text:ClearAllPoints()
    detail:ClearAllPoints()
    if value == nil then
        text:SetPoint("LEFT", cell, "LEFT", 8, 0)
        text:SetPoint("RIGHT", cell, "RIGHT", -8, 0)
        text:SetJustifyH("CENTER")
        detail:SetText("")
        detail:Hide()
        PaintEmptyCell(cell)
        Panel.FitText(text, cell:GetWidth() - 16, 1)
        return
    end

    local rank = choice and (choice.highestRank and L["Highest Rank"] or choice.rank)
    text:SetJustifyH("LEFT")
    text:SetTextColor(1, 1, 1)
    text:SetText(choice and choice.name or tostring(value))
    local hasDetail = rank ~= nil and rank ~= ""
    text:SetPoint("LEFT", cell.Icon, "RIGHT", 8, hasDetail and 7 or 0)
    text:SetPoint("RIGHT", cell, "RIGHT", right, 0)
    detail:SetText(rank or "")
    detail:SetShown(hasDetail)
    if hasDetail then
        detail:SetPoint("LEFT", cell.Icon, "RIGHT", 8, -8)
        detail:SetPoint("RIGHT", cell, "RIGHT", right, 0)
    end
    Panel.FitText(text, cell:GetWidth() - 48 + right, 1)
end

local function LayoutEditor(host)
    local width = host:GetWidth()
    local gridHeight = LAYOUT.gridHeaderH + #modifiers * LAYOUT.cellH + (#modifiers - 1) * LAYOUT.cellGap
    local gridWidth = width - 24
    local panelHeight = LAYOUT.gridTop + gridHeight + 12
    host.assignmentPanel:SetHeight(panelHeight)
    host.grid:SetWidth(gridWidth)
    host.grid:SetHeight(gridHeight)
    host.grid:ClearAllPoints()
    host.grid:SetPoint("TOPLEFT", host.assignmentPanel, "TOPLEFT", 12, -LAYOUT.gridTop)

    local rowStep = LAYOUT.cellH + LAYOUT.cellGap
    local cellWidth = (gridWidth - LAYOUT.rowLabelW - 2 * LAYOUT.cellGap) / 3
    for index, cell in ipairs(host.bindingCells) do
        local column = (index - 1) % 3
        local row = math.floor((index - 1) / 3)
        cell:SetWidth(cellWidth)
        cell:ClearAllPoints()
        cell:SetPoint("TOPLEFT", host.grid, "TOPLEFT",
            LAYOUT.rowLabelW + column * (cellWidth + LAYOUT.cellGap),
            -LAYOUT.gridHeaderH - row * rowStep)
    end
    for column, header in ipairs(host.mouseHeaders) do
        header:SetWidth(cellWidth)
        header:ClearAllPoints()
        header:SetPoint("TOPLEFT", host.grid, "TOPLEFT",
            LAYOUT.rowLabelW + (column - 1) * (cellWidth + LAYOUT.cellGap), -2)
    end
    for row, key in ipairs(host.modifierLabels) do
        local rowTop = LAYOUT.gridHeaderH + (row - 1) * rowStep
        key:ClearAllPoints()
        key:SetPoint("LEFT", host.grid, "TOPLEFT", 0, -(rowTop + LAYOUT.cellH / 2))
        local band = host.rowBands[row]
        band:ClearAllPoints()
        band:SetPoint("TOPLEFT", host.grid, "TOPLEFT", -6, -(rowTop - LAYOUT.cellGap / 2))
        band:SetSize(gridWidth + 12, rowStep)
    end

    host.lowerScroll:ClearAllPoints()
    host.lowerScroll:SetPoint("TOPLEFT", host, "TOPLEFT", 0, -(panelHeight + 12))
    host.lowerScroll:SetPoint("BOTTOMRIGHT", host, "BOTTOMRIGHT", -16, 0)
    host.resetAll:SetWidth(ButtonWidth(host.resetAll, Text("resetAll"), 128, 24))
    RefreshEditor(host)
end

-- what the Info Panel says for what the pointer is on (state nil: the page's how-to)
local function InfoContent(host, state)
    -- (nothing hovered: the box under How It Works stays empty)
    if not state then return end
    local choices = host.choices or {}
    if state.kind == "cell" then
        local value = AssignedValue(state.button, state.modifier, host.scope)
        local desc = Text("infoCellHint")
        local default = ns.ClickCasting.DefaultAction(state.button, state.modifier)
        -- replaced: what is lost and how to get it back, first, with the slot's warning icon, in
        -- orange; still empty: what binding it would replace
        if default and value then
            desc = "|T" .. LAYOUT.warnIcon .. ":16:16|t |cffff9933"
                .. Text("infoDefaultLost"):format(default.name) .. "|r\n\n" .. desc
        elseif default then
            desc = desc .. "\n\n" .. Text("infoDefaultNote"):format(default.name)
        end
        -- the Resurrection tab's click shares this slot
        local res = ns.ClickCasting.Resurrection(state.button, state.modifier)
        if res then
            desc = desc .. "\n\n" .. Text("infoResurrect"):format(res.name)
        end
        return BindingLabel(state.button, state.modifier), nil,
            desc, value and Text("infoUnbindTip") or nil
    elseif state.kind == "none" then
        return Text("noneUnbind"), nil, Text("infoNoneDesc")
    elseif state.kind == "reset" then
        return Text("resetAll"), nil, Text("infoResetDesc")
    elseif state.kind == "override" then
        return Text(host.scope == "party" and "overrideParty" or "overrideRaid"), nil, Text("infoOverrideDesc")
    end

    local group = host.groupByName and host.groupByName[state.name]
    if not group then return end
    local choice = state.kind == "rank" and FindChoice(group.choices, state.value) or nil
    local current = FindChoice(choices, AssignedValue(selectedButton, selectedModifier, host.scope))
    local title, meta = group.name, nil
    if choice then
        title = title .. " - " .. RankLabel(group, choice)
    else
        local parts = {}
        if group.lineName then parts[#parts + 1] = group.lineName end
        if group.hasRanks then parts[#parts + 1] = Text("infoRanksLearned"):format(group.rankCount) end
        if #parts > 0 then meta = table.concat(parts, ", ") end
    end

    local isCurrent = current and (choice and current.value == choice.value
        or not choice and current.name == group.name)
    local desc
    if isCurrent then
        desc = Text("infoAssigned")
    else
        desc = Text("infoAssignTo")
        -- (an empty plain click still replaces its default: target or menu)
        local default = not current and ns.ClickCasting.DefaultAction(selectedButton, selectedModifier)
        if current then desc = desc .. " " .. Text("infoReplaces"):format(ChoiceText(current))
        elseif default then desc = desc .. " " .. Text("infoReplaces"):format(default.name) end
    end
    if choice then
        desc = (choice.highestRank and Text("highestRankHint") or Text("infoExplicitRank")) .. "\n\n" .. desc
    elseif group.desc then
        desc = group.desc .. "\n\n" .. desc
    end
    local usedBy = host.usedBy and host.usedBy[group.name]
    if usedBy then desc = desc .. "\n\n" .. Text("infoAlsoBound"):format(table.concat(usedBy, ", ")) end
    return IconText(group.texture, title), meta, desc, Text("infoDragTip")
end

ShowInfo = function(host, state)
    host.hoverState = state
    local info = host.infoPanel
    if not (info and info.title) then return end
    local title, meta, desc, tip = InfoContent(host, state)
    -- the hovered thing replaces How It Works
    info.howHeading:SetShown(title == nil)
    info.howText:SetShown(title == nil)
    info.title:SetShown(title ~= nil)
    info.desc:SetShown(title ~= nil)
    info.title:SetText(title or "")
    Panel.FitText(info.title, info.title:GetWidth(), 2)
    info.meta:SetText(meta or "")
    info.meta:SetShown(title ~= nil and meta ~= nil)
    info.desc:ClearAllPoints()
    info.desc:SetPoint("TOPLEFT", meta and info.meta or info.title, "BOTTOMLEFT", 0, meta and -6 or -8)
    info.desc:SetPoint("RIGHT", info, "RIGHT", -LAYOUT.infoPad, 0)
    info.desc:SetText(desc or "")
    info.tip:SetText(tip or "")
    info.tip:SetShown(tip ~= nil)
    info.tipLine:SetShown(tip ~= nil)
end

RefreshEditor = function(host, infoPanel)
    if not host or not host.bindingCells then return end
    if infoPanel then host.infoPanel = infoPanel end
    local choices = SpellChoices()
    local groups = BuildGroups(choices)
    host.choices = choices
    host.groupByName = {}
    for _, group in ipairs(groups) do host.groupByName[group.name] = group end

    local selected = AssignedValue(selectedButton, selectedModifier, host.scope)
    local selectedChoice = FindChoice(choices, selected)
    local bindingKey = selectedButton .. ":" .. selectedModifier
    if host.lastBindingKey ~= bindingKey or host.lastAssignmentValue ~= selected then
        host.selectedSpellName = selectedChoice and selectedChoice.name or nil
        if selectedChoice then
            host.rankSelections[selectedChoice.name] = selectedChoice.value
        end
        host.lastBindingKey, host.lastAssignmentValue = bindingKey, selected
    end

    for _, cell in ipairs(host.bindingCells) do
        local binding = cell.binding
        local value = AssignedValue(binding.button, binding.modifier, host.scope)
        SetCell(cell, FindChoice(choices, value), value,
            binding.button == selectedButton and binding.modifier == selectedModifier)
    end
    LayoutChoices(host, groups, choices)
    -- a Party or Raid tab without its override shows the shared bindings, greyed and locked
    if host.overrideSwitch then
        local own = ns.ClickCasting.IsOverridden(host.scope)
        host.overrideSwitch:SetChecked(own)
        host.shield:SetShown(not own)
        host.sharedNote:SetShown(not own)
        host.resetAll:SetShown(own)
    end
    ShowInfo(host, host.hoverState)
end

local function SelectBinding(button, modifier)
    selectedButton, selectedModifier = button, modifier
end

local function InfoText(info, font, r, g, b)
    local fs = info:CreateFontString(nil, "OVERLAY", font)
    fs:SetJustifyH("LEFT")
    if r then fs:SetTextColor(r, g, b) end
    return fs
end

local function BuildInfoPanel(info)
    -- (the Party and Raid tabs share the right column with Settings: built once)
    if not info or info.title then return end

    local pad = LAYOUT.infoPad

    -- how it works: shown until the pointer is on something, then replaced by that
    info.howHeading = InfoText(info, "GameFontNormalLarge")
    info.howHeading:SetPoint("TOPLEFT", info, "TOPLEFT", pad, -pad)
    info.howHeading:SetText(Text("infoHowHeading"))
    info.howText = InfoText(info, "GameFontHighlight", 0.85, 0.85, 0.85)
    info.howText:SetPoint("TOPLEFT", info.howHeading, "BOTTOMLEFT", 0, -8)
    info.howText:SetPoint("RIGHT", info, "RIGHT", -pad, 0)
    info.howText:SetSpacing(3)
    info.howText:SetText(Text("infoHowText"))

    -- what the pointer is on, as every other page's Info Panel: title, meta, text, tip
    info.title = InfoText(info, "GameFontNormalLarge")
    info.title:SetPoint("TOPLEFT", info, "TOPLEFT", pad, -pad)
    info.title:SetPoint("RIGHT", info, "RIGHT", -pad, 0)
    info.meta = InfoText(info, "GameFontHighlightSmall", 0.56, 0.53, 0.46)
    info.meta:SetPoint("TOPLEFT", info.title, "BOTTOMLEFT", 0, -4)
    info.meta:SetPoint("RIGHT", info, "RIGHT", -pad, 0)
    info.desc = InfoText(info, "GameFontHighlight", 0.85, 0.85, 0.85)
    info.desc:SetSpacing(3)
    info.tipLine = info:CreateTexture(nil, "ARTWORK")
    info.tipLine:SetHeight(1)
    info.tipLine:SetColorTexture(0.65, 0.49, 0.27, 0.45)
    info.tipLine:SetPoint("TOPLEFT", info.desc, "BOTTOMLEFT", 0, -10)
    info.tipLine:SetPoint("RIGHT", info, "RIGHT", -pad, 0)
    info.tip = InfoText(info, "GameFontNormalSmall", 0.81, 0.75, 0.63)
    info.tip:SetPoint("TOPLEFT", info.tipLine, "BOTTOMLEFT", 0, -6)
    info.tip:SetPoint("RIGHT", info, "RIGHT", -pad, 0)
    info.tip:SetSpacing(2)

    -- the saving note in a box of its own under the text, as Nameplates' lower boxes
    -- (Panel.lua tab.previewFooter keeps the text box above it)
    local box = CreateFrame("Frame", nil, info, "BackdropTemplate")
    Panel.Box(box, 0.40)
    box:SetHeight(LAYOUT.infoFooter)
    box:SetPoint("BOTTOMLEFT", info, "BOTTOMLEFT", 0, 0)
    box:SetPoint("BOTTOMRIGHT", info, "BOTTOMRIGHT", 0, 0)
    info.summaryBox = box
    info.savedHeading = InfoText(box, "GameFontNormal")
    info.savedHeading:SetPoint("TOPLEFT", box, "TOPLEFT", pad, -pad)
    info.savedHeading:SetText(Text("infoSavedHeading"))
    info.savedHelp = InfoText(box, "GameFontHighlightSmall", 0.75, 0.75, 0.75)
    info.savedHelp:SetPoint("TOPLEFT", info.savedHeading, "BOTTOMLEFT", 0, -8)
    info.savedHelp:SetPoint("RIGHT", box, "RIGHT", -pad, 0)
    info.savedHelp:SetText(Text("bindingSaved"))
end

local function BuildCell(host, grid, mouse, modifier)
    local cell = CreateFrame("Button", nil, grid, "BackdropTemplate")
    cell:SetHeight(LAYOUT.cellH)
    cell:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    cell.Background = cell:CreateTexture(nil, "BACKGROUND")
    cell.Background:SetPoint("TOPLEFT", 3, -3)
    cell.Background:SetPoint("BOTTOMRIGHT", -3, 3)
    cell.Background:SetColorTexture(0.025, 0.023, 0.02, 0.6)
    cell.ActiveFill = cell:CreateTexture(nil, "BACKGROUND", nil, 1)
    cell.ActiveFill:SetPoint("TOPLEFT", 3, -3)
    cell.ActiveFill:SetPoint("BOTTOMRIGHT", -3, 3)
    cell.ActiveFill:SetColorTexture(1, 0.73, 0.22, 0.16)
    cell.ActiveFill:Hide()
    cell.Hover = cell:CreateTexture(nil, "HIGHLIGHT")
    cell.Hover:SetPoint("TOPLEFT", 3, -3)
    cell.Hover:SetPoint("BOTTOMRIGHT", -3, 3)
    cell.Hover:SetColorTexture(0.72, 0.54, 0.28, 0.16)
    cell.edge = Panel.ThickEdge(cell)

    cell.binding = { button = mouse.button, modifier = modifier.modifier }
    cell.Icon = cell:CreateTexture(nil, "ARTWORK")
    cell.Icon:SetSize(32, 32)
    cell.Icon:SetPoint("LEFT", cell, "LEFT", 8, 0)
    cell.Icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    cell.IconGlow = AddGlow(cell, 56)
    cell.IconGlow:SetPoint("CENTER", cell.Icon, "CENTER")

    cell.Warning = cell:CreateTexture(nil, "OVERLAY")
    cell.Warning:SetSize(18, 18)
    cell.Warning:SetPoint("RIGHT", cell, "RIGHT", -8, 0)
    cell.Warning:SetTexture(LAYOUT.warnIcon)
    cell.Warning:Hide()

    cell.AssignmentText = cell:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    cell.AssignmentText:SetWordWrap(false)
    cell.AssignmentDetail = cell:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    cell.AssignmentDetail:SetJustifyH("LEFT")
    cell.AssignmentDetail:SetWordWrap(false)

    cell:SetScript("OnClick", function(self, mouseButton)
        ns.ButtonSound()
        if mouseButton == "RightButton" then
            ns.ClickCasting.SetSpell(self.binding.button, self.binding.modifier, 0, host.scope)
        else
            SelectBinding(self.binding.button, self.binding.modifier)
        end
        RefreshEditor(host)
    end)
    cell:SetScript("OnEnter", function(self)
        self.hovered = true
        PaintEmptyCell(self)
        ShowInfo(host, { kind = "cell", button = self.binding.button, modifier = self.binding.modifier })
    end)
    cell:SetScript("OnLeave", function(self)
        self.hovered = nil
        PaintEmptyCell(self)
        ShowInfo(host, nil)
    end)
    cell:SetScript("OnReceiveDrag", function(self) DropCursorSpell(host, self) end)
    return cell
end

local function BuildEditor(host, infoPanel, scope)
    host.scope = scope
    host.rankSelections = {}
    host.spellButtons = {}
    host.rankButtons = {}
    host.tabHeaders = {}
    host.bindingCells = {}
    host.mouseHeaders = {}
    host.modifierLabels = {}
    host.rowBands = {}
    host.infoPanel = infoPanel
    BuildInfoPanel(infoPanel)

    local assignmentPanel = CreateFrame("Frame", nil, host, "BackdropTemplate")
    Panel.Box(assignmentPanel, 0.32)
    assignmentPanel:SetPoint("TOPLEFT", host, "TOPLEFT", 0, 0)
    assignmentPanel:SetPoint("TOPRIGHT", host, "TOPRIGHT", 0, 0)
    host.assignmentPanel = assignmentPanel

    local heading = assignmentPanel:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    heading:SetPoint("TOPLEFT", assignmentPanel, "TOPLEFT", 12, -14)
    heading:SetText(Text("assignmentHeading"))
    if host.scope then
        -- Party / Raid: the switch that gives these frames their own bindings, beside the heading
        local switch = Panel.Switch(assignmentPanel)
        switch:SetPoint("LEFT", heading, "RIGHT", 16, 0)
        switch.Label = assignmentPanel:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        switch.Label:SetPoint("LEFT", switch, "RIGHT", 2, 0)
        switch.Label:SetText(Text(host.scope == "party" and "overrideParty" or "overrideRaid"))
        switch:SetScript("OnClick", function(self)
            ns.ButtonSound()
            ns.ClickCasting.SetOverridden(host.scope, self:GetChecked() and true or false)
            RefreshEditor(host)
        end)
        switch:SetScript("OnEnter", function() ShowInfo(host, { kind = "override" }) end)
        switch:SetScript("OnLeave", function() ShowInfo(host, nil) end)
        host.overrideSwitch = switch
    end


    local reset = Panel.Plate(assignmentPanel, "GameFontHighlightSmall")
    reset:SetHeight(24)
    reset:SetWidth(140)
    reset:SetPoint("TOPRIGHT", assignmentPanel, "TOPRIGHT", -12, -8)
    SetButtonText(reset, Text("resetAll"))
    reset:SetScript("OnClick", function()
        ns.ButtonSound()
        for _, mouse in ipairs(mouseButtons) do
            for _, modifier in ipairs(modifiers) do
                ns.ClickCasting.SetSpell(mouse.button, modifier.modifier, 0, host.scope)
            end
        end
        RefreshEditor(host)
    end)
    reset:HookScript("OnEnter", function() ShowInfo(host, { kind = "reset" }) end)
    reset:HookScript("OnLeave", function() ShowInfo(host, nil) end)
    host.resetAll = reset
    if host.scope then
        -- (in Reset's place while the override is off)
        local note = assignmentPanel:CreateFontString(nil, "OVERLAY", "GameFontDisable")
        note:SetPoint("RIGHT", reset, "RIGHT", 0, 0)
        note:SetText(Text("sharedNote"))
        host.sharedNote = note
    end

    local grid = CreateFrame("Frame", nil, assignmentPanel)
    grid:SetSize(1, 1)
    host.grid = grid

    for column, mouse in ipairs(mouseButtons) do
        local label = grid:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        label:SetJustifyH("CENTER")
        label:SetText(mouse.label)
        host.mouseHeaders[column] = label
    end

    for row, modifier in ipairs(modifiers) do
        -- a faint band on every other row, for reading across
        local band = grid:CreateTexture(nil, "BACKGROUND", nil, -2)
        band:SetColorTexture(1, 0.9, 0.7, row % 2 == 1 and 0.035 or 0)
        host.rowBands[row] = band

        -- the modifier as a key cap
        local key = CreateFrame("Frame", nil, grid, "BackdropTemplate")
        Panel.Box(key, 0.42)
        key:SetSize(LAYOUT.rowLabelW - 14, 24)
        key.Text = key:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        key.Text:SetPoint("LEFT", key, "LEFT", 4, 0)
        key.Text:SetPoint("RIGHT", key, "RIGHT", -4, 0)
        key.Text:SetJustifyH("CENTER")
        key.Text:SetText(modifier.label)
        Panel.FitText(key.Text, LAYOUT.rowLabelW - 22, 1)
        host.modifierLabels[row] = key

        for column, mouse in ipairs(mouseButtons) do
            host.bindingCells[(row - 1) * 3 + column] = BuildCell(host, grid, mouse, modifier)
        end
    end

    local scroll = CreateFrame("ScrollFrame", nil, host)
    local content = CreateFrame("Frame", nil, scroll)
    content:SetSize(1, 1)
    scroll:SetScrollChild(content)
    Panel.AttachScrollLine(scroll, host, 32)
    host.lowerScroll = scroll
    host.lowerContent = content

    local spellPanel = CreateFrame("Frame", nil, content, "BackdropTemplate")
    Panel.Box(spellPanel, 0.34)
    host.spellPanel = spellPanel

    local spellHeading = spellPanel:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    spellHeading:SetPoint("TOPLEFT", spellPanel, "TOPLEFT", 12, -14)
    spellHeading:SetJustifyH("LEFT")
    host.spellHeading = spellHeading

    local noneButton = Panel.Plate(spellPanel, "GameFontHighlightSmall")
    noneButton:SetHeight(24)
    noneButton:SetPoint("TOPRIGHT", spellPanel, "TOPRIGHT", -12, -8)
    noneButton:SetScript("OnClick", function()
        host.selectedSpellName = nil
        ns.ButtonSound()
        ns.ClickCasting.SetSpell(selectedButton, selectedModifier, 0, host.scope)
        RefreshEditor(host)
    end)
    noneButton:HookScript("OnEnter", function() ShowInfo(host, { kind = "none" }) end)
    noneButton:HookScript("OnLeave", function() ShowInfo(host, nil) end)
    host.noneButton = noneButton

    local divider = spellPanel:CreateTexture(nil, "ARTWORK")
    divider:SetHeight(1)
    divider:SetColorTexture(0.65, 0.49, 0.27, 0.45)
    host.stripDivider = divider

    -- the selected slot's spell, large, with its ranks
    local strip = CreateFrame("Frame", nil, spellPanel)
    strip:SetHeight(LAYOUT.stripIcon)
    host.selectedStrip = strip
    strip.Slot = CreateFrame("Frame", nil, strip, "BackdropTemplate")
    Panel.Box(strip.Slot, 0.5)
    strip.Slot:SetSize(LAYOUT.stripIcon, LAYOUT.stripIcon)
    strip.Slot:SetPoint("TOPLEFT", strip, "TOPLEFT", 12, 0)
    strip.Icon = strip.Slot:CreateTexture(nil, "ARTWORK")
    strip.Icon:SetPoint("TOPLEFT", 3, -3)
    strip.Icon:SetPoint("BOTTOMRIGHT", -3, 3)
    strip.Icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    strip.Glow = AddGlow(strip, LAYOUT.stripIcon * 1.75)
    strip.Glow:SetPoint("CENTER", strip.Slot, "CENTER")
    strip.Name = strip:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    strip.Name:SetPoint("TOPLEFT", strip, "TOPLEFT", 12 + LAYOUT.stripIcon + 10, -2)
    strip.Name:SetJustifyH("LEFT")
    strip.Name:SetWordWrap(false)
    strip.Sub = strip:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    strip.Sub:SetPoint("TOPLEFT", strip.Name, "BOTTOMLEFT", 0, -4)
    strip.Sub:SetJustifyH("LEFT")
    strip.Sub:SetWordWrap(false)
    strip.Sub:SetTextColor(0.65, 0.62, 0.55)

    if host.scope then
        -- over everything but the heading row while the override is off: no edits to the shared set here
        local shield = CreateFrame("Frame", nil, host)
        shield:SetPoint("TOPLEFT", host, "TOPLEFT", 0, -LAYOUT.gridTop + 4)
        shield:SetPoint("BOTTOMRIGHT", host, "BOTTOMRIGHT", 0, 0)
        shield:SetFrameLevel(host:GetFrameLevel() + 50)
        shield:EnableMouse(true)
        shield.Dim = shield:CreateTexture(nil, "BACKGROUND")
        shield.Dim:SetAllPoints()
        shield.Dim:SetColorTexture(0, 0, 0, 0.55)
        shield:SetScript("OnEnter", function() ShowInfo(host, { kind = "override" }) end)
        shield:SetScript("OnLeave", function() ShowInfo(host, nil) end)
        host.shield = shield
    end

    host:SetScript("OnSizeChanged", function() LayoutEditor(host) end)
    LayoutEditor(host)
    RefreshEditor(host)
end

ns.ClickCastingEditor = {
    Build = BuildEditor,
    Refresh = RefreshEditor,
    SelectBinding = SelectBinding,
}
