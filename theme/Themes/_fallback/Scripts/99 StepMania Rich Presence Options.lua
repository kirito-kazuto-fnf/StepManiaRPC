local optionData = {
    SMDiscordRPCEnabled = {
        UserPref = "UserPrefSMDiscordRPCEnabled"
    },
    SMDiscordRPCShowDetails = {
        UserPref = "UserPrefSMDiscordRPCShowDetails"
    }
}

local function ensurePreference(name, defaultValue)
    if GetUserPref(name) == nil then
        SetUserPref(name, defaultValue)
    end
end

ensurePreference("UserPrefSMDiscordRPCEnabled", false)
ensurePreference("UserPrefSMDiscordRPCShowDetails", true)
ensurePreference("UserPrefSMDiscordRPCPromptAnswered", false)

SMRPCOptions = {}

function SMRPCOptions.GetEnabled()
    return GetUserPrefB("UserPrefSMDiscordRPCEnabled")
end

function SMRPCOptions.GetShowDetails()
    return GetUserPrefB("UserPrefSMDiscordRPCShowDetails")
end

function SMRPCOptions.WasPromptAnswered()
    return GetUserPrefB("UserPrefSMDiscordRPCPromptAnswered")
end

function SMRPCOptions.SetPromptAnswered(value)
    SetUserPref("UserPrefSMDiscordRPCPromptAnswered", value and true or false)
end

function SMRPCOptions.SetEnabled(value, suppressApply)
    SetUserPref("UserPrefSMDiscordRPCEnabled", value and true or false)
    if not suppressApply and SMRPCRuntime and SMRPCRuntime.ApplySettings then
        SMRPCRuntime.ApplySettings()
    end
end

function SMRPCOptions.SetShowDetails(value, suppressApply)
    SetUserPref("UserPrefSMDiscordRPCShowDetails", value and true or false)
    if not suppressApply and SMRPCRuntime and SMRPCRuntime.Refresh then
        SMRPCRuntime.Refresh()
    end
end

function SMRPCOptionRow(name)
    local data = optionData[name]
    if not data then
        return nil
    end

    return {
        Name = name,
        LayoutType = "ShowAllInRow",
        SelectType = "SelectOne",
        OneChoiceForAllPlayers = true,
        ExportOnChange = false,
        Choices = { "ON", "OFF" },
        LoadSelections = function(self, list, pn)
            local enabled = GetUserPrefB(data.UserPref)
            list[enabled and 1 or 2] = true
        end,
        SaveSelections = function(self, list, pn)
            for index = 1, 2 do
                if list[index] then
                    local value = index == 1
                    if name == "SMDiscordRPCEnabled" then
                        SMRPCOptions.SetEnabled(value)
                    else
                        SMRPCOptions.SetShowDetails(value)
                    end
                    MESSAGEMAN:Broadcast("SMDiscordRPCSettingsChanged", {
                        Name = name,
                        Value = value
                    })
                    return
                end
            end
        end
    }
end

Trace("[StepManiaRPC] Global options loaded.")
