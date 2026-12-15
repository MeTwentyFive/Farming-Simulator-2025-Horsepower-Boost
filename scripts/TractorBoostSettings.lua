TractorBoostSettings = {}

local specializationName = g_currentModName .. ".tractorBoostSettings"
local percentKey = "#percent"

function TractorBoostSettings.normalizePercent(value, fallback)
    if value ~= nil and value >= 5 and value <= 100 and value % 5 == 0 then
        return value
    end
    return fallback
end

function TractorBoostSettings.initSpecialization()
    Vehicle.xmlSchemaSavegame:register(XMLValueType.INT,
        "vehicles.vehicle(?)." .. specializationName .. percentKey, "Tractor horsepower boost percentage")
end

function TractorBoostSettings.prerequisitesPresent(specializations)
    return SpecializationUtil.hasSpecialization(Enterable, specializations)
        and SpecializationUtil.hasSpecialization(Motorized, specializations)
end

function TractorBoostSettings.registerEventListeners(vehicleType)
    SpecializationUtil.registerEventListener(vehicleType, "onLoad", TractorBoostSettings)
end

function TractorBoostSettings:onLoad(savegame)
    if savegame ~= nil and not savegame.resetVehicles then
        local percent = savegame.xmlFile:getValue(savegame.key .. "." .. specializationName .. percentKey)
        self.hpbBoostPercent = TractorBoostSettings.normalizePercent(percent)
    end
end

function TractorBoostSettings:saveToXMLFile(xmlFile, key)
    if self.hpbBoostPercent ~= nil then
        xmlFile:setValue(key .. percentKey, self.hpbBoostPercent)
    end
end
