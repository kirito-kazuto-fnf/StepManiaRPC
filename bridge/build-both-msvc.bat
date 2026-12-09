@echo off
setlocal

set "ROOT=%~dp0"
set "GENERATOR=Visual Studio 17 2022"

if not "%~1"=="" set "GENERATOR=%~1"

cmake -G "%GENERATOR%" -S "%ROOT%" -B "%ROOT%build-x86" -A Win32
if errorlevel 1 exit /b %errorlevel%

cmake --build "%ROOT%build-x86" --config Release
if errorlevel 1 exit /b %errorlevel%

cmake -G "%GENERATOR%" -S "%ROOT%" -B "%ROOT%build-x64" -A x64
if errorlevel 1 exit /b %errorlevel%

cmake --build "%ROOT%build-x64" --config Release
if errorlevel 1 exit /b %errorlevel%

if not exist "%ROOT%dist\x86" mkdir "%ROOT%dist\x86"
if not exist "%ROOT%dist\x64" mkdir "%ROOT%dist\x64"

copy /Y "%ROOT%build-x86\Release\StepManiaRPC.dll" "%ROOT%dist\x86\StepManiaRPC.dll" >nul
if errorlevel 1 exit /b %errorlevel%

copy /Y "%ROOT%build-x64\Release\StepManiaRPC.dll" "%ROOT%dist\x64\StepManiaRPC.dll" >nul
if errorlevel 1 exit /b %errorlevel%

echo.
echo Both architectures were built successfully.
echo x86: %ROOT%dist\x86\StepManiaRPC.dll
echo x64: %ROOT%dist\x64\StepManiaRPC.dll
exit /b 0
