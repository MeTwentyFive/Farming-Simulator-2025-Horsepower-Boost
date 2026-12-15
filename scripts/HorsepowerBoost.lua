HorsepowerBoost = {
    enabled = true,
    globalPercent = 20,
    extraWear = true
}

local mod = HorsepowerBoost
local modName = g_currentModName
local specName = modName .. ".tractorBoostSettings"
local tractorCategories = {
    TRACTORSS = true,
    TRACTORSM = true,
    TRACTORSL = true
}
local settingsDirectory = getUserProfileAppPath() .. "modSettings/" .. modName
local settingsPath = settingsDirectory .. "/settings.xml"
local settingsSchema = XMLSchema.new("HorsepowerBoostSettings")
settingsSchema:register(XMLValueType.BOOL, "settings#enabled")
settingsSchema:register(XMLValueType.INT, "settings#globalPercent")
settingsSchema:register(XMLValueType.BOOL, "settings#extraWear")

function mod.text(key)
    return g_i18n:getText(key, modName)
end

function mod:loadMap()
    local xml = XMLFile.loadIfExists("HorsepowerBoostSettings", settingsPath, settingsSchema)
    if xml ~= nil then
        self.enabled = xml:getValue("settings#enabled", true)
        self.globalPercent = TractorBoostSettings.normalizePercent(xml:getValue("settings#globalPercent"), 20)
        self.extraWear = xml:getValue("settings#extraWear", true)
        xml:delete()
    else
        self.enabled, self.globalPercent, self.extraWear = true, 20, true
    end
end

function mod:saveSettings()
    createFolder(getUserProfileAppPath() .. "modSettings")
    createFolder(settingsDirectory)
    local xml = XMLFile.create("HorsepowerBoostSettings", settingsPath, "settings", settingsSchema)
    if xml ~= nil then
        xml:setValue("settings#enabled", self.enabled)
        xml:setValue("settings#globalPercent", self.globalPercent)
        xml:setValue("settings#extraWear", self.extraWear)
        xml:save()
        xml:delete()
    end
end

local function isTractor(vehicle)
    local storeItem = g_storeManager:getItemByXMLFilename(vehicle.configFileName)
    if storeItem ~= nil then
        for _, categoryName in ipairs(storeItem.categoryNames) do
            if tractorCategories[categoryName] then
                return true
            end
        end
    end
    return false
end

function mod.getCurrentVehicle()
    if g_localPlayer ~= nil then
        return g_localPlayer:getCurrentVehicle()
    end
end

function mod.getCurrentTractor()
    local vehicle = mod.getCurrentVehicle()
    if vehicle ~= nil and vehicle.getMotor ~= nil and vehicle.isServer and isTractor(vehicle) then
        return vehicle
    end
end

local function refreshMotorPhysics(vehicle)
    local spec = vehicle.spec_motorized
    if vehicle.isAddedToPhysics and not vehicle.isDeleting and not vehicle.isDeleted
        and spec.motorizedNode ~= nil and next(spec.differentials) ~= nil then
        vehicle:updateMotorProperties()
    end
end

local function disableBoost(vehicle)
    local boost = vehicle.hpbBoostState
    if boost == nil then
        return
    end

    vehicle.hpbBoostState = nil
    local motor = boost.motor
    motor.getTorqueCurveValue = boost.originalOverride
    motor.peakMotorTorque = boost.peakMotorTorque
    motor.peakMotorPower = boost.peakMotorPower
    if vehicle:getMotor() == motor then
        refreshMotorPhysics(vehicle)
    end
end

local function applyBoostPercent(vehicle, boost)
    local percent = vehicle.hpbBoostPercent or mod.globalPercent
    boost.percent = percent
    boost.multiplier = 1 + percent / 100
    boost.motor.peakMotorTorque = boost.peakMotorTorque * boost.multiplier
    boost.motor.peakMotorPower = boost.peakMotorPower * boost.multiplier
    refreshMotorPhysics(vehicle)
end

function mod:applySettings()
    local vehicle = self.getCurrentVehicle()
    if vehicle ~= nil and vehicle.hpbBoostState ~= nil then
        if self.enabled then
            applyBoostPercent(vehicle, vehicle.hpbBoostState)
        else
            disableBoost(vehicle)
        end
    end
    if vehicle ~= nil then
        vehicle:requestActionEventUpdate()
    end
