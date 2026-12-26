@echo off
setlocal
cd /d "%~dp0"
if not exist build mkdir build
if not defined VSCMD_VER (
  for /f "delims=" %%V in ('"%ProgramFiles(x86)%\Microsoft Visual Studio\Installer\vswhere.exe" -prerelease -latest -products * -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath') do set "VS=%%V"
)
if not defined VSCMD_VER if defined VS call "%VS%\VC\Auxiliary\Build\vcvars64.bat" || exit /b 1
if not defined VSCMD_VER (echo Please use a Visual Studio x64 developer command prompt. & exit /b 1)
cd build
set "FLAGS=/nologo /std:c++17 /EHsc /utf-8 /MT /O2 /W4 /wd4100 /wd4458 /wd4244 /wd4267 /wd4324"
set "LIBS=comdlg32.lib user32.lib imm32.lib gdi32.lib gdiplus.lib dwmapi.lib ole32.lib mfplat.lib mfreadwrite.lib mfuuid.lib shell32.lib advapi32.lib uuid.lib"
cl %FLAGS% /c ..\ocr.cpp || exit /b 1
set "LIBS=ocr.obj %LIBS%"
if "%1"=="package" (
  cd ..
  python installer.py
  exit /b
)
if "%1"=="test" (
  cl %FLAGS% ..\verify.cpp %LIBS% /link /SUBSYSTEM:CONSOLE || exit /b 1
  verify.exe || exit /b 1
  cl %FLAGS% ..\verify_output.cpp %LIBS% /link /SUBSYSTEM:CONSOLE || exit /b 1
  verify_output.exe || exit /b 1
  cl %FLAGS% ..\verify_recording.cpp %LIBS% /link /SUBSYSTEM:CONSOLE || exit /b 1
  verify_recording.exe || exit /b 1
  exit /b 0
)
rc /nologo /fo app.res ..\app.rc || exit /b 1
cl %FLAGS% ..\main.cpp app.res %LIBS% /Fe:QuickShot.exe /link /SUBSYSTEM:WINDOWS /MANIFEST:EMBED /MANIFESTINPUT:..\app.manifest || exit /b 1


