-- Minimal GIANTS API used by the mod. Each case loads fresh production scripts.
local function noop()
end

local function newXmlFile()
    local file = {values = {}}

    function file:getValue(key, default)
        local value = self.values[key]
        if value == nil then
            return default
        end
        return value
    end

    function file:setValue(key, value)
        self.values[key] = value
    end

    file.save = noop
    file.delete = noop
    return file
end

local Element = {}

function Element.new()
    return setmetatable({elements = {}}, {__index = Element})
end

function Element:addElement(element)
    table.insert(self.elements, element)
end

function Element:applyProfile(profile)
    self.profile = profile
end

function Element:getIsVisible()
    return not self.hidden
end

local function setImageColor(self, _, ...)
    self.color = {...}
end

local function newBitmap()
    local bitmap = Element.new()
    bitmap.setImageColor = setImageColor
    return bitmap
end

function Element:setText(text)
    self.text = text
end

function Element:setTexts(texts)
    self.texts = texts
end

function Element:setState(state)
    self.state = state
end

function Element:getState()
    return self.state
end

function Element:setDisabled(disabled)
    self.disabled = disabled
end

function Element:select(state)
    self:setState(state)
    self.onClickCallback()
end

Element.onGuiSetupFinished = noop
Element.invalidateLayout = noop
Element.focusLinkCells = noop

