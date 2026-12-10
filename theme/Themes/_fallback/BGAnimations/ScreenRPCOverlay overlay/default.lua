
local lastPayload = nil
local lastScreenName = nil
local sendElapsed = 1
local minimumSendInterval = 0.75

local function trace(message)
    if type(Trace) == "function" then
        Trace("[StepManiaRPC Sections] " .. tostring(message))
    end
end

local function getScreenName()
    local success, screen = pcall(function()
        return SCREENMAN:GetTopScreen()
    end)

    if not success or not screen then
        return nil
    end

    local nameSuccess, name = pcall(function()
        return screen:GetName()
    end)

    if nameSuccess and type(name) == "string" then
        return name
    end

    return nil
end

local function isTwoPlayerMatch()
    local sidesSuccess, sides = pcall(function()
        return GAMESTATE:GetNumSidesJoined()
    end)

    if sidesSuccess and tonumber(sides) and tonumber(sides) >= 2 then
        return true
    end

    local playerSuccess, playerEnabled = pcall(function()
        return GAMESTATE:IsPlayerEnabled(PLAYER_2)
    end)

    if playerSuccess and playerEnabled == true then
        return true
    end

    local countSuccess, count = pcall(function()
        return GAMESTATE:GetNumPlayersEnabled()
    end)

    return countSuccess and tonumber(count) ~= nil and tonumber(count) >= 2
end

local function getSongTitle()
    local success, song = pcall(function()
        return GAMESTATE:GetCurrentSong()
    end)

    if not success or not song then
        return ""
    end

    local titleSuccess, title = pcall(function()
        return song:GetDisplayFullTitle()
    end)

    if titleSuccess and type(title) == "string" and title ~= "" then
        return title
    end

    local mainSuccess, mainTitle = pcall(function()
        return song:GetMainTitle()
    end)

    if mainSuccess and type(mainTitle) == "string" then
        return mainTitle
    end

    return ""
end

local function getCurrentScore()
    local stageSuccess, stageStats = pcall(function()
        return STATSMAN:GetCurStageStats()
    end)

    if not stageSuccess or not stageStats then
        return "0"
    end

    local player = PLAYER_1
    local enabledSuccess, playerOneEnabled = pcall(function()
        return GAMESTATE:IsPlayerEnabled(PLAYER_1)
    end)

    if enabledSuccess and not playerOneEnabled then
        player = PLAYER_2
    end

    local statsSuccess, playerStats = pcall(function()
        return stageStats:GetPlayerStageStats(player)
    end)

    if not statsSuccess or not playerStats then
        return "0"
    end

    local scoreSuccess, score = pcall(function()
        return playerStats:GetScore()
    end)

    if not scoreSuccess or not tonumber(score) then
        return "0"
    end

    return string.format("%.0f", tonumber(score))
end

local function isInStepEditor()
    local success, editing = pcall(function()
        return GAMESTATE:InStepEditor()
    end)

    return success and editing == true
end

local function getEditSteps()
    local sourceSuccess, sourceSteps = pcall(function()
        return GAMESTATE:GetEditSourceSteps()
    end)

    if sourceSuccess and sourceSteps then
        return sourceSteps
    end

    local currentSuccess, currentSteps = pcall(function()
        return GAMESTATE:GetCurrentSteps(PLAYER_1)
    end)

    if currentSuccess and currentSteps then
        return currentSteps
    end

    return nil
end

local function getEditDifficulty(steps)
    if not steps then
        return "Edit"
    end

    local success, difficulty = pcall(function()
        return steps:GetDifficulty()
    end)

    if not success or difficulty == nil then
        return "Edit"
    end

    if type(ToEnumShortString) == "function" then
        local enumSuccess, enumName = pcall(function()
            return ToEnumShortString(difficulty)
        end)

        if enumSuccess and enumName then
            return tostring(enumName)
        end
    end

    return tostring(difficulty):gsub("^Difficulty_", "")
end

local function getEditNoteCount(steps)
    if not steps then
        return 0
    end

    local radarSuccess, radar = pcall(function()
        return steps:GetRadarValues(PLAYER_1)
    end)

    if not radarSuccess or not radar then
        return 0
    end

    local countSuccess, count = pcall(function()
        return radar:GetValue("RadarCategory_Notes")
    end)

    if not countSuccess or not tonumber(count) then
        return 0
    end

    return math.floor(tonumber(count) + 0.5)
end

local function getEditChartState()
    local song = getSongTitle()

    if song == "" then
        song = "Unknown song"
    end

    local steps = getEditSteps()
    local difficulty = getEditDifficulty(steps)
    local noteCount = getEditNoteCount(steps)

    return song .. " - " .. difficulty .. " - Notes: " .. tostring(noteCount)
end

local function buildPresence(screenName)
    if isInStepEditor() then
        return "Making a chart", getEditChartState(), "", false
    end

    if screenName == "ScreenTitleMenu" or screenName == "ScreenTitle" then
        return "Main Menu", "", "", false
    end

    if screenName == "ScreenSelectPlayMode" or screenName == "ScreenSelectStyle" then
        return "Select Course Menu", "", "", false
    end

    if screenName == "ScreenSelectMusic" or screenName == "ScreenSelectCourse" or screenName == "ScreenPlayerOptions" or screenName == "ScreenSongOptions" then
        return "Selecting a Song", "", "", false
    end

    if screenName == "ScreenOptions" or string.match(screenName, "^ScreenOptions") then
        return "Options Menu", "", "", false
    end

    if screenName == "ScreenGameplay" then
        local details = "Playing a course"

        if isTwoPlayerMatch() then
            details = "Playing a 2-player match"
        end

        return details, getSongTitle(), getCurrentScore(), true
    end

    return nil
end

local function sendPresence(details, song, score, appendScore)
    if not SMRPCRuntime or type(SMRPCRuntime.Update) ~= "function" then
        return false
    end

    local state = song or ""

    if state ~= "" and appendScore then
        state = state .. " - Score: " .. tostring(score or "0")
    end

    local success, result = pcall(SMRPCRuntime.Update, details, state, "")

    if not success then
        trace("Presence update failed: " .. tostring(result))
        return false
    end

    return result and true or false
end

local function updateFunction(self, deltaTime)
    sendElapsed = sendElapsed + (tonumber(deltaTime) or 0)

    local screenName = getScreenName()
    if not screenName then
        return
    end

    if screenName ~= lastScreenName then
        lastScreenName = screenName
        trace("Detected screen: " .. screenName)
    end

    local details, song, score, appendScore = buildPresence(screenName)
    if not details then
        return
    end

    song = song or ""
    score = score or ""
    appendScore = appendScore == true

    local payload = details .. "\31" .. song .. "\31" .. score .. "\31" .. tostring(appendScore)

    if payload ~= lastPayload and sendElapsed >= minimumSendInterval then
        lastPayload = payload
        sendElapsed = 0
        sendPresence(details, song, score, appendScore)
        trace("Updated section: " .. details .. (song ~= "" and " | " .. song or "") .. (appendScore and song ~= "" and " | Score: " .. score or ""))
    end
end

trace("Lua chunk loaded from ScreenRPCOverlay overlay/default.lua.")

return Def.ActorFrame{
    Name = "StepManiaRPCSections",
    InitCommand = function(self)
        trace("Actor initialized; attaching per-frame update function.")
        self:SetUpdateFunction(updateFunction)
    end,
    BeginCommand = function(self)
        trace("Overlay BeginCommand received.")
    end,
    ScreenChangedMessageCommand = function(self)
        lastPayload = nil
        sendElapsed = minimumSendInterval
    end
}
