local _, ns = ...
local L = ns.L
local S = ns.Settings
local Panel = ns.SettingsPanel
local CATEGORY_ICON = S.modules.cc.navIcon

local mouseButtons = {
    { button = "1", key = "Left", label = L["Left Click"] },
    { button = "2", key = "Right", label = L["Right Click"] },
    { button = "3", key = "Middle", label = L["Middle Click"] },
}
local modifiers = {
    { key = "Shift", label = L["Shift"], modifier = "shift" },
    { key = "Control", label = L["Control"], modifier = "ctrl" },
    { key = "Alt", label = L["Alt"], modifier = "alt" },
}
local selectedButton, selectedModifier = "1", "shift"
local draggedChoice, dragGhost
local ROW_LABEL_W, CELL_H, CELL_GAP = 76, 64, 8
local GRID_HEADER_H, SPELL_BUTTON_H, RANK_BUTTON_H = 28, 38, 27
local GAP = 8
local RefreshEditor

local function ButtonLabel(modifier, mouse)
    return L[modifier.key .. " + " .. mouse.key .. " Click"]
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
        }
    end
    return choices
end

local function FindChoice(choices, value)
    for _, choice in ipairs(choices) do
        if choice.value == value then return choice end
    end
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
                    choices = {},
                }
                byName[choice.name] = group
                groups[#groups + 1] = group
            end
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

    table.sort(groups, function(a, b) return a.name:lower() < b.name:lower() end)
    return groups
end

local function FilterGroups(groups, query)
    local folded = S:Fold(query or "")
    if folded == "" then return groups end
    local matches = {}
    for _, group in ipairs(groups) do
        local matched = S:Fold(group.name):find(folded, 1, true) ~= nil
        if not matched then
            for _, choice in ipairs(group.choices) do
                if S:Fold(choice.text):find(folded, 1, true) then
                    matched = true
                    break
                end
            end
        end
        if matched then matches[#matches + 1] = group end
    end
    return matches
end

local function PlaceButtons(parent, buttons, width, top, buttonHeight)
    local x, row = 12, 0
    for _, button in ipairs(buttons) do
        local buttonWidth = button:GetWidth()
        if x > 12 and x + buttonWidth > width - 12 then
            row = row + 1
            x = 12
        end
        button:ClearAllPoints()
        button:SetPoint("TOPLEFT", parent, "TOPLEFT",
            x, -(top + row * (buttonHeight + GAP)))
        button:Show()
        x = x + buttonWidth + GAP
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
            ns.ClickCasting.SetSpell(selectedButton, selectedModifier, choice.value)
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
    ns.ClickCasting.SetSpell(selectedButton, selectedModifier, choice.value)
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

local function CreateSpellButton(host)
    local button = Panel.Plate(host.spellPanel, "GameFontHighlightSmall")
    button:SetSize(SPELL_BUTTON_H, SPELL_BUTTON_H)
    button.Icon = button:CreateTexture(nil, "ARTWORK")
    button.Icon:SetSize(26, 26)
    button.Icon:SetPoint("CENTER", button, "CENTER")
    button.Icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    button.Text:Hide()
    button:SetScript("OnEnter", function(self)
        if not self.group then return end
        SpellTooltip(self, self.group, self.dragChoice)
    end)
    button:SetScript("OnLeave", function() GameTooltip:Hide() end)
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
        ns.ClickCasting.SetSpell(selectedButton, selectedModifier, choice.value)
        RefreshEditor(host)
    end)
    button:SetScript("OnDragStart", function(self)
        if self.dragChoice then StartDrag(self.dragChoice) end
    end)
    button:SetScript("OnDragStop", function() FinishDrag(host) end)
    return button
end

local function CreateRankButton(host)
    local button = Panel.Plate(host.rankPanel, "GameFontHighlightSmall")
    button:SetHeight(RANK_BUTTON_H)
    button:RegisterForDrag("LeftButton")
    button:SetScript("OnEnter", function(self)
        SpellTooltip(self, self.group, self.choice)
    end)
    button:SetScript("OnLeave", function() GameTooltip:Hide() end)
    button:SetScript("OnHide", function() GameTooltip:Hide() end)
    button:SetScript("OnClick", function(self)
        local group, choice = self.group, self.choice
        if not group or not choice then return end
        host.selectedSpellName = group.name
        host.rankSelections[group.name] = choice.value
        ns.ButtonSound()
        ns.ClickCasting.SetSpell(selectedButton, selectedModifier, choice.value)
        RefreshEditor(host)
    end)
    button:SetScript("OnDragStart", function(self)
        if self.choice then StartDrag(self.choice) end
    end)
    button:SetScript("OnDragStop", function() FinishDrag(host) end)
    return button
end

local function LayoutChoices(host, groups)
    local width = math.max(1, host.lowerScroll:GetWidth())
    host.lowerContent:SetWidth(width)
    host.spellPanel:ClearAllPoints()
    host.spellPanel:SetPoint("TOPLEFT", host.lowerContent, "TOPLEFT", 0, 0)
    host.spellPanel:SetWidth(width)

    local query = host.searchBox:GetText() or ""
    local visibleGroups = FilterGroups(groups, query)
    host.visibleSpellGroups = visibleGroups
    local visibleButtons = { host.noneButton }
    host.noneButton:Show()
    host.noneButton:SetSelected(host.selectedSpellName == nil)

    local maxButtonWidth = math.max(120, width - 24)
    for i, group in ipairs(visibleGroups) do
        local button = host.spellButtons[i]
        if not button then
            button = CreateSpellButton(host)
            host.spellButtons[i] = button
        end
        button.group = group
        button.Icon:SetTexture(group.texture or 134400)
        button.Icon:Show()
        button:SetWidth(SPELL_BUTTON_H)
        button:SetSelected(group.name == host.selectedSpellName)
        local selected = FindChoice(group.choices, host.rankSelections[group.name])
        button.dragChoice = selected or group.defaultChoice
        visibleButtons[#visibleButtons + 1] = button
    end
    for i = #visibleGroups + 1, #host.spellButtons do host.spellButtons[i]:Hide() end

    local noneWidth = ButtonWidth(host.noneButton, S:ModuleText("cc", "noneUnbind"), 130, 20)
    host.noneButton:SetWidth(math.min(maxButtonWidth, noneWidth))
    local spellRows = PlaceButtons(host.spellPanel, visibleButtons, width, 48, SPELL_BUTTON_H)
    host.empty:SetShown(#visibleGroups == 0)
    local emptyHeight = #visibleGroups == 0 and 24 or 0
    if emptyHeight > 0 then
        host.empty:ClearAllPoints()
        host.empty:SetPoint("TOPLEFT", host.spellPanel, "TOPLEFT", 12,
            -(48 + spellRows * (SPELL_BUTTON_H + GAP)))
    end
    local spellPanelHeight = 48 + spellRows * (SPELL_BUTTON_H + GAP) + emptyHeight + 8
    host.spellPanel:SetHeight(spellPanelHeight)

    local rankGroup = host.groupByName[host.selectedSpellName]
    if not (rankGroup and rankGroup.hasRanks) then
        host.rankPanel:Hide()
        host.lowerContent:SetHeight(spellPanelHeight)
        host.lowerScroll:UpdateScrollChildRect()
        return
    end

    host.rankPanel:Show()
    host.rankPanel:SetWidth(width)
    host.rankPanel:ClearAllPoints()
    host.rankPanel:SetPoint("TOPLEFT", host.spellPanel, "BOTTOMLEFT", 0, -12)
    host.rankTitle:SetText(L["Select Rank"])
    host.rankSpellName:SetText(rankGroup.name)
    host.rankSpellName:SetWidth(math.max(1, width - 150))
    Panel.FitText(host.rankSpellName, host.rankSpellName:GetWidth(), 1)

    local current = FindChoice(rankGroup.choices, host.rankSelections[rankGroup.name])
    if not current then
        current = rankGroup.defaultChoice
        host.rankSelections[rankGroup.name] = current.value
    end
    local rankButtons = {}
    local rankNumber = 0
    for i, choice in ipairs(rankGroup.choices) do
        local button = host.rankButtons[i]
        if not button then
            button = CreateRankButton(host)
            host.rankButtons[i] = button
        end
        button.group, button.choice = rankGroup, choice
        local label
        if choice.highestRank then
            label = L["Highest Rank"]
        else
            rankNumber = rankNumber + 1
            label = choice.rank or L["Rank %d"]:format(rankNumber)
        end
        local rankWidth = ButtonWidth(button, label, 66, 24)
        button:SetWidth(math.min(maxButtonWidth, rankWidth))
        button:SetSelected(choice.value == current.value)
        rankButtons[#rankButtons + 1] = button
    end
    for i = #rankGroup.choices + 1, #host.rankButtons do host.rankButtons[i]:Hide() end

    local rankRows = PlaceButtons(host.rankPanel, rankButtons, width, 42, RANK_BUTTON_H)
    local rankPanelHeight = 42 + rankRows * (RANK_BUTTON_H + GAP) + 10
    host.rankPanel:SetHeight(rankPanelHeight)
    host.lowerContent:SetHeight(spellPanelHeight + 12 + rankPanelHeight)
    host.lowerScroll:UpdateScrollChildRect()
end

local function SetCell(cell, choice, value, active)
    cell.ActiveFill:SetShown(active)
    cell.ActiveDot:SetShown(active)
    cell.edge:SetBackdropBorderColor(active and 1 or 0.65,
        active and 0.82 or 0.49, active and 0.28 or 0.27, 1)
    cell.Icon:SetTexture(choice and choice.texture or 134400)
    cell.Icon:SetShown(choice ~= nil and choice.texture ~= nil)
    cell.EmptyPlus:SetShown(choice == nil and value == nil)
    if choice then
        cell.AssignmentText:SetText(choice.name)
        local detail = choice.highestRank and L["Highest Rank"] or choice.rank
        cell.AssignmentDetail:SetText(detail or "")
        cell.AssignmentDetail:SetShown(detail ~= nil and detail ~= "")
    else
        cell.AssignmentText:SetText(value and tostring(value) or L["Unbound"])
        cell.AssignmentDetail:SetText("")
        cell.AssignmentDetail:Hide()
    end
    Panel.FitText(cell.AssignmentText, cell:GetWidth() - 16, 1)
end

local function LayoutEditor(host)
    local width = host:GetWidth()
    local gridHeight = GRID_HEADER_H + 3 * CELL_H + 2 * CELL_GAP
    host.grid:SetWidth(width)
    host.grid:SetHeight(gridHeight)
    host.grid:ClearAllPoints()
    host.grid:SetPoint("TOPLEFT", host, "TOPLEFT", 0, -44)

    local cellWidth = (width - ROW_LABEL_W - 16 - 2 * CELL_GAP) / 3
    for index, cell in ipairs(host.bindingCells) do
        local column = (index - 1) % 3
        local row = math.floor((index - 1) / 3)
        cell:SetWidth(cellWidth)
        cell:ClearAllPoints()
        cell:SetPoint("TOPLEFT", host.grid, "TOPLEFT",
            ROW_LABEL_W + 4 + column * (cellWidth + CELL_GAP),
            -GRID_HEADER_H - row * (CELL_H + CELL_GAP))
    end
    for column, header in ipairs(host.mouseHeaders) do
        header:SetWidth(cellWidth)
        header:ClearAllPoints()
        header:SetPoint("TOPLEFT", host.grid, "TOPLEFT",
            ROW_LABEL_W + 4 + (column - 1) * (cellWidth + CELL_GAP), 0)
    end
    for row, label in ipairs(host.modifierLabels) do
        label:ClearAllPoints()
        label:SetPoint("TOPLEFT", host.grid, "TOPLEFT", 0,
            -GRID_HEADER_H - (row - 1) * (CELL_H + CELL_GAP))
    end

    host.lowerScroll:ClearAllPoints()
    host.lowerScroll:SetPoint("TOPLEFT", host, "TOPLEFT", 0, -(44 + gridHeight + 12))
    host.lowerScroll:SetPoint("BOTTOMRIGHT", host, "BOTTOMRIGHT", -16, 0)
    host.searchBox:SetWidth(math.min(190, math.max(110, width - 300)))
    host.resetAll:SetWidth(ButtonWidth(host.resetAll, S:ModuleText("cc", "resetAll"), 128, 24))
    host.boundCount:ClearAllPoints()
    host.boundCount:SetWidth(118)
    host.boundCount:SetPoint("RIGHT", host.resetAll, "LEFT", -12, 0)
    RefreshEditor(host)
end

local function UpdateInfoPanel(host)
    local info = host.infoPanel
    if not info then return end

    local bindingText
    for _, modifier in ipairs(modifiers) do
        if modifier.modifier == selectedModifier then
            for _, mouse in ipairs(mouseButtons) do
                if mouse.button == selectedButton then
                    bindingText = ButtonLabel(modifier, mouse)
                    break
                end
            end
            break
        end
    end
    info.bindingValue:SetText(bindingText or L["Unbound"])

    local selected = ns.ClickCasting.GetSpell(selectedButton, selectedModifier)
    if selected == 0 then selected = nil end
    local choice = FindChoice(SpellChoices(), selected)
    if choice then
        local detail = choice.highestRank and L["Highest Rank"] or choice.rank
        info.spellValue:SetText(detail and (choice.name .. " - " .. detail) or choice.name)
    elseif selected then
        info.spellValue:SetText(tostring(selected))
    else
        info.spellValue:SetText(L["Unbound"])
    end
    Panel.FitText(info.bindingValue, info.bindingValue:GetWidth(), 2)
    Panel.FitText(info.spellValue, info.spellValue:GetWidth(), 2)
end

RefreshEditor = function(host, infoPanel)
    if not host or not host.bindingCells then return end
    if infoPanel then host.infoPanel = infoPanel end
    local choices = SpellChoices()
    local groups = BuildGroups(choices)
    host.groupByName = {}
    for _, group in ipairs(groups) do host.groupByName[group.name] = group end

    local selected = ns.ClickCasting.GetSpell(selectedButton, selectedModifier)
    if selected == 0 then selected = nil end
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
        local value = ns.ClickCasting.GetSpell(binding.button, binding.modifier)
        if value == 0 then value = nil end
        SetCell(cell, FindChoice(choices, value), value,
            binding.button == selectedButton and binding.modifier == selectedModifier)
    end

    local selectedModifierInfo
    for _, modifier in ipairs(modifiers) do
        if modifier.modifier == selectedModifier then selectedModifierInfo = modifier break end
    end
    local selectedMouseInfo = mouseButtons[tonumber(selectedButton)]
    host.bindingBadgeText:SetText(ButtonLabel(selectedModifierInfo, selectedMouseInfo))
    host.bindingBadge:SetWidth(math.ceil(host.bindingBadgeText:GetUnboundedStringWidth()) + 16)
    local bound = 0
    for _, mouse in ipairs(mouseButtons) do
        for _, modifier in ipairs(modifiers) do
            local value = ns.ClickCasting.GetSpell(mouse.button, modifier.modifier)
            if value and value ~= 0 then bound = bound + 1 end
        end
    end
    host.boundCount:SetText(L["%d / %d Bound"]:format(bound, 9))
    LayoutChoices(host, groups)
    UpdateInfoPanel(host)
end

local function SelectBinding(button, modifier)
    selectedButton, selectedModifier = button, modifier
end

local function BuildInfoPanel(info)
    if not info then return end

    info.categoryIcon = info:CreateTexture(nil, "ARTWORK")
    info.categoryIcon:SetSize(40, 40)
    info.categoryIcon:SetPoint("TOPLEFT", info, "TOPLEFT", 2, -2)
    info.categoryIcon:SetTexture(CATEGORY_ICON)
    info.categoryIcon:SetVertexColor(1, 0.78, 0.35, 1)

    info.categoryTitle = info:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    info.categoryTitle:SetPoint("TOPLEFT", info.categoryIcon, "TOPRIGHT", 10, -3)
    info.categoryTitle:SetText(S:ModuleText("cc", "title"))

    info.categoryName = info:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    info.categoryName:SetPoint("TOPLEFT", info.categoryTitle, "BOTTOMLEFT", 0, -4)
    info.categoryName:SetText(S:ModuleText("cc", "infoCategory"))

    info.bindingHeading = info:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    info.bindingHeading:SetPoint("TOPLEFT", info, "TOPLEFT", 2, -54)
    info.bindingHeading:SetText(S:ModuleText("cc", "infoBindingHeading"))

    info.bindingValue = info:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    info.bindingValue:SetPoint("TOPLEFT", info.bindingHeading, "BOTTOMLEFT", 0, -4)
    info.bindingValue:SetPoint("RIGHT", info, "RIGHT", -4, 0)
    info.bindingValue:SetJustifyH("LEFT")

    info.spellHeading = info:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    info.spellHeading:SetPoint("TOPLEFT", info.bindingValue, "BOTTOMLEFT", 0, -12)
    info.spellHeading:SetText(S:ModuleText("cc", "infoSpellHeading"))

    info.spellValue = info:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    info.spellValue:SetPoint("TOPLEFT", info.spellHeading, "BOTTOMLEFT", 0, -4)
    info.spellValue:SetPoint("RIGHT", info, "RIGHT", -4, 0)
    info.spellValue:SetJustifyH("LEFT")

    local divider = info:CreateTexture(nil, "ARTWORK")
    divider:SetPoint("TOPLEFT", info.spellValue, "BOTTOMLEFT", 0, -12)
    divider:SetPoint("RIGHT", info, "RIGHT", -4, 0)
    divider:SetHeight(1)
    divider:SetColorTexture(0.55, 0.46, 0.32, 0.65)

    info.helpHeading = info:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    info.helpHeading:SetPoint("TOPLEFT", divider, "BOTTOMLEFT", 0, -12)
    info.helpHeading:SetText(S:ModuleText("cc", "infoHelpHeading"))

    info.assignHelp = info:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    info.assignHelp:SetPoint("TOPLEFT", info.helpHeading, "BOTTOMLEFT", 0, -5)
    info.assignHelp:SetPoint("RIGHT", info, "RIGHT", -4, 0)
    info.assignHelp:SetText(S:ModuleText("cc", "editorHint") .. " " ..
        S:ModuleText("cc", "chooseSpellHint"))
    info.assignHelp:SetJustifyH("LEFT")
    info.assignHelp:SetSpacing(2)

    info.rankHeading = info:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    info.rankHeading:SetPoint("TOPLEFT", info.assignHelp, "BOTTOMLEFT", 0, -12)
    info.rankHeading:SetText(S:ModuleText("cc", "infoRankHeading"))

    info.rankHelp = info:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    info.rankHelp:SetPoint("TOPLEFT", info.rankHeading, "BOTTOMLEFT", 0, -5)
    info.rankHelp:SetPoint("RIGHT", info, "RIGHT", -4, 0)
    info.rankHelp:SetText(S:ModuleText("cc", "highestRankHint"))
    info.rankHelp:SetJustifyH("LEFT")
    info.rankHelp:SetSpacing(2)

    info.savedHeading = info:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    info.savedHeading:SetPoint("TOPLEFT", info.rankHelp, "BOTTOMLEFT", 0, -12)
    info.savedHeading:SetText(S:ModuleText("cc", "infoSavedHeading"))

    info.savedHelp = info:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    info.savedHelp:SetPoint("TOPLEFT", info.savedHeading, "BOTTOMLEFT", 0, -5)
    info.savedHelp:SetPoint("RIGHT", info, "RIGHT", -4, 0)
    info.savedHelp:SetText(S:ModuleText("cc", "bindingSaved"))
    info.savedHelp:SetJustifyH("LEFT")
    info.savedHelp:SetSpacing(2)
end

local function BuildEditor(host, infoPanel)
    host.rankSelections = {}
    host.spellButtons = {}
    host.rankButtons = {}
    host.bindingCells = {}
    host.mouseHeaders = {}
    host.modifierLabels = {}
    host.infoPanel = infoPanel
    BuildInfoPanel(infoPanel)

    local heading = host:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    heading:SetPoint("TOPLEFT", host, "TOPLEFT", 4, -4)
    heading:SetText(S:ModuleText("cc", "assignmentHeading"))

    local boundCount = host:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    boundCount:SetJustifyH("RIGHT")
    host.boundCount = boundCount

    local reset = Panel.Plate(host, "GameFontHighlightSmall")
    reset:SetHeight(24)
    reset:SetWidth(140)
    reset:SetPoint("TOPRIGHT", host, "TOPRIGHT", -2, -2)
    SetButtonText(reset, S:ModuleText("cc", "resetAll"))
    reset:SetScript("OnClick", function()
        ns.ButtonSound()
        for _, mouse in ipairs(mouseButtons) do
            for _, modifier in ipairs(modifiers) do
                ns.ClickCasting.SetSpell(mouse.button, modifier.modifier, 0)
            end
        end
        RefreshEditor(host)
    end)
    host.resetAll = reset

    local grid = CreateFrame("Frame", nil, host)
    grid:SetSize(1, 1)
    host.grid = grid

    local modifierHeader = host:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    modifierHeader:SetPoint("TOPLEFT", grid, "TOPLEFT", 4, 0)
    modifierHeader:SetWidth(ROW_LABEL_W - 4)
    modifierHeader:SetText(L["Modifier"])

    for column, mouse in ipairs(mouseButtons) do
        local label = host:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
        label:SetJustifyH("CENTER")
        label:SetText(mouse.label)
        host.mouseHeaders[column] = label
    end

    for row, modifier in ipairs(modifiers) do
        local label = host:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        label:SetSize(ROW_LABEL_W - 4, CELL_H)
        label:SetJustifyH("LEFT")
        label:SetText(modifier.label)
        host.modifierLabels[row] = label

        for column, mouse in ipairs(mouseButtons) do
            local cell = CreateFrame("Button", nil, grid, "BackdropTemplate")
            cell:SetHeight(CELL_H)
            Panel.Box(cell, 0.5)
            cell.Background = cell:CreateTexture(nil, "BACKGROUND")
            cell.Background:SetAllPoints()
            cell.Background:SetColorTexture(0.025, 0.023, 0.02, 0.45)
            cell.ActiveFill = cell:CreateTexture(nil, "BACKGROUND", nil, 1)
            cell.ActiveFill:SetAllPoints()
            cell.ActiveFill:SetColorTexture(1, 0.73, 0.22, 0.16)
            cell.ActiveFill:Hide()
            cell.Hover = cell:CreateTexture(nil, "HIGHLIGHT")
            cell.Hover:SetAllPoints()
            cell.Hover:SetColorTexture(0.72, 0.54, 0.28, 0.16)
            cell.edge = Panel.ThickEdge(cell)

            cell.binding = { button = mouse.button, modifier = modifier.modifier }
            cell.Icon = cell:CreateTexture(nil, "ARTWORK")
            cell.Icon:SetSize(22, 22)
            cell.Icon:SetPoint("TOPLEFT", cell, "TOPLEFT", 8, -8)
            cell.Icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)

            cell.EmptyPlus = cell:CreateFontString(nil, "OVERLAY", "GameFontNormal")
            cell.EmptyPlus:SetPoint("TOPLEFT", cell, "TOPLEFT", 10, -8)
            cell.EmptyPlus:SetText("+")

            cell.ActiveDot = cell:CreateTexture(nil, "OVERLAY")
            cell.ActiveDot:SetSize(7, 7)
            cell.ActiveDot:SetPoint("TOPRIGHT", cell, "TOPRIGHT", -8, -8)
            cell.ActiveDot:SetColorTexture(1, 0.73, 0.22, 1)
            cell.ActiveDot:Hide()

            cell.AssignmentText = cell:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            cell.AssignmentText:SetPoint("BOTTOMLEFT", cell, "BOTTOMLEFT", 8, 19)
            cell.AssignmentText:SetPoint("BOTTOMRIGHT", cell, "BOTTOMRIGHT", -8, 19)
            cell.AssignmentText:SetJustifyH("LEFT")
            cell.AssignmentText:SetWordWrap(false)

            cell.AssignmentDetail = cell:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
            cell.AssignmentDetail:SetPoint("BOTTOMLEFT", cell, "BOTTOMLEFT", 8, 5)
            cell.AssignmentDetail:SetPoint("BOTTOMRIGHT", cell, "BOTTOMRIGHT", -8, 5)
            cell.AssignmentDetail:SetJustifyH("LEFT")
            cell.AssignmentDetail:SetWordWrap(false)

            cell:SetScript("OnClick", function(self)
                SelectBinding(self.binding.button, self.binding.modifier)
                ns.ButtonSound()
                RefreshEditor(host)
            end)
            cell:SetScript("OnReceiveDrag", function(self) DropCursorSpell(host, self) end)
            host.bindingCells[(row - 1) * 3 + column] = cell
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
    spellHeading:SetPoint("TOPLEFT", spellPanel, "TOPLEFT", 12, -9)
    spellHeading:SetText(L["Choose Spell"])

    local badge = CreateFrame("Frame", nil, spellPanel, "BackdropTemplate")
    badge:SetHeight(22)
    Panel.Box(badge, 0.42)
    host.bindingBadge = badge
    local badgeText = badge:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    badgeText:SetPoint("LEFT", badge, "LEFT", 8, 0)
    badgeText:SetPoint("RIGHT", badge, "RIGHT", -8, 0)
    badgeText:SetJustifyH("CENTER")
    host.bindingBadgeText = badgeText
    badge:SetPoint("LEFT", spellHeading, "RIGHT", 8, 0)

    local search = CreateFrame("EditBox", nil, spellPanel, "SearchBoxTemplate")
    search:SetHeight(22)
    search:SetPoint("TOPRIGHT", spellPanel, "TOPRIGHT", -12, -7)
    search:SetAutoFocus(false)
    if search.Instructions then search.Instructions:SetText(L["Search spells"]) end
    host.searchBox = search

    local noneButton = Panel.Plate(spellPanel, "GameFontHighlightSmall")
    noneButton:SetHeight(SPELL_BUTTON_H)
    noneButton:SetScript("OnClick", function()
        host.selectedSpellName = nil
        ns.ButtonSound()
        ns.ClickCasting.SetSpell(selectedButton, selectedModifier, 0)
        RefreshEditor(host)
    end)
    host.noneButton = noneButton

    local empty = spellPanel:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    empty:SetText(L["No spells found"])
    empty:Hide()
    host.empty = empty

    local rankPanel = CreateFrame("Frame", nil, content, "BackdropTemplate")
    Panel.Box(rankPanel, 0.34)
    rankPanel:Hide()
    host.rankPanel = rankPanel

    local rankTitle = rankPanel:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    rankTitle:SetPoint("TOPLEFT", rankPanel, "TOPLEFT", 12, -9)
    host.rankTitle = rankTitle

    local rankSpellName = rankPanel:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    rankSpellName:SetPoint("LEFT", rankTitle, "RIGHT", 6, 0)
    host.rankSpellName = rankSpellName

    search:HookScript("OnTextChanged", function()
        if host.bindingCells then RefreshEditor(host) end
    end)
    host:SetScript("OnSizeChanged", function() LayoutEditor(host) end)
    LayoutEditor(host)
    RefreshEditor(host)
end

ns.ClickCastingEditor = {
    Build = BuildEditor,
    Refresh = RefreshEditor,
    SelectBinding = SelectBinding,
}
