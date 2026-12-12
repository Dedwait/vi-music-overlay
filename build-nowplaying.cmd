@echo off
rem Builds nowplaying.exe against the installed Windows SDK metadata.
rem Needs the Windows 10/11 SDK: UnionMetadata\<version>\Windows.winmd
setlocal enabledelayedexpansion
set "CSC=%WINDIR%\Microsoft.NET\Framework64\v4.0.30319\csc.exe"
set "UMDIR=%ProgramFiles(x86)%\Windows Kits\10\UnionMetadata"
set "RW=%WINDIR%\Microsoft.NET\assembly\GAC_MSIL\System.Runtime.WindowsRuntime\v4.0_4.0.0.0__b77a5c561934e089\System.Runtime.WindowsRuntime.dll"
set "SR=%WINDIR%\Microsoft.NET\assembly\GAC_MSIL\System.Runtime\v4.0_4.0.0.0__b03f5f7f11d50a3a\System.Runtime.dll"

set "WINMD="
rem only numbered SDK versions carry Windows.winmd (Facade is a different folder)
for /f "delims=" %%d in ('dir /b /ad /o-n "%UMDIR%" 2^>nul ^| findstr /r "^[0-9]"') do (
    if exist "%UMDIR%\%%d\Windows.winmd" if not defined WINMD set "WINMD=%UMDIR%\%%d\Windows.winmd"
)
if not defined WINMD (
    echo Windows SDK metadata not found under "%UMDIR%".
    echo Install the Windows SDK; without it the cover art stays off.
    exit /b 1
)
echo using %WINMD%

"%CSC%" -nologo -target:exe -out:"%~dp0nowplaying.exe" -r:"%WINMD%" -r:"%SR%" -r:"%RW%" "%~dp0nowplaying.cs"
if errorlevel 1 (
    echo Build failed.
    exit /b 1
)
echo Built %~dp0nowplaying.exe