local function newGame()
    local game = {logs = {}, physics = {}, focusCount = 0}
    local env = setmetatable({}, {__index = _G})
    local Motorized = {}
    local VehicleMotor = {SHIFT_MODE_AUTOMATIC = 1}
    local savedFiles = {}
    local storeItems = {
        owned = {categoryNames = {"TRACTORSS"}},
        contract = {categoryNames = {"MISC", "TRACTORSM"}},
        harvester = {categoryNames = {"HARVESTERS"}}
    }

    function VehicleMotor:getTorqueCurveValue(rpm)
        return (rpm / 900) * (1 - self.vehicle.damage * 0.3)
    end

    function VehicleMotor:getTorqueAndSpeedValues()
        local torques, rotationSpeeds = {}, {}
        for index, rpm in ipairs({900, 2000}) do
            torques[index] = self:getTorqueCurveValue(rpm)
            rotationSpeeds[index] = rpm * math.pi / 30
        end
        return torques, rotationSpeeds
    end

    function Motorized:getMotor()
        return self.spec_motorized.motor
    end

    function Motorized:updateMotorProperties()
        local motor = self:getMotor()
        local torques, rotationSpeeds = motor:getTorqueAndSpeedValues()
        game.physics[self] = {
            torque = torques[1],
            rpm = rotationSpeeds[1],
            maxRpm = motor.maxRpm
        }
    end

    function Motorized:getDamageAmount()
        return self.damage
    end

    function Motorized:addDamageAmount(amount)
        self.damage = math.min(self.damage + amount, 1)
    end

    function Motorized:getIsMotorStarted()
        return self.running
    end

    function Motorized:getIsActiveForInput(_, allowAI)
        return game.currentVehicle == self and (allowAI or not self.ai)
    end

    function Motorized:requestActionEventUpdate()
        self.actionUpdateRequested = true
    end

    function Motorized:onRegisterActionEvents()
        self.spec_motorized.actionEvents = {}
    end

    function Motorized:addActionEvent(events, action, target, callback, triggerUp, triggerDown, always, active)
        assert(events == self.spec_motorized.actionEvents and action == env.InputAction.HPB_TOGGLE_TRACTOR_BOOST)
        assert(target == self and not triggerUp and triggerDown and not always and active)
        events.toggle = function()
            callback(target)
        end
        return true, 1
    end

    function Motorized:onAIJobStarted()
        self.ai = true
        self:getMotor().shiftMode = VehicleMotor.SHIFT_MODE_AUTOMATIC
    end

    function Motorized:onDelete()
        self.isDeleted = true
    end

    Motorized.onStateChange = noop
    Motorized.onUpdateTick = noop

    env.Utils = {
        appendedFunction = function(original, extension)
            return function(...)
                original(...)
                extension(...)
            end
        end,
        prependedFunction = function(original, extension)
            return function(...)
                extension(...)
                original(...)
            end
        end
    }
    env.Motorized = Motorized
    env.VehicleStateChange = {LEAVE_VEHICLE = 2}
    env.FSBaseMission = {INGAME_NOTIFICATION_OK = 1}
    env.InputAction = {HPB_TOGGLE_TRACTOR_BOOST = "BOOST"}
    env.g_currentModName = "FS25_HorsepowerBoost"
    env.g_i18n = {
        getText = function(_, key, modName)
            assert(modName == env.g_currentModName)
            if key == "hpb_enabled" then
                return "Horsepower boost on (+%d%%)"
            end
            return key
        end
    }
    env.g_inputBinding = {setActionEventTextPriority = noop, setActionEventText = noop}
    env.g_currentMission = {
        addIngameNotification = function(_, _, text)
            game.notification = text
        end
    }
    env.g_localPlayer = {
        getCurrentVehicle = function()
            return game.currentVehicle
        end
    }
    env.g_storeManager = {
        getItemByXMLFilename = function(_, filename)
            return storeItems[filename]
        end
    }
    env.XMLValueType = {BOOL = 1, INT = 2}
    env.XMLSchema = {
        new = function()
            return {register = noop}
        end
    }
    env.XMLFile = {
        loadIfExists = function(_, path)
            return savedFiles[path]
        end,
        create = function(_, path)
            savedFiles[path] = newXmlFile()
            return savedFiles[path]
        end
    }
    env.Vehicle = {xmlSchemaSavegame = env.XMLSchema.new()}
    env.TypeManager = {finalizeTypes = noop}
    env.Enterable = {}
    env.SpecializationUtil = {
        hasSpecialization = function(specialization, specializations)
            for _, installed in ipairs(specializations) do
                if installed == specialization then
                    return true
                end
            end
            return false
        end
    }
    env.getUserProfileAppPath = function()
        return "/profile/"
    end
    env.createFolder = noop
    env.addModEventListener = noop
    env.Logging = {
        info = function(format, ...)
            table.insert(game.logs, string.format(format, ...))
        end
    }

    env.BitmapElement = {new = newBitmap}
    env.TextElement = Element
    env.MultiTextOptionElement = Element
    env.InGameMenuSettingsFrame = {
        onFrameOpen = noop,
        requestClose = function(frame)
            -- The stock frame recolors option rows, skipping named section headings.
            local alternate = false
            for _, element in ipairs(frame.gameSettingsLayout.elements) do
                if element.name == "sectionHeader" then
                    alternate = false
                elseif element:getIsVisible() then
                    local shade = alternate and 0.2 or 0.1
                    element:setImageColor(nil, shade, shade, shade, 1)
                    alternate = not alternate
                end
            end
            return true
        end
    }
    env.FocusManager = {
        currentFocusData = {},
        loadElementFromCustomValues = function()
            game.focusCount = game.focusCount + 1
        end
    }
    env.GuiOverlay = {
        getOverlayColor = function(overlay)
            return overlay.color
        end
    }
    env.g_gui = {
        getIsGuiVisible = function()
            return game.guiVisible
        end
    }
    env.RenderText = {ALIGN_CENTER = 1, ALIGN_LEFT = 2}
    env.setTextAlignment = noop
    env.setTextBold = noop
    env.setTextColor = noop
    env.renderText = function(_, _, _, text)
        game.indicator = text
    end

    for _, path in ipairs({"TractorBoostSettings.lua", "HorsepowerBoost.lua", "SettingsMenu.lua"}) do
        local script = assert(loadfile("scripts/" .. path))
        setfenv(script, env)()
    end
    game.mod = env.HorsepowerBoost
    game.settings = env.TractorBoostSettings
    game.env = env
    game.mod:loadMap()
    game.settings.initSpecialization()

    function game:newMotor(vehicle)
        return setmetatable({
            vehicle = vehicle,
            peakMotorTorque = 2.5,
            peakMotorPower = 160,
            maxRpm = 2200
        }, {__index = VehicleMotor})
    end

    function game:newVehicle(kind)
        local vehicle = setmetatable({
            configFileName = kind or "owned",
            isClient = true,
            isServer = true,
            isAddedToPhysics = true,
            damage = 0.5,
            ai = false,
            running = false
        }, {__index = Motorized})
        vehicle.spec_motorized = {motor = self:newMotor(vehicle), motorizedNode = vehicle, differentials = {1}}
        vehicle:updateMotorProperties()
        return vehicle
    end

    function game:enter(vehicle)
        self.currentVehicle = vehicle
        local activeForInput = vehicle:getIsActiveForInput(true)
        vehicle:onRegisterActionEvents(activeForInput, activeForInput)
        return vehicle.spec_motorized.actionEvents.toggle
    end

    function game:newSettingsFrame()
        return setmetatable({gameSettingsLayout = Element.new()}, {__index = env.InGameMenuSettingsFrame})
    end

    return game
end

return {newGame = newGame, newXmlFile = newXmlFile, newBitmap = newBitmap}
