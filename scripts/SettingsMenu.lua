local mod = HorsepowerBoost
local text = mod.text
local optionRowProfile = "fs25_multiTextOptionContainer"
local transparent = {0, 0, 0, 0}

local function addOption(frame, layout, labelKey, texts, onChange)
    local row = BitmapElement.new(frame)
    row:applyProfile(optionRowProfile)
    layout:addElement(row)

    local label = TextElement.new(frame)
    row:addElement(label)
    label:applyProfile("fs25_settingsMultiTextOptionTitle")
    label:setText(text(labelKey))

    local option = MultiTextOptionElement.new(frame)
    row:addElement(option)
    option:applyProfile("fs25_settingsMultiTextOption")
    option:setTexts(texts)
    option.onClickCallback = function()
        onChange(option:getState())
    end
    row:onGuiSetupFinished()
    if layout.addFocusListener ~= nil then
        layout:addFocusListener(row)
    end
    return option, row
end

local function addSettings(frame, layout)
    local header = TextElement.new(frame)
    -- The stock frame skips named section headings when recoloring bitmap option rows.
    header.name = "sectionHeader"
    layout:addElement(header)
    header:applyProfile("fs25_settingsSectionHeader")
    header:setText(text("hpb_settings_heading"))

    local offOn = {text("hpb_off"), text("hpb_on")}
    local percentages = {}
    local tractorPercentages = {text("hpb_use_global")}
    for percent = 5, 100, 5 do
        local label = string.format("+%d%%", percent)
        table.insert(percentages, label)
        table.insert(tractorPercentages, label)
    end

    local function saveGlobalSettings()
        mod:applySettings()
        mod:saveSettings()
    end

    local enabled, enabledRow = addOption(frame, layout, "hpb_settings_enabled", offOn, function(index)
        mod.enabled = index == 2
        saveGlobalSettings()
    end)

    local strength, strengthRow = addOption(frame, layout, "hpb_settings_strength", percentages, function(index)
        mod.globalPercent = index * 5
        saveGlobalSettings()
    end)

    local wear, wearRow = addOption(frame, layout, "hpb_settings_wear", offOn, function(index)
        mod.extraWear = index == 2
        mod:saveSettings()
    end)

    local tractor, tractorRow = addOption(frame, layout, "hpb_settings_tractor", tractorPercentages, function(index)
        local vehicle = mod.getCurrentTractor()
        if vehicle ~= nil then
            vehicle.hpbBoostPercent = TractorBoostSettings.normalizePercent((index - 1) * 5)
            mod:applySettings()
        end
    end)

    frame.hpbMenu = {
        enabled = enabled,
        strength = strength,
        wear = wear,
        tractor = tractor,
        tractorPercentages = tractorPercentages,
        header = header,
        rows = {enabledRow, strengthRow, wearRow, tractorRow}
    }
end

local function matchRowColors(frame, layout, menu)
    local colors = {}
    for _, element in ipairs(layout.elements) do
        if element == menu.header then
            break
        end
        if element.profile == optionRowProfile and element.overlay ~= nil and element:getIsVisible() then
            local color = GuiOverlay.getOverlayColor(element.overlay)
            if color ~= nil then
                table.insert(colors, color)
                if #colors == 2 then
                    break
                end
            end
        end
    end

    local stockColors = frame.COLOR_ALTERNATING or {}
    local first = colors[1] or stockColors[false] or stockColors[true] or transparent
    local second = colors[2] or stockColors[true] or first
    for index, row in ipairs(menu.rows) do
        local color = index % 2 == 1 and first or second
        row:setImageColor(nil, unpack(color))
    end
end

local function refreshSettings(frame)
    local layout = frame.gameSettingsLayout or frame.generalSettingsLayout
    if layout == nil then
        return
    end

    if frame.hpbMenu == nil then
        addSettings(frame, layout)
    end

    local menu = frame.hpbMenu
    matchRowColors(frame, layout, menu)
    if FocusManager.currentFocusData ~= nil and menu.focusContext ~= FocusManager.currentFocusData then
        menu.focusContext = FocusManager.currentFocusData
        for _, row in ipairs(menu.rows) do
            FocusManager:loadElementFromCustomValues(row, row.focusId)
        end
    end

    menu.enabled:setState(mod.enabled and 2 or 1)
    menu.strength:setState(mod.globalPercent / 5)
    menu.wear:setState(mod.extraWear and 2 or 1)
    local vehicle = mod.getCurrentTractor()
    if vehicle ~= nil then
        menu.tractor:setTexts(menu.tractorPercentages)
        menu.tractor:setState(1 + (vehicle.hpbBoostPercent or 0) / 5)
        menu.tractor:setDisabled(false)
    else
        menu.tractor:setTexts({text("hpb_enter_tractor")})
        menu.tractor:setState(1)
        menu.tractor:setDisabled(true)
    end
    layout:invalidateLayout()
    layout:focusLinkCells()
end

if InGameMenuSettingsFrame ~= nil and InGameMenuSettingsFrame.onFrameOpen ~= nil then
    InGameMenuSettingsFrame.onFrameOpen = Utils.appendedFunction(InGameMenuSettingsFrame.onFrameOpen, refreshSettings)
else
    local listener = {}
    function listener:loadMap()
        local frame = g_inGameMenu and g_inGameMenu.pageSettings
        if frame ~= nil and frame.onFrameOpen ~= nil then
            frame.onFrameOpen = Utils.appendedFunction(frame.onFrameOpen, refreshSettings)
        end
    end
    addModEventListener(listener)
end
