local APPLICATION_ID = "1579546230466543619"

local runtime = {
    module = nil,
    started = false,
    lastDetails = "Main Menu",
    lastSong = "",
    lastScore = "",
    lastError = nil
}

local function log(message)
    if type(Trace) == "function" then
        Trace("[StepManiaRPC] " .. tostring(message))
    end
end

local function loadModule()
    if runtime.module then
        return true
    end

    local dllName = "StepManiaRPC.dll"
    log("Attempting to load native bridge: " .. dllName)

    local openModule, loadError = package.loadlib(dllName, "luaopen_stepmaniarpc")

    if not openModule then
        runtime.lastError = tostring(loadError or "package.loadlib failed without an error message.")
        log("Native bridge load failed: " .. runtime.lastError)
        return false
    end

    local success, module = pcall(openModule)

    if not success then
        runtime.lastError = tostring(module)
        log("Native bridge initialization failed: " .. runtime.lastError)
        return false
    end

    if type(module) ~= "table" then
        runtime.lastError = "The native bridge did not return a Lua module table."
        log(runtime.lastError)
        return false
    end

    runtime.module = module
    runtime.lastError = nil

    log("Native bridge loaded successfully.")
    return true
end

local function updatePresence()
    if not runtime.started or not runtime.module then
        return false
    end

    local song = runtime.lastSong
    local score = runtime.lastScore

    if not SMRPCOptions.GetShowDetails() then
        song = ""
        score = ""
    end

    local success, result = pcall(
        runtime.module.update,
        runtime.lastDetails,
        song,
        score
    )

    if not success then
        runtime.lastError = tostring(result)
        log("Activity update failed: " .. runtime.lastError)
        return false
    end

    return result and true or false
end

local function startBridge()
    if runtime.started then
        return updatePresence()
    end

    if not APPLICATION_ID:match("^%d+$") then
        runtime.lastError = "The Discord Application ID in zz StepMania Rich Presence Runtime.lua is missing or invalid."
        log(runtime.lastError)
        return false, runtime.lastError
    end

    if not loadModule() then
        return false, runtime.lastError
    end

    local success, started, startError = pcall(
        runtime.module.start,
        APPLICATION_ID
    )

    if not success then
        runtime.lastError = tostring(started)
        log("Native bridge start failed: " .. runtime.lastError)
        return false, runtime.lastError
    end

    if not started then
        runtime.lastError = tostring(startError or "The native bridge rejected the start request.")
        log("Discord IPC start failed: " .. runtime.lastError)
        return false, runtime.lastError
    end

    runtime.started = true
    runtime.lastError = nil

    log("Discord IPC connection requested. Current status: " .. tostring(runtime.module.status()))

    updatePresence()
    return true
end

local function stopBridge()
    if runtime.module and runtime.started then
        pcall(runtime.module.clear)
        pcall(runtime.module.stop)

        log("Discord Rich Presence stopped.")
    end

    runtime.started = false
end

local function applySettings()
    if not SMRPCOptions then
        runtime.lastError = "SMRPCOptions is unavailable. Check the fallback Scripts installation."
        log(runtime.lastError)
        return false, runtime.lastError
    end

    if not SMRPCOptions.WasPromptAnswered() then
        stopBridge()
        log("Waiting for the startup prompt. The native DLL has not been loaded.")
        return false, "waiting_for_prompt"
    end

    if SMRPCOptions.GetEnabled() then
        return startBridge()
    end

    stopBridge()
    return true
end

SMRPCRuntime = {
    ApplySettings = applySettings,
    Start = startBridge,

    Update = function(details, song, score)
        runtime.lastDetails = tostring(details or "Main Menu")
        runtime.lastSong = tostring(song or "")
        runtime.lastScore = tostring(score or "")

        return updatePresence()
    end,

    Refresh = updatePresence,

    GetStatus = function()
        if not runtime.module then
            return "not_loaded"
        end

        local success, status = pcall(runtime.module.status)
        return success and tostring(status) or "error"
    end,

    GetError = function()
        if runtime.lastError then
            return runtime.lastError
        end

        if runtime.module then
            local success, message = pcall(runtime.module.error)

            if success then
                return tostring(message or "")
            end

            return tostring(message)
        end

        return "The native bridge has not been loaded."
    end,

    Stop = stopBridge
}

if MESSAGEMAN then
    MESSAGEMAN:Broadcast("SMRPCStartupRuntimeReady")
end

if SMRPCOptions and SMRPCOptions.WasPromptAnswered() then
    applySettings()
else
    log("Runtime ready. Waiting for the startup prompt; no DLL load attempted.")
end