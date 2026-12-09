## Building from Source

### Requirements

- Windows
- [CMake 3.20 or newer](https://cmake.org/download/).
- [Visual Studio 2022](https://visualstudio.microsoft.com/) with the **Desktop development with C++** workload.
- Internet connection for the first build, as CMake downloads Lua 5.1.1 during configuration.

### Building Both Architectures

1. Download or clone the StepManiaRPC source code.
2. Make sure CMake and Visual Studio 2022 are installed.
3. Open the project folder, where `CMakeLists.txt` and `build-both-msvc.bat` are located.
4. Run `build-both-msvc.bat`.

The script automatically compiles both architectures and places the resulting DLL files in:

- `dist/x86/StepManiaRPC.dll` — 32-bit build.
- `dist/x64/StepManiaRPC.dll` — 64-bit build.

### Building a Single Architecture

You can also compile only one architecture manually.

**32-bit (x86):**

```bat
cmake -G "Visual Studio 17 2022" -A Win32 -S . -B build-x86
cmake --build build-x86 --config Release
```

**64-bit (x64):**

```bat
cmake -G "Visual Studio 17 2022" -A x64 -S . -B build-x64
cmake --build build-x64 --config Release
```

The resulting DLL will be located in the corresponding `Release` folder:

- `build-x86/Release/StepManiaRPC.dll`
- `build-x64/Release/StepManiaRPC.dll`

### Important

Make sure to use the DLL that matches your StepMania executable's architecture. A 32-bit application requires the x86 DLL, while a 64-bit application requires the x64 DLL.

Do not use the same build directory for both architectures.
