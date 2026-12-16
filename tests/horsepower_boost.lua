local fixture = dofile("tests/game_fixture.lua")
local emitLog = arg[1] == "--emit-log"

local function test(name, run)
    local ok, failure = xpcall(function()
        run(fixture.newGame())
    end, debug.traceback)
    if not ok then
        io.stderr:write("FAIL: ", name, "\n", failure, "\n")
        os.exit(1)
    end
    print("PASS: " .. name)
end

local function near(actual, expected)
    assert(math.abs(actual - expected) < 1e-9, string.format("expected %.9f, got %.9f", expected, actual))
end

test("Boost scales torque and power without changing RPM and restores stock torque", function(game)
    local tractor = game:newVehicle()
    local other = game:newVehicle()
    local baseline = game.physics[tractor]
    local toggle = game:enter(tractor)

    toggle()
    near(game.physics[tractor].torque, baseline.torque * 1.2)
    near(game.physics[tractor].rpm, baseline.rpm)
    near(game.physics[tractor].maxRpm, baseline.maxRpm)
    near(tractor:getMotor().peakMotorPower, 192)
    near(tractor:getMotor().peakMotorTorque, 3)
    near(game.physics[other].torque, baseline.torque)
    assert(game.notification == "Horsepower boost on (+20%)")

    tractor.damage = 1
    tractor:updateMotorProperties()
    near(game.physics[tractor].torque, 0.7 * 1.2)

    toggle()
    near(game.physics[tractor].torque, 0.7)
    near(tractor:getMotor().peakMotorPower, 160)
    near(tractor:getMotor().peakMotorTorque, 2.5)
    assert(rawget(tractor:getMotor(), "getTorqueCurveValue") == nil)
    assert(game.notification == "hpb_disabled")
    assert(#game.logs == 0, "diagnostics must be quiet by default")

    toggle()
    tractor:onStateChange(game.env.VehicleStateChange.LEAVE_VEHICLE, tractor)
    game.currentVehicle = nil
    near(game.physics[tractor].torque, 0.7 * 1.2)
end)

test("A borrowed tractor keeps boost during an AI handoff and while unattended", function(game)
    local tractor = game:newVehicle("contract")
    local baseline = game.physics[tractor].torque
    local toggle = game:enter(tractor)
    toggle()

    tractor:onAIJobStarted()
    assert(tractor:getMotor().shiftMode == 1)
    assert(not tractor:getIsActiveForInput(true))
    near(game.physics[tractor].torque, baseline * 1.2)

    tractor:onStateChange(game.env.VehicleStateChange.LEAVE_VEHICLE, tractor)
    game:enter(game:newVehicle())
    toggle()
    tractor.running = true
    tractor:onUpdateTick(60000)
    near(game.physics[tractor].torque, baseline * 1.2)
    near(tractor.damage, 0.51)

    local aiToggle = game:enter(tractor)
    aiToggle()
    near(game.physics[tractor].torque, 1 - 0.51 * 0.3)
    aiToggle()
    near(game.physics[tractor].torque, (1 - 0.51 * 0.3) * 1.2)
end)

test("Boost input is restricted to the local eligible tractor", function(game)
    assert(game:enter(game:newVehicle("harvester")) == nil)

    local tractor = game:newVehicle()
    assert(game:enter(tractor) ~= nil)
    game.currentVehicle = nil
    tractor:onRegisterActionEvents(false, false)
    assert(tractor.spec_motorized.actionEvents.toggle == nil)

    tractor.isServer = false
    assert(game:enter(tractor) == nil)
end)

test("Wear follows the boost percentage, engine, and wear setting", function(game)
    local tractor = game:newVehicle()
    tractor.damage = 0
    tractor.hpbBoostPercent = 40
    tractor.running = true
    game:enter(tractor)()
    near(game.physics[tractor].torque, 1.4)

    tractor:onUpdateTick(30000)
    near(tractor.damage, 0.01)
    tractor.running = false
    tractor:onUpdateTick(30000)
    near(tractor.damage, 0.01)

    tractor.running = true
    game.mod.extraWear = false
    tractor:onUpdateTick(30000)
    near(tractor.damage, 0.01)
end)

test("Global settings reach unattended tractors and the master switch clears every boost", function(game)
    local unattended = game:newVehicle("contract")
    local overridden = game:newVehicle()
    overridden.hpbBoostPercent = 40
    game:enter(unattended)()
    local toggle = game:enter(overridden)
    toggle()

    game.mod.globalPercent = 35
    game.mod:applySettings()
    near(game.physics[unattended].torque, 0.85 * 1.35)
    near(game.physics[overridden].torque, 0.85 * 1.4)

    game.mod.enabled = false
    game.mod:applySettings()
    assert(overridden.actionUpdateRequested)
    near(game.physics[unattended].torque, 0.85)
    near(game.physics[overridden].torque, 0.85)
    toggle()
    near(overridden:getMotor().peakMotorPower, 160)
end)

test("Deleted tractors are no longer updated by global settings", function(game)
    local tractor = game:newVehicle()
    game:enter(tractor)()
    tractor:onDelete()
    tractor.getMotor = function()
        error("accessed a deleted tractor")
    end

    game.currentVehicle = nil
    game.mod.globalPercent = 35
    game.mod:applySettings()
end)

test("Global settings and tractor overrides survive reload", function(game)
    game.mod.enabled = false
    game.mod.extraWear = false
    game.mod.globalPercent = 30
    game.mod:saveSettings()
    game.mod.enabled = true
    game.mod.extraWear = true
    game.mod.globalPercent = 20
    game.mod:loadMap()
    assert(not game.mod.enabled and not game.mod.extraWear and game.mod.globalPercent == 30)

    local saved = fixture.newXmlFile()
    local vehicleKey = "vehicles.vehicle(0)"
    local specializationKey = vehicleKey .. ".FS25_HorsepowerBoost.tractorBoostSettings"
    local tractor = game:newVehicle()
    tractor.hpbBoostPercent = 40
    game.settings.saveToXMLFile(tractor, saved, specializationKey)

    local restored = game:newVehicle()
    game.settings.onLoad(restored, {xmlFile = saved, key = vehicleKey})
    assert(restored.hpbBoostPercent == 40)

    local defaults = game:newVehicle()
    game.settings.onLoad(defaults, {xmlFile = fixture.newXmlFile(), key = vehicleKey})
    assert(defaults.hpbBoostPercent == nil)
    game.settings.onLoad(defaults, {xmlFile = saved, key = vehicleKey, resetVehicles = true})
    assert(defaults.hpbBoostPercent == nil)
    local defaultSave = fixture.newXmlFile()
    game.settings.saveToXMLFile(defaults, defaultSave, specializationKey)
    assert(next(defaultSave.values) == nil)
end)

test("Settings menu displays defaults and applies global and tractor changes", function(game)
    game.mod.enabled = false
    game.mod.extraWear = false
    game.mod.globalPercent = 30
    local frame = game:newSettingsFrame()
    frame:onFrameOpen()
    local menu = frame.hpbMenu
    assert(#frame.gameSettingsLayout.elements == 5 and game.focusCount == 4)
    assert(menu.tractor.disabled and menu.tractor.texts[1] == "hpb_enter_tractor")
    assert(menu.enabled.state == 1 and menu.wear.state == 1 and menu.strength.state == 6)

    local tractor = game:newVehicle()
    tractor.hpbBoostPercent = 40
    game:enter(tractor)
    frame:onFrameOpen()
    assert(not menu.tractor.disabled and menu.tractor.state == 9)
    assert(#frame.gameSettingsLayout.elements == 5 and game.focusCount == 4)
    menu.tractor:select(1)
    assert(tractor.hpbBoostPercent == nil)
    menu.tractor:select(6)
    assert(tractor.hpbBoostPercent == 25)
    menu.enabled:select(2)
    menu.wear:select(2)
    menu.strength:select(12)
    assert(game.mod.enabled and game.mod.extraWear and game.mod.globalPercent == 60)

    game:enter(tractor)()
    near(tractor:getMotor().peakMotorPower, 160 * 1.25)
    menu.tractor:select(1)
    near(tractor:getMotor().peakMotorPower, 160 * 1.6)
    menu.enabled:select(1)
    near(tractor:getMotor().peakMotorPower, 160)
end)

test("Settings rows use native colors, refresh their palette, and fall back to transparency", function(game)
    local frame = game:newSettingsFrame()
    frame:onFrameOpen()
    assert(frame.hpbMenu.rows[1].color[4] == 0)

    local styledFrame = game:newSettingsFrame()
    local function addStockRow(shade)
        local row = fixture.newBitmap()
        row.profile = "fs25_multiTextOptionContainer"
        row.overlay = {color = {shade, shade, shade, 1}}
        styledFrame.gameSettingsLayout:addElement(row)
        return row
    end

    addStockRow(1).hidden = true
    local first = addStockRow(0.1)
    local second = addStockRow(0.2)
    styledFrame:onFrameOpen()
    local rows = styledFrame.hpbMenu.rows
    assert(rows[1].color[1] == 0.1 and rows[2].color[1] == 0.2 and rows[3].color[1] == 0.1)

    first.overlay.color[1] = 0.3
    second.overlay.color[1] = 0.4
    styledFrame:onFrameOpen()
    assert(rows[1].color[1] == 0.3 and rows[2].color[1] == 0.4)
end)

test("Closing Settings recolors boost options and skips the text heading", function(game)
    local frame = game:newSettingsFrame()
    frame:onFrameOpen()
    assert(frame:requestClose())
    assert(frame.hpbMenu.header.text == "hpb_settings_heading")
    local rows = frame.hpbMenu.rows
    assert(rows[1].color[1] == 0.1 and rows[2].color[1] == 0.2)
end)

test("The HUD shows active boost and hides it with the pause menu open", function(game)
    local toggle = game:enter(game:newVehicle())
    toggle()
    game.mod:draw()
    assert(game.indicator == "hpb_indicator")

    game.indicator = nil
    game.guiVisible = true
    game.mod:draw()
    assert(game.indicator == nil)

    toggle()
    game.guiVisible = false
    game.mod:draw()
    assert(game.indicator == nil)
end)

test("The tractor settings specialization is installed once on eligible types", function(game)
    local env = game.env
    local types = {
        typeName = "vehicle",
        types = {
            eligible = {specializations = {env.Enterable, env.Motorized}, specializationsByName = {}},
            ineligible = {specializations = {env.Enterable}, specializationsByName = {}}
        }
    }
    local registrations = 0
    function types:addSpecialization(name, specName)
        assert(name == "eligible")
        registrations = registrations + 1
        self.types[name].specializationsByName[specName] = game.settings
    end

    env.TypeManager.finalizeTypes(types)
    env.TypeManager.finalizeTypes(types)
    assert(registrations == 1)
    assert(types.types.eligible.specializationsByName["FS25_HorsepowerBoost.tractorBoostSettings"] == game.settings)
end)

test("Replacing an active motor clears the old boost and stops extra wear", function(game)
    local tractor = game:newVehicle()
    tractor.running = true
    local toggle = game:enter(tractor)
    toggle()
    local oldMotor = tractor:getMotor()
    near(oldMotor.peakMotorPower, 192)

    tractor.spec_motorized.motor = game:newMotor(tractor)
    tractor:updateMotorProperties()
    tractor:onUpdateTick(10000)
    near(game.physics[tractor].torque, 0.85)
    near(tractor.damage, 0.5)
    near(oldMotor.peakMotorPower, 160)
    assert(rawget(oldMotor, "getTorqueCurveValue") == nil)

    toggle()
    near(game.physics[tractor].torque, 0.85 * 1.2)
end)

test("Unavailable physics cannot add boost power or wear", function(game)
    local tractor = game:newVehicle()
    tractor.running = true
    tractor.spec_motorized.differentials = {}
    game:enter(tractor)()
    tractor:onUpdateTick(10000)
    near(tractor:getMotor().peakMotorPower, 160)
    near(tractor.damage, 0.5)
end)

test("Turning off boost preserves a later torque override and removes our multiplier", function(game)
    local tractor = game:newVehicle()
    local toggle = game:enter(tractor)
    toggle()
    local motor = tractor:getMotor()
    local boostedTorque = motor.getTorqueCurveValue
    local function otherOverride(self, rpm)
        return boostedTorque(self, rpm) * 1.05
    end
    motor.getTorqueCurveValue = otherOverride

    toggle()
    assert(motor.getTorqueCurveValue == otherOverride)
    near(game.physics[tractor].torque, 0.85 * 1.05)
end)

test("Opt-in diagnostics show boosted torque, stock torque, and measured wear", function(game)
    game.mod.diagnostics = true
    game.mod:saveSettings()
    game.mod.diagnostics = false
    game.mod:loadMap()
    assert(game.mod.diagnostics)

    local tractor = game:newVehicle()
    tractor.running = true
    local toggle = game:enter(tractor)
    toggle()
    near(game.physics[tractor].torque, 0.85 * 1.2)
    tractor:onUpdateTick(10000)

    toggle()
    near(game.physics[tractor].torque, 1 - tractor.damage * 0.3)
    tractor:onUpdateTick(10000)
    local log = table.concat(game.logs, "\n")
    assert(log:find("event=on tractor=1 expected=1.2000 measured=1.2000", 1, true))
    assert(log:find("event=off tractor=1 expected=1.0000 measured=1.0000", 1, true))
    if emitLog then
        print(log)
    end
end)
