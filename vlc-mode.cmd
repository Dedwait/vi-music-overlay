@echo off
rem VI Music Overlay, driven by VLC instead of Spotify.
rem VLC must already be running with its web interface:
rem   vlc.exe --extraintf http --http-password vimusic --http-port 8080
rem Override the port or password with extra switches, e.g. -VlcPort 8090 -VlcPassword secret
powershell.exe -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "%~dp0spotify-dj.ps1" -Player vlc %*
