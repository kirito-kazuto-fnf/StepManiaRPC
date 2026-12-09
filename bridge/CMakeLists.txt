cmake_minimum_required(VERSION 3.20)
project(StepManiaRPC LANGUAGES C CXX)

set(LUA_SOURCE_DIR "${CMAKE_CURRENT_SOURCE_DIR}/vendor/lua-5.1.1/src")

if(NOT EXISTS "${LUA_SOURCE_DIR}/lua.h")
    message(FATAL_ERROR
        "Lua 5.1.1 source files were not found.\n"
        "Download https://www.lua.org/ftp/lua-5.1.1.tar.gz, then extract it into: "
        "${CMAKE_CURRENT_SOURCE_DIR}/vendor\n"
        "The expected header is: ${LUA_SOURCE_DIR}/lua.h\n"
        "You can extract it with: tar -xzf vendor/lua-5.1.1.tar.gz -C vendor"
    )
endif()

set(LUA_SOURCES
    ${LUA_SOURCE_DIR}/lapi.c
    ${LUA_SOURCE_DIR}/lauxlib.c
    ${LUA_SOURCE_DIR}/lbaselib.c
    ${LUA_SOURCE_DIR}/lcode.c
    ${LUA_SOURCE_DIR}/ldblib.c
    ${LUA_SOURCE_DIR}/ldebug.c
    ${LUA_SOURCE_DIR}/ldo.c
    ${LUA_SOURCE_DIR}/ldump.c
    ${LUA_SOURCE_DIR}/lfunc.c
    ${LUA_SOURCE_DIR}/lgc.c
    ${LUA_SOURCE_DIR}/linit.c
    ${LUA_SOURCE_DIR}/liolib.c
    ${LUA_SOURCE_DIR}/loslib.c
    ${LUA_SOURCE_DIR}/llex.c
    ${LUA_SOURCE_DIR}/lmathlib.c
    ${LUA_SOURCE_DIR}/lmem.c
    ${LUA_SOURCE_DIR}/loadlib.c
    ${LUA_SOURCE_DIR}/lobject.c
    ${LUA_SOURCE_DIR}/lopcodes.c
    ${LUA_SOURCE_DIR}/lparser.c
    ${LUA_SOURCE_DIR}/lstate.c
    ${LUA_SOURCE_DIR}/lstring.c
    ${LUA_SOURCE_DIR}/lstrlib.c
    ${LUA_SOURCE_DIR}/ltable.c
    ${LUA_SOURCE_DIR}/ltablib.c
    ${LUA_SOURCE_DIR}/ltm.c
    ${LUA_SOURCE_DIR}/lundump.c
    ${LUA_SOURCE_DIR}/lvm.c
    ${LUA_SOURCE_DIR}/lzio.c
)

add_library(StepManiaRPC SHARED
    src/stepmaniarpc.cpp
    ${LUA_SOURCES}
)

target_include_directories(StepManiaRPC PRIVATE "${LUA_SOURCE_DIR}")
target_compile_features(StepManiaRPC PRIVATE cxx_std_14)
target_compile_definitions(StepManiaRPC PRIVATE WIN32_LEAN_AND_MEAN _CRT_SECURE_NO_WARNINGS _WIN32_WINNT=0x0601)
set_target_properties(StepManiaRPC PROPERTIES PREFIX "" OUTPUT_NAME "StepManiaRPC")

if(CMAKE_SIZEOF_VOID_P EQUAL 4)
    file(WRITE "${CMAKE_CURRENT_BINARY_DIR}/StepManiaRPC.def" "EXPORTS\n luaopen_stepmaniarpc=_luaopen_stepmaniarpc\n")
else()
    file(WRITE "${CMAKE_CURRENT_BINARY_DIR}/StepManiaRPC.def" "EXPORTS\n luaopen_stepmaniarpc\n")
endif()
target_sources(StepManiaRPC PRIVATE "${CMAKE_CURRENT_BINARY_DIR}/StepManiaRPC.def")

if(MSVC)
    set_property(TARGET StepManiaRPC PROPERTY MSVC_RUNTIME_LIBRARY "MultiThreaded$<$<CONFIG:Debug>:Debug>")
    target_compile_options(StepManiaRPC PRIVATE /W4 /EHsc)
else()
    target_compile_options(StepManiaRPC PRIVATE -Wall -Wextra -Wpedantic)
    target_link_options(StepManiaRPC PRIVATE -static -static-libgcc -static-libstdc++)
endif()
