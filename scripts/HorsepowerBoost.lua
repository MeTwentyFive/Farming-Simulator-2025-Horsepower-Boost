HorsepowerBoost = {
    enabled = true,
    globalPercent = 20,
    extraWear = true,
    diagnostics = false
}

local mod = HorsepowerBoost
local modName = g_currentModName
local specName = modName .. ".tractorBoostSettings"
local activeBoosts = {}
local diagnosticVehicles = {}
local diagnosticVehicleId = 0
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
settingsSchema:register(XMLValueType.BOOL, "settings#diagnostics")

function mod.text(key)
    return g_i18n:getText(key, modName)
end

function mod:loadMap()
    self.diagnostics = false
    local xml = XMLFile.loadIfExists("HorsepowerBoostSettings", settingsPath, settingsSchema)
    if xml ~= nil then
        self.enabled = xml:getValue("settings#enabled", true)
        self.globalPercent = TractorBoostSettings.normalizePercent(xml:getValue("settings#globalPercent"), 20)
        self.extraWear = xml:getValue("settings#extraWear", true)
        self.diagnostics = xml:getValue("settings#diagnostics", false)
        xml:delete()
    else
        self.enabled, self.globalPercent, self.extraWear = true, 20, true
    end
    if self.diagnostics then
        Logging.info("[HorsepowerBoost] diagnostics enabled")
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
        xml:setValue("settings#diagnostics", self.diagnostics)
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

local function canRefreshMotorPhysics(vehicle)
    local spec = vehicle.spec_motorized
    return vehicle.isAddedToPhysics and not vehicle.isDeleting and not vehicle.isDeleted
        and spec.motorizedNode ~= nil and next(spec.differentials) ~= nil
end

local function refreshMotorPhysics(vehicle)
    if canRefreshMotorPhysics(vehicle) then
        vehicle:updateMotorProperties()
        return true
    end
    return false
end

local function logTorque(vehicle, event, refreshed)
    local diagnostic = diagnosticVehicles[vehicle]
    if diagnostic == nil then
        return
    end

    local motor = vehicle:getMotor()
    if motor ~= diagnostic.motor then
        Logging.info("[HorsepowerBoost] event=%s tractor=%d result=SKIP reason=motor_changed", event, diagnostic.id)
        return
    end

    local boost = activeBoosts[vehicle]
    local expected = boost ~= nil and boost.multiplier or 1
    local torques, speeds = motor:getTorqueAndSpeedValues()
    local peak, baselinePeak, maxError = 0, 0, 0
    for index, torque in ipairs(torques) do
        local baseline = diagnostic.baseTorque(motor, speeds[index] * 30 / math.pi)
        peak = math.max(peak, math.abs(torque))
        baselinePeak = math.max(baselinePeak, math.abs(baseline))
        maxError = math.max(maxError, math.abs(torque - baseline * expected))
    end
    local relativeError = baselinePeak > 0 and maxError / baselinePeak or math.huge
    local ratio = baselinePeak > 0 and peak / baselinePeak or 0
    local peakTorqueRatio = motor.peakMotorTorque / diagnostic.peakMotorTorque
    local peakPowerRatio = motor.peakMotorPower / diagnostic.peakMotorPower
    local passed = relativeError <= 0.001 and math.abs(peakTorqueRatio - expected) <= 0.001
        and math.abs(peakPowerRatio - expected) <= 0.001
    Logging.info("[HorsepowerBoost] event=%s tractor=%d expected=%.4f measured=%.4f error=%.6f peakTorque=%.4f peakPower=%.4f refresh=%s result=%s",
        event, diagnostic.id, expected, ratio, relativeError, peakTorqueRatio, peakPowerRatio, tostring(refreshed),
        passed and "PASS" or "FAIL")
end

local function logWear(vehicle, diagnostic)
    local boost = activeBoosts[vehicle]
    Logging.info("[HorsepowerBoost] event=wear tractor=%d active=%s engine=%s enabled=%s seconds=%.2f eligible=%.2f extraDamage=%.8f",
        diagnostic.id, tostring(boost ~= nil), tostring(vehicle:getIsMotorStarted()), tostring(mod.extraWear),
        diagnostic.elapsed / 1000, diagnostic.wearTime / 1000, diagnostic.damage)
    diagnostic.elapsed, diagnostic.wearTime, diagnostic.damage = 0, 0, 0
end

local function resetWearSample(vehicle)
    local diagnostic = diagnosticVehicles[vehicle]
    if diagnostic ~= nil then
        if diagnostic.elapsed > 0 then
            logWear(vehicle, diagnostic)
        end
    end
end

local function disableBoost(vehicle, reason)
    local boost = activeBoosts[vehicle]
    if boost == nil then
        return
    end

    resetWearSample(vehicle)
    activeBoosts[vehicle] = nil
    local motor = boost.motor
    -- A later override may still call our wrapper. Make that wrapper neutral before restoring it.
    if motor.getTorqueCurveValue == boost.torqueOverride then
        motor.getTorqueCurveValue = boost.originalOverride
    end
    if motor.peakMotorTorque == boost.peakMotorTorque * boost.multiplier then
        motor.peakMotorTorque = boost.peakMotorTorque
    end
    if motor.peakMotorPower == boost.peakMotorPower * boost.multiplier then
        motor.peakMotorPower = boost.peakMotorPower
    end
    boost.multiplier = 1
    local refreshed = vehicle:getMotor() == motor and refreshMotorPhysics(vehicle)
    logTorque(vehicle, reason, refreshed)
end

