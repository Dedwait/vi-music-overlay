@echo off
rem Starts the Spotify DJ tray helper in the background (no console window).
rem Add " -PauseOnUnfocus" to the -File arguments to pause the music when the
rem game window is not in the foreground.
start "" powershell.exe -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "%~dp0spotify-dj.ps1"
