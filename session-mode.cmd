@echo off
rem VI Music Overlay, driven by whatever Windows calls the current media session:
rem a YouTube Music tab in Chrome or Edge, or Windows Media Player.
rem Add -SessionUrl https://music.youtube.com to open the page when a game starts
rem with nothing playing, and -PlayerProcess chrome (or wmplayer) for the volume chords.
powershell.exe -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "%~dp0spotify-dj.ps1" -Player session %*