local function applyBoostPercent(vehicle, boost)
    local percent = vehicle.hpbBoostPercent or mod.globalPercent
    if boost.percent == percent then
        return
    end
    if vehicle:getMotor() ~= boost.motor or not canRefreshMotorPhysics(vehicle) then
        disableBoost(vehicle, "unavailable")
        return
    end
    local event = boost.percent == nil and "on" or "percent"
    if boost.percent ~= nil then
        resetWearSample(vehicle)
    end
    boost.percent = percent
    boost.multiplier = 1 + percent / 100
    boost.motor.peakMotorTorque = boost.peakMotorTorque * boost.multiplier
    boost.motor.peakMotorPower = boost.peakMotorPower * boost.multiplier
    logTorque(vehicle, event, refreshMotorPhysics(vehicle))
end

function mod:applySettings()
    for vehicle, boost in pairs(activeBoosts) do
        if self.enabled then
            applyBoostPercent(vehicle, boost)
        else
            disableBoost(vehicle, "master_off")
        end
    end
    local vehicle = self.getCurrentVehicle()
    if vehicle ~= nil then
        vehicle:requestActionEventUpdate()
    end
end

local function toggleBoost(vehicle)
    if not mod.enabled or mod.getCurrentVehicle() ~= vehicle or not vehicle:getIsActiveForInput(true, true) then
        return
    end

    local message = mod.text("hpb_disabled")
    if activeBoosts[vehicle] ~= nil then
        disableBoost(vehicle, "off")
    else
        local motor = vehicle:getMotor()
        if motor == nil or not canRefreshMotorPhysics(vehicle) then
            if mod.diagnostics then
                Logging.info("[HorsepowerBoost] event=rejected reason=physics_unavailable")
            end
            return
        end

        resetWearSample(vehicle)
        local getTorqueCurveValue = motor.getTorqueCurveValue
        local boost = {
            motor = motor,
            multiplier = 1,
            originalOverride = rawget(motor, "getTorqueCurveValue"),
            peakMotorTorque = motor.peakMotorTorque,
            peakMotorPower = motor.peakMotorPower
        }
        activeBoosts[vehicle] = boost

        -- The stock function accounts for damage and supplies the physics torque samples.
        boost.torqueOverride = function(self, rpm)
            return getTorqueCurveValue(self, rpm) * boost.multiplier
        end
        motor.getTorqueCurveValue = boost.torqueOverride
        if mod.diagnostics then
            local diagnostic = diagnosticVehicles[vehicle]
            if diagnostic == nil then
                diagnosticVehicleId = diagnosticVehicleId + 1
                diagnostic = {id = diagnosticVehicleId, elapsed = 0, wearTime = 0, damage = 0}
                diagnosticVehicles[vehicle] = diagnostic
            end
            diagnostic.motor = motor
            diagnostic.baseTorque = getTorqueCurveValue
            diagnostic.peakMotorTorque = boost.peakMotorTorque
            diagnostic.peakMotorPower = boost.peakMotorPower
        end
        applyBoostPercent(vehicle, boost)
        message = string.format(mod.text("hpb_enabled"), boost.percent)
    end

    g_currentMission:addIngameNotification(FSBaseMission.INGAME_NOTIFICATION_OK, message)
end

Motorized.onRegisterActionEvents = Utils.appendedFunction(Motorized.onRegisterActionEvents,
    function(vehicle)
        if not (mod.enabled and vehicle.isClient and vehicle.isServer
            and vehicle:getIsActiveForInput(true, true) and isTractor(vehicle)) then
            return
        end

        local _, eventId = vehicle:addActionEvent(vehicle.spec_motorized.actionEvents,
            InputAction.HPB_TOGGLE_TRACTOR_BOOST, vehicle, toggleBoost, false, true, false, true, nil)
        if eventId ~= nil then
            g_inputBinding:setActionEventTextPriority(eventId, GS_PRIO_NORMAL)
            g_inputBinding:setActionEventText(eventId, mod.text("input_HPB_TOGGLE_TRACTOR_BOOST"))
        end
    end)

Motorized.onDelete = Utils.appendedFunction(Motorized.onDelete,
    function(vehicle)
        activeBoosts[vehicle] = nil
        diagnosticVehicles[vehicle] = nil
    end)

Motorized.onUpdateTick = Utils.appendedFunction(Motorized.onUpdateTick, function(vehicle, dt)
    local boost = activeBoosts[vehicle]
    if boost ~= nil and (vehicle:getMotor() ~= boost.motor or not canRefreshMotorPhysics(vehicle)) then
        disableBoost(vehicle, "unavailable")
        boost = nil
    end
    local diagnostic = diagnosticVehicles[vehicle]
    if boost ~= nil and mod.enabled and mod.extraWear and vehicle.isServer
        and vehicle.addDamageAmount ~= nil and vehicle:getIsMotorStarted() then
        -- One additional percentage point of condition per minute at +20%.
        local extraDamagePerMinute = 0.01 * boost.percent / 20
        local before = diagnostic ~= nil and vehicle:getDamageAmount()
        vehicle:addDamageAmount(extraDamagePerMinute * dt / 60000)
        if diagnostic ~= nil then
            diagnostic.damage = diagnostic.damage + vehicle:getDamageAmount() - before
            diagnostic.wearTime = diagnostic.wearTime + dt
        end
    end
    if diagnostic ~= nil then
        diagnostic.elapsed = diagnostic.elapsed + dt
        if diagnostic.elapsed >= 10000 then
            logWear(vehicle, diagnostic)
            logTorque(vehicle, "sample", false)
        end
    end
end)

function mod:draw()
    local vehicle = self.getCurrentVehicle()
    if not self.enabled or vehicle == nil or activeBoosts[vehicle] == nil or g_gui:getIsGuiVisible() then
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
