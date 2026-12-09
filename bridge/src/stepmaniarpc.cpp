#define WIN32_LEAN_AND_MEAN
#define NOMINMAX
#include <windows.h>
#include <stdint.h>
#include <time.h>
#include <atomic>
#include <mutex>
#include <string>
#include <sstream>
#include <vector>
#include <algorithm>
#include <cstring>
extern "C"
{
#include "lua.h"
#include "lauxlib.h"
}

namespace
{
std::mutex stateMutex;
std::atomic<bool> running(false);
HANDLE workerHandle = NULL;
HANDLE wakeEvent = NULL;
std::string clientId;
std::string activityDetails = "Main Menu";
std::string activityState;
std::string lastError;
std::string connectionStatus = "stopped";
uint64_t sessionStart = 0;
uint64_t nonceCounter = 0;
bool activityDirty = true;
bool clearPending = false;

std::string jsonEscape(const std::string& value)
{
    std::ostringstream output;
    static const char* hex = "0123456789abcdef";

    for (unsigned char c : value)
    {
        switch (c)
        {
            case '"': output << "\\\""; break;
            case '\\': output << "\\\\"; break;
            case '\b': output << "\\b"; break;
            case '\f': output << "\\f"; break;
            case '\n': output << "\\n"; break;
            case '\r': output << "\\r"; break;
            case '\t': output << "\\t"; break;
            default:
                if (c < 0x20)
                {
                    output << "\\u00" << hex[(c >> 4) & 0x0f] << hex[c & 0x0f];
                }
                else
                {
                    output << static_cast<char>(c);
                }
                break;
        }
    }

    return output.str();
}

std::string trimUtf8(const std::string& value, size_t maxBytes)
{
    if (value.size() <= maxBytes)
        return value;

    size_t end = maxBytes;
    while (end > 0 && (static_cast<unsigned char>(value[end]) & 0xc0) == 0x80)
        --end;

    return value.substr(0, end);
}

void setStatus(const std::string& status, const std::string& error = std::string())
{
    std::lock_guard<std::mutex> lock(stateMutex);
    connectionStatus = status;
    if (status == "connecting" || status == "connected" || status == "stopped")
        lastError.clear();
    if (!error.empty())
        lastError = error;
}

bool writeExact(HANDLE pipe, const void* data, DWORD size)
{
    const char* cursor = static_cast<const char*>(data);
    DWORD writtenTotal = 0;

    while (writtenTotal < size)
    {
        DWORD written = 0;
        if (!WriteFile(pipe, cursor + writtenTotal, size - writtenTotal, &written, NULL) || written == 0)
            return false;
        writtenTotal += written;
    }

    return true;
}

bool readExactTimeout(HANDLE pipe, void* data, DWORD size, DWORD timeoutMs)
{
    char* cursor = static_cast<char*>(data);
    DWORD readTotal = 0;
    ULONGLONG start = GetTickCount64();

    while (readTotal < size)
    {
        DWORD available = 0;
        if (!PeekNamedPipe(pipe, NULL, 0, NULL, &available, NULL))
            return false;

        if (available > 0)
        {
            DWORD amount = std::min<DWORD>(available, size - readTotal);
            DWORD received = 0;
            if (!ReadFile(pipe, cursor + readTotal, amount, &received, NULL) || received == 0)
                return false;
            readTotal += received;
            continue;
        }

        if (GetTickCount64() - start >= timeoutMs)
            return false;

        Sleep(15);
    }

    return true;
}

bool sendFrame(HANDLE pipe, uint32_t opcode, const std::string& payload)
{
    uint32_t header[2] = { opcode, static_cast<uint32_t>(payload.size()) };
    std::vector<char> frame(sizeof(header) + payload.size());
    std::memcpy(frame.data(), header, sizeof(header));

    if (!payload.empty())
        std::memcpy(frame.data() + sizeof(header), payload.data(), payload.size());

    return writeExact(pipe, frame.data(), static_cast<DWORD>(frame.size()));
}

bool readFrame(HANDLE pipe, uint32_t& opcode, std::string& payload, DWORD timeoutMs)
{
    uint32_t header[2] = { 0, 0 };
    if (!readExactTimeout(pipe, header, sizeof(header), timeoutMs))
        return false;

    if (header[1] > 1024 * 1024)
        return false;

    opcode = header[0];
    payload.assign(header[1], '\0');

    if (header[1] == 0)
        return true;

    return readExactTimeout(pipe, &payload[0], header[1], timeoutMs);
}

HANDLE openDiscordPipe()
{
    for (int index = 0; index < 10 && running.load(); ++index)
    {
        std::wstring name = L"\\\\?\\pipe\\discord-ipc-" + std::to_wstring(index);
        HANDLE pipe = CreateFileW(name.c_str(), GENERIC_READ | GENERIC_WRITE, 0, NULL, OPEN_EXISTING, 0, NULL);

        if (pipe != INVALID_HANDLE_VALUE)
            return pipe;

        if (GetLastError() == ERROR_PIPE_BUSY)
            WaitNamedPipeW(name.c_str(), 100);
    }

    return INVALID_HANDLE_VALUE;
}

bool handshake(HANDLE pipe, const std::string& appId)
{
    std::string payload = "{\"v\":1,\"client_id\":\"" + jsonEscape(appId) + "\"}";
    if (!sendFrame(pipe, 0, payload))
        return false;

    uint32_t opcode = 0;
    std::string response;
    if (!readFrame(pipe, opcode, response, 4000))
        return false;

    return opcode == 1 && response.find("READY") != std::string::npos;
}

std::string makeActivityPacket(const std::string& details, const std::string& state, uint64_t start, uint64_t nonce)
{
    std::string activity = "{\"details\":\"" + jsonEscape(details) + "\"";

    if (!state.empty())
        activity += ",\"state\":\"" + jsonEscape(state) + "\"";

    if (start != 0)
        activity += ",\"timestamps\":{\"start\":" + std::to_string(start) + "}";

    activity += "}";

    return "{\"cmd\":\"SET_ACTIVITY\",\"args\":{\"pid\":" +
           std::to_string(GetCurrentProcessId()) + ",\"activity\":" + activity +
           "},\"nonce\":\"" + std::to_string(nonce) + "\"}";
}

std::string makeClearPacket(uint64_t nonce)
{
    return "{\"cmd\":\"SET_ACTIVITY\",\"args\":{\"pid\":" +
           std::to_string(GetCurrentProcessId()) + ",\"activity\":null},\"nonce\":\"" +
           std::to_string(nonce) + "\"}";
}

DWORD WINAPI workerMain(void*)
{
    HANDLE pipe = INVALID_HANDLE_VALUE;

    while (running.load())
    {
        if (pipe == INVALID_HANDLE_VALUE)
        {
            setStatus("connecting");
            pipe = openDiscordPipe();

            if (pipe != INVALID_HANDLE_VALUE)
            {
                std::string appId;
                {
                    std::lock_guard<std::mutex> lock(stateMutex);
                    appId = clientId;
                }

                if (handshake(pipe, appId))
                {
                    {
                        std::lock_guard<std::mutex> lock(stateMutex);
                        connectionStatus = "connected";
                        lastError.clear();
                        activityDirty = true;
                    }
                    if (wakeEvent)
                        SetEvent(wakeEvent);
                }
                else
                {
                    CloseHandle(pipe);
                    pipe = INVALID_HANDLE_VALUE;
                    setStatus("disconnected", "Discord IPC handshake failed.");
                }
            }
            else
            {
                setStatus("disconnected", "Discord desktop client was not found.");
                if (wakeEvent)
                    WaitForSingleObject(wakeEvent, 1200);
            }

            continue;
        }

        bool shouldSend = false;
        bool sendClear = false;
        std::string details;
        std::string state;
        uint64_t start = 0;
        uint64_t nonce = 0;

        {
            std::lock_guard<std::mutex> lock(stateMutex);
            if (activityDirty)
            {
                shouldSend = true;
                sendClear = clearPending;
                details = activityDetails;
                state = activityState;
                start = sessionStart;
                nonce = ++nonceCounter;
                activityDirty = false;
                clearPending = false;
            }
        }

        if (shouldSend)
        {
            std::string payload = sendClear ? makeClearPacket(nonce) : makeActivityPacket(details, state, start, nonce);
            uint32_t responseOpcode = 0;
            std::string responsePayload;
            bool acknowledged = sendFrame(pipe, 1, payload) &&
                                readFrame(pipe, responseOpcode, responsePayload, 3000) &&
                                responseOpcode == 1 &&
                                responsePayload.find("\"evt\":\"ERROR\"") == std::string::npos;

            if (!acknowledged)
            {
                CloseHandle(pipe);
                pipe = INVALID_HANDLE_VALUE;
                setStatus("disconnected", "Discord did not acknowledge the activity update.");

                std::lock_guard<std::mutex> lock(stateMutex);
                activityDirty = true;
                clearPending = sendClear;
            }
        }

        if (wakeEvent)
            WaitForSingleObject(wakeEvent, 1000);
    }

    if (pipe != INVALID_HANDLE_VALUE)
    {
        CloseHandle(pipe);
        pipe = INVALID_HANDLE_VALUE;
    }

    setStatus("stopped");
    return 0;
}

bool startBridge(const std::string& appId, std::string& error)
{
    if (appId.empty() || appId.size() > 32 || !std::all_of(appId.begin(), appId.end(), [](unsigned char c) { return c >= '0' && c <= '9'; }))
    {
        error = "The Application ID must contain only digits.";
        return false;
    }

    std::lock_guard<std::mutex> lock(stateMutex);

    if (running.load())
        return true;

    clientId = appId;
    activityDetails = "Main Menu";
    activityState.clear();
    lastError.clear();
    connectionStatus = "connecting";
    sessionStart = static_cast<uint64_t>(time(NULL));
    activityDirty = true;
    clearPending = false;
    nonceCounter = 0;

    wakeEvent = CreateEventW(NULL, FALSE, FALSE, NULL);
    if (!wakeEvent)
    {
        error = "Could not create the RPC worker event.";
        connectionStatus = "error";
        return false;
    }

    running.store(true);
    workerHandle = CreateThread(NULL, 0, workerMain, NULL, 0, NULL);
    if (!workerHandle)
    {
        running.store(false);
        CloseHandle(wakeEvent);
        wakeEvent = NULL;
        error = "Could not start the RPC worker thread.";
        connectionStatus = "error";
        return false;
    }

    return true;
}

void stopBridge()
{
    if (!running.exchange(false))
        return;

    HANDLE thread = workerHandle;
    HANDLE eventHandle = wakeEvent;

    if (eventHandle)
        SetEvent(eventHandle);

    if (thread)
    {
        WaitForSingleObject(thread, 6000);
        CloseHandle(thread);
    }

    if (eventHandle)
        CloseHandle(eventHandle);

    workerHandle = NULL;
    wakeEvent = NULL;
    setStatus("stopped");
}

int luaStart(lua_State* state)
{
    const char* id = luaL_checkstring(state, 1);
    std::string error;
    bool success = startBridge(id, error);
    lua_pushboolean(state, success ? 1 : 0);
    if (!success)
    {
        lua_pushstring(state, error.c_str());
        return 2;
    }
    return 1;
}

int luaUpdate(lua_State* state)
{
    const char* details = luaL_checkstring(state, 1);
    const char* song = luaL_optstring(state, 2, "");
    const char* score = luaL_optstring(state, 3, "");

    std::string nextState;
    if (song[0] != '\0')
    {
        nextState = song;
        if (score[0] != '\0')
            nextState += " | Score: " + std::string(score);
    }

    {
        std::lock_guard<std::mutex> lock(stateMutex);
        activityDetails = trimUtf8(details, 128);
        activityState = trimUtf8(nextState, 128);
        activityDirty = true;
        clearPending = false;
    }

    if (wakeEvent)
        SetEvent(wakeEvent);

    lua_pushboolean(state, 1);
    return 1;
}

int luaClear(lua_State* state)
{
    {
        std::lock_guard<std::mutex> lock(stateMutex);
        activityDirty = true;
        clearPending = true;
    }

    if (wakeEvent)
        SetEvent(wakeEvent);

    lua_pushboolean(state, 1);
    return 1;
}

int luaStop(lua_State* state)
{
    stopBridge();
    lua_pushboolean(state, 1);
    return 1;
}

int luaStatus(lua_State* state)
{
    std::string status;
    {
        std::lock_guard<std::mutex> lock(stateMutex);
        status = connectionStatus;
    }
    lua_pushstring(state, status.c_str());
    return 1;
}

int luaError(lua_State* state)
{
    std::string error;
    {
        std::lock_guard<std::mutex> lock(stateMutex);
        error = lastError;
    }
    lua_pushstring(state, error.c_str());
    return 1;
}

const luaL_Reg moduleFunctions[] =
{
    { "start", luaStart },
    { "update", luaUpdate },
    { "clear", luaClear },
    { "stop", luaStop },
    { "status", luaStatus },
    { "error", luaError },
    { NULL, NULL }
};
}

extern "C" __declspec(dllexport) int __cdecl luaopen_stepmaniarpc(lua_State* state)
{
    lua_newtable(state);
    luaL_register(state, NULL, moduleFunctions);
    return 1;
}