end

local function toggleBoost(vehicle)
    if not mod.enabled or mod.getCurrentVehicle() ~= vehicle or not vehicle:getIsActiveForInput(true) then
        return
    end

    local message = mod.text("hpb_disabled")
    if vehicle.hpbBoostState ~= nil then
        disableBoost(vehicle)
    else
        local motor = vehicle:getMotor()
        if motor == nil then
            return
        end

        local boost = {
            motor = motor,
            originalOverride = rawget(motor, "getTorqueCurveValue"),
            peakMotorTorque = motor.peakMotorTorque,
            peakMotorPower = motor.peakMotorPower
        }
        vehicle.hpbBoostState = boost

        -- The stock function accounts for damage and supplies the physics torque samples.
        local getTorqueCurveValue = motor.getTorqueCurveValue
        motor.getTorqueCurveValue = function(self, rpm)
            return getTorqueCurveValue(self, rpm) * boost.multiplier
        end
        applyBoostPercent(vehicle, boost)
        message = string.format(mod.text("hpb_enabled"), boost.percent)
    end

    g_currentMission:addIngameNotification(FSBaseMission.INGAME_NOTIFICATION_OK, message)
end

Motorized.onRegisterActionEvents = Utils.appendedFunction(Motorized.onRegisterActionEvents,
    function(vehicle, _, isActiveForInputIgnoreSelection)
        if not (mod.enabled and vehicle.isClient and vehicle.isServer and isActiveForInputIgnoreSelection)
            or not isTractor(vehicle) then
            return
        end

        local _, eventId = vehicle:addActionEvent(vehicle.spec_motorized.actionEvents,
            InputAction.HPB_TOGGLE_TRACTOR_BOOST, vehicle, toggleBoost, false, true, false, true, nil)
        if eventId ~= nil then
            g_inputBinding:setActionEventTextPriority(eventId, GS_PRIO_NORMAL)
            g_inputBinding:setActionEventText(eventId, mod.text("input_HPB_TOGGLE_TRACTOR_BOOST"))
        end
    end)

Motorized.onStateChange = Utils.appendedFunction(Motorized.onStateChange,
    function(vehicle, state, leavingVehicle)
        if state == VehicleStateChange.LEAVE_VEHICLE and leavingVehicle == vehicle then
            disableBoost(vehicle)
        end
    end)

Motorized.onAIJobStarted = Utils.prependedFunction(Motorized.onAIJobStarted, disableBoost)

Motorized.onUpdateTick = Utils.appendedFunction(Motorized.onUpdateTick, function(vehicle, dt)
    local boost = vehicle.hpbBoostState
    if boost ~= nil and mod.enabled and mod.extraWear and vehicle.isServer
        and vehicle.addDamageAmount ~= nil and vehicle:getIsMotorStarted() then
        -- One additional percentage point of condition per minute at +20%.
        local extraDamagePerMinute = 0.01 * boost.percent / 20
        vehicle:addDamageAmount(extraDamagePerMinute * dt / 60000)
    end
end)

function mod:draw()
    local vehicle = self.getCurrentVehicle()
    if not self.enabled or vehicle == nil or vehicle.hpbBoostState == nil or g_gui:getIsGuiVisible() then
        return
    end
    setTextAlignment(RenderText.ALIGN_CENTER)
    setTextBold(true)
    setTextColor(1, 0.7, 0.26, 1)
    renderText(0.9, 0.23, 0.018, self.text("hpb_indicator"))
    setTextColor(1, 1, 1, 1)
    setTextBold(false)
    setTextAlignment(RenderText.ALIGN_LEFT)
end

TypeManager.finalizeTypes = Utils.prependedFunction(TypeManager.finalizeTypes, function(typeManager)
    if typeManager.typeName == "vehicle" then
        for typeName, entry in pairs(typeManager.types) do
            if TractorBoostSettings.prerequisitesPresent(entry.specializations)
                and entry.specializationsByName[specName] == nil then
                typeManager:addSpecialization(typeName, specName)
            end
        end
    end
end)

addModEventListener(mod)
