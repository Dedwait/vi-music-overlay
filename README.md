# VI Music Overlay

An overlay music player for PC games. It was built for the LARP, Xiaohu and CNF
builds — and it works with any game you can name a process for. Pulls music and
cover art from one of three players on Windows: Spotify, VLC, or the Windows media
session — which covers a YouTube Music tab in a browser and Windows Media Player.
See [The three players](#the-three-players).

Basic controls work on your controller or keyboard, black background can be toggled
transparent, be sure to turn off your in game radio and rock out!

It already watches the LARP, Xiaohu and CNF builds, the VODKA build, Heroes of the Storm and Diablo IV; to follow your own
game, add one line to `games.txt` — see
[Following your own game](#following-your-own-game).

![The neon sunset sign, drawn by neon-speaker.cs](images/neon-sign.png)

The sign on the left breathes with the music — its pink and blue bands shift
vertically on a heartbeat while the track plays, and freeze mid-frame when it
pauses. Nothing is ever drawn on top of your game by a hook; the panel is a
separate layered window that Windows ignores for mouse and focus.

## What it does

- **Overlay panel** — top-right of the game window, follows the window, click-through,
  never takes focus. Only visible while the game is running.
- **Neon sunset sign** — blue and pink horizontal bands, two palm silhouettes,
  cyan-to-pink neon rim. The band lines flutter vertically on a heartbeat during
  playback and hold perfectly still when paused.
- **Track text** — artist and title in purple neon, sized to fit.
- **Album art** — cover art as tall as the panel, taken from the player, or looked up online
  and cached when the file carries none.
- **Adjustable position** — `-OverlayRight` / `-OverlayTop` keep it clear of the
  game's own HUD, and every game remembers the spot you left the panel in.
- **Controls** — controller, or bracket chords for next / previous / play-pause.
- **Game-aware audio** — starts the music when the game launches (starting the
  player itself if it is not open), pauses it when the game exits, and can pause
  when the game loses focus. Works with all three players.

## Requirements

- Windows 10 or 11, PowerShell 5.1 (the one built into Windows).
- The Spotify desktop app (the overlay reads the Windows media session), VLC
  media player — see [Using VLC instead](#using-vlc-instead-of-spotify) — or nothing
  at all: `-Player session` follows whatever Windows lists as the current media
  session, which covers a YouTube Music tab in Chrome or Edge and Windows Media
  Player. See [YouTube Music, or Windows Media Player](#youtube-music-or-windows-media-player).
- Any PC game with a window — name its process in `games.txt`, see
  [Following your own game](#following-your-own-game). Watched out of the box:
  `larp.exe` (the LARP build), `victory.exe` (the Xiaohu build), `cnf.exe` (the CNF
  build), VODKA (`vodka`, the `vodka.exe` in `D:\Vodka`, not its launcher), Heroes of
  the Storm (`HeroesOfTheStorm_x64`) and Diablo IV (`Diablo IV`, a name with a space
  in it).
- Nothing else to install by hand: a player that is missing is downloaded for you
  (see [What it downloads for you](#what-it-downloads-for-you)), and the small
  `nowplaying.exe` that reads album art and exact titles ships beside the scripts.
  The Windows SDK is only needed to build that helper yourself with
  `build-nowplaying.cmd`; without it the overlay falls back to the player's window
  title and shows no cover. VLC mode reads everything from VLC's HTTP interface.

## Install

1. Copy the files to a folder, e.g. `C:\tools\spotify-dj`.
2. Run it:

   ```bat
   spotify-dj.cmd
   ```

   A tray icon appears. The panel shows up when the game starts, and if Spotify is
   not open it is started and set playing, so a session can begin with nothing but
   the game. A player that is not installed at all is downloaded first — see
   [What it downloads for you](#what-it-downloads-for-you).
3. If your game is not one of the ones already listed, add its process name to
   `games.txt` — see [Following your own game](#following-your-own-game).
4. Optional: to have the overlay waiting from login, put a shortcut to
   `spotify-dj.cmd` in `shell:startup` (press Win+R, type `shell:startup`). It then
   covers every game in `games.txt`, including ones started without a launcher.

## What it downloads for you

A fresh machine needs one thing the overlay cannot do without: a player to read.
On the first run, and again whenever that player is missing, the helper installs
it quietly and writes each step to the log, so nothing has to be fetched by hand:

- **Spotify** (Spotify mode) — `winget install Spotify.Spotify`, and if winget is
  not on the machine, the vendor's own setup from
  `download.scdn.co/SpotifySetup.exe`, run as `/silent /skip-app-launch`. It
  installs for the signed-in user, so Windows asks for no administrator password.
- **VLC** (VLC mode) — `winget install VideoLAN.VLC`, and the fallback is the
  current build named by `get.videolan.org/vlc/last/win64/`, run as
  `/L=1033 /S`. VLC's installer asks Windows for administrator rights itself.

Nothing else is fetched: `nowplaying.exe` is in the folder already, and the games
are in `games.txt`. The files land in `%TEMP%`, and every `install:` line in the
log says what happened. Pass `-NoAutoInstall` to stop the helper from installing
anything; it then logs which player is missing and leaves your machine alone.

## Following your own game

The overlay follows whichever watched process is running: that window is where the
panel sits, its exit pauses the music, and with `-PauseOnUnfocus` its focus is what
keeps the music going. Nothing in it is particular to those builds, so any game with a
window can be added by name.

1. **Find the process name.** Start the game, open Task Manager (Ctrl+Shift+Esc) and
   look in the **Details** tab for the game's `.exe`; the name you want is that
   without the `.exe`. Pick the process that owns the game window, not the launcher —
   many games start a small launcher that hands over to the real client:

   | On disk | The running process to name |
   | --- | --- |
   | `Heroes of the Storm.exe` | `HeroesOfTheStorm_x64` |
   | `Cyberpunk 2077.exe` | `Cyberpunk2077` |
   | `Diablo IV.exe` | `Diablo IV` |

   In the **Processes** tab, the row whose window title is the game's title is the
   one the panel would be measured against.
2. **Add a line to `games.txt`** beside the script. One process name per line;
   blank lines and anything after `#` are ignored, so a line can carry a note:

   ```
   Cyberpunk2077     # Cyberpunk 2077
   ```
3. **Restart the helper.** Right-click the tray icon → Exit, then run
   `spotify-dj.cmd` (or `vlc-mode.cmd`). Only one copy can run, so starting another
   while it is up just exits.
4. **Check it.** With the game running:

   ```bat
   powershell -ExecutionPolicy Bypass -File spotify-dj.ps1 -Status
   ```

   It names every watched process and, when one is running, prints its window
   rectangle — the panel sits in from that window's top right. `-DryRun` logs the
   game starting and stopping without touching your music.

The rest of the chords work the same for a new game: `[` + `]` + `\` and the arrow
keys walk the panel until it clears that game's HUD — see
[Fitting the panel to your game's screen](#fitting-the-panel-to-your-games-screen).

Two things to know:

- **Windowed or borderless fullscreen shows the panel.** A game in exclusive
  fullscreen covers everything layered over it, so if the panel never appears,
  switch the game's display mode.
- **The name in Task Manager is what counts**, not the shortcut or the launcher: if
  Steam, a mod manager or a wrapper starts the game, still name the process that
  ends up with the game window.

## Controls

| Action | Controller | Keyboard |
| --- | --- | --- |
| Next track | hold RB + D-pad Right | `[` + `]` + Right |
| Previous track | hold RB + D-pad Left | `[` + `]` + Left |
| Play / pause | hold RB + D-pad Down | `[` + `]` + Down |
| Toggle overlay | — | `[` + `]` + H |
| Clear the panel background | — | `[` + `]` + T |
| Change player (Spotify → VLC → session) | — | `[` + `]` + C |
| Start the selected player | — | `[` + `]` + S |
| Player volume up / down | — | `[` + `]` + U / `[` + `]` + D |
| Move the panel | — | `[` + `]` + `\` + Left / Right / Up / Down |

Hold `[` and `]` down together — the two keys either side of `P` on a US layout —
and tap the third key while they are held. The panel moves take the backslash as
well: `[` + `]` + `\` held down, then an arrow. No Ctrl or Alt is used anywhere,
which is the point: games want those for themselves.

The keyboard mirrors the controller: Left is previous, Right is next, Down is
play/pause, the same three directions the pad uses. D-pad Up is unused on both.

The panel is placed in from the game window's top right corner, so it stays there
when the window moves or is resized. If a build's window hangs a few pixels over
the edge of the screen, the distance is measured from the part of the window that
is actually on screen, so the panel lands where it does over a window that fills
the screen exactly.

### Fitting the panel to your game's screen

Every game draws something different in its top right corner — a minimap, cash, a
compass — and a different resolution or HUD scale moves all of it. Placing the panel
takes a few seconds:

1. Start the game and the overlay, and watch where the panel lands.
2. Nudge it with `[`, `]` and `\` held down together, then an arrow key:
   - `Left` moves it toward the right edge, `Right` moves it further in from it.
   - `Up` moves it toward the top edge, `Down` moves it further down.

   Each press is 10 pixels and the panel moves at once.
3. Keep pressing until it clears whatever the game draws there. That is the whole
   adjustment — there is nothing to save by hand.

The spot is written to `%LOCALAPPDATA%\VIMusicOverlay\overlay-positions.txt` as you
nudge it — one row per game, keyed by its process name (the same name you put in
`games.txt`), plus a `default` row for the times no game is running. So each game
keeps its own corner: nudge it once over Heroes of the Storm and once over another
game, and each comes back to where you left it. A game with no row yet starts from
`default`, and with neither row it uses the switches below. Delete the file to go
back to 290 pixels in and 4 down everywhere.

To set the spot up front instead, pass the same two numbers:

```bat
spotify-dj.cmd -OverlayRight 340 -OverlayTop 4
```

Once a game has a saved row, that row wins over those switches for that game, so
delete its line (or the whole file) if a switch seems to be ignored — the hotkeys
are the quicker way to change it anyway. Before per-game spots, the one shared spot
lived in `overlay-position.txt`; if that file is still there it is read once as the
`default` row, and nothing writes to it any more.

`[` + `]` + `U` and `[` + `]` + `D` move the volume of the player being followed, not
the system's. With VLC that is VLC's own volume, set through its HTTP interface;
with Spotify it is Spotify's slider in the Windows mixer, because Spotify has no
way to set its internal volume. The system volume is left alone either way.

The panel starts keyed out: only the neon sign, the track name and the cover art
float over the game, with no dark rectangle behind them. `[` + `]` + `T` brings the
backing back, and pressing it again keys it out once more. The panel goes fully opaque while it is keyed, because a colour key
and a window-wide alpha are separate mechanisms and do not always agree when
combined — the neon is brighter without the 88% film over it, which suits the
look anyway.

The chords are read by a low-level keyboard hook, and the last key of a chord is
swallowed — the game never sees the arrow, `H` or `T` that would otherwise switch
its radio or open a menu. The bracket keys themselves do reach the game, so a layout
that has them bound to something will act on that too. The controller combo
deliberately avoids D-pad Up, which the game uses to pull out the character's phone.

## The three players

One overlay, three ways to feed it. Everything else — the panel, the sign, the
cover art, the chords, the controller, the pause when the game exits — is the same
whichever one you pick. `[` + `]` + `C` cycles between them while it runs.

| Player | What the overlay reads | Start it with | What it needs |
| --- | --- | --- | --- |
| **Spotify** (default) | the media session the Spotify app publishes | `spotify-dj.cmd` | the Spotify app; fetched for you if it is missing |
| **VLC** | VLC's own web interface, which also carries title, artist and artwork | `vlc-mode.cmd` | VLC, started with `--extraintf http`; fetched for you if it is missing |
| **Session** | whatever Windows calls the current media session: a YouTube Music tab in Chrome or Edge, Windows Media Player, any other player that publishes one | `session-mode.cmd` | nothing; a browser or Windows Media Player is already on Windows |

VLC and session mode have sections of their own below:
[Using VLC instead of Spotify](#using-vlc-instead-of-spotify) and
[YouTube Music, or Windows Media Player](#youtube-music-or-windows-media-player).

A player you are not following is silenced at startup and on every switch, so two
of them never play at once.

## Using VLC instead of Spotify

Desktop VLC publishes **no** Windows media session, so there is nothing for the
overlay to read from the system. VLC is driven through its own HTTP interface
instead, which also carries title, artist and artwork.

1. Start VLC with the web interface enabled:

   ```bat
   "C:\Program Files\VideoLAN\VLC\vlc.exe" --extraintf http --http-password vimusic --http-port 8080
   ```

   (Or set it once in Preferences → All → Interface → Main interfaces → tick
   **Web**, then set the HTTP password and port there.)
2. Run the overlay in VLC mode:

   ```bat
   vlc-mode.cmd
   ```

Everything else is identical: same panel, same sign, same controller buttons and
hotkeys. `[` + `]` + `C` switches the running overlay between the two players, so it
can stay up while you change your mind. The player being left is paused first, so
you never get both playing at once, and the one you switch to is started if it was
sitting paused. The pause is verified and retried once, because a media key can
land on the wrong app. Starting the overlay also silences the player it is not
following, so relaunching in the other mode does not leave two sound sources.

**Untagged files** show the filename as the track name, which is all VLC knows.

## YouTube Music, or Windows Media Player

Spotify and VLC each have their own way in. Everything else — a YouTube Music tab
in Chrome or Edge, Windows Media Player, other players — publishes the same Windows
media session, so one mode follows all of them: **session mode**.

```bat
session-mode.cmd
```

It reads the session Windows calls current, and sends the media keys to it, so the
panel, the chords, the cover art and the pause-when-the-game-exits behaviour all
work as they do with Spotify. Two extra switches:

- `-PlayerProcess chrome` (or `msedge`, or `wmplayer`) — pins the app for the volume
  chords, `[` + `]` + `U` / `D`. Without it those two chords log a note and change
  nothing, because the session does not name a process to turn up.
- `-SessionUrl https://music.youtube.com` — the page to open if a game starts with
  no session at all. Without it the overlay leaves the music to you and logs that
  there is no session to press.

```bat
session-mode.cmd -PlayerProcess chrome -SessionUrl https://music.youtube.com
```

`[` + `]` + `C` cycles the running overlay through all three: Spotify, VLC, session.
The player it leaves is paused first, so two of them never play at once.

What to expect:

- The name and artist come from the tab's own report, so YouTube Music shows the
  title as YouTube Music words it, ads included.
- Next and previous only work if the site offers them to Windows. Music on a
  YouTube Music page does; a plain YouTube video offers play and pause only.
- A browser that is not the current session — another tab playing, or a game
  overlay of its own — can take the keys instead. Close the other tab or use
  `-PlayerProcess` to aim at the right window.

### Cover art

Most rips carry no artwork, so the overlay looks for a cover in three places, in
order:

1. Art embedded in the file, served by VLC itself.
2. An album match on Deezer — accepted only when album *and* artist agree, so a
   mixtape that happens to share a name is not used.
3. The release on MusicBrainz whose sleeve exists in the Cover Art Archive,
   matched on the disc name. This is what finds soundtracks, e.g. *V-Rock, Volume 1* for the box set rips.

A cover is cached in `%LOCALAPPDATA%\VIMusicOverlay\art`, so each album is
looked up once and loads instantly afterwards. The lookup runs on the slow tick
rather than the animation thread, so the first track of a new album can show text
alone for a second or two. The log's `cover art:` line says what was chosen, or
that nothing matched — no cover is shown rather than a wrong one.

## Command line

| Switch | What it does |
| --- | --- |
| `-Status` | Print the game window, player state, current track and cover, then exit. |
| `-TestControls` | Fire next / previous / play-pause with pauses, to check the wiring. |
| `-Probe` | Dump the audio sessions on the default output device. |
| `-DryRun` | Watch the game start/stop without touching playback. |
| `-OverlayPreview` | Show the panel for a few seconds without a game running. |
| `-OverlayRight 290` | Distance in pixels from the game window's right edge, so the panel clears the cash-on-hand meter. |
| `-OverlayTop 26` | Distance in pixels from the top edge. |
| `-Player vlc` | Drive VLC through its HTTP interface instead of Spotify. |
| `-Player session` | Follow the current Windows media session: a browser tab, Windows Media Player, anything that publishes one. |
| `-SessionUrl https://music.youtube.com` | Session mode: the page to open when a game starts with nothing playing. |
| `-VlcPort 8080`, `-VlcPassword vimusic` | Where VLC's web interface is listening. |
| `-NoAutoInstall` | Do not download a player that is missing; log which one it is instead. |

Useful others: `-GameProcess <names>` (a list, e.g. `-GameProcess larp,cnf`; given,
it replaces `games.txt` for that run — the default is the three builds above plus
whatever `games.txt` lists), `-PlayerProcess <name>`, `-PauseOnUnfocus`,
`-DrySeconds <n>`.

To follow another game, add its process name to `games.txt` beside the script and
restart the helper; no script edit is needed — see
[Following your own game](#following-your-own-game).

Log: `..\logs\spotify-dj.log` relative to the script folder.

## Files

| File | Purpose |
| --- | --- |
| `spotify-dj.ps1` | The whole app: tray icon, overlay, hotkeys, controller, loop. |
| `games.txt` | The process names the overlay watches for; add any game here. |
| `spotify-dj.cmd` | Launcher (starts PowerShell hidden). |
| `vlc-mode.cmd` | Launcher for VLC mode. |
| `session-mode.cmd` | Launcher for session mode: a browser tab or Windows Media Player. |
| `neon-speaker.cs` | The neon sunset sign control, drawn with GDI+. |
| `neon-text.cs` | The purple neon track text control. |
| `nowplaying.cs` | Reads title / artist / status / thumbnail from the Windows media session. |
| `build-nowplaying.cmd` | Compiles `nowplaying.exe` with `csc.exe` (needs the Windows SDK). |
| `nowplaying.exe` | The built helper; ship it beside the scripts. |

## How it works

- The overlay is a `Form` with `WS_EX_LAYERED | WS_EX_TRANSPARENT | WS_EX_TOOLWINDOW
  | WS_EX_NOACTIVATE`, so clicks pass through and it never steals focus.
- Playback state comes from the WASAPI audio session (`IAudioSessionManager2`).
  A full session walk costs ~40 ms, which would stutter the animation, so a
  background thread samples it about twice a second and the paint loop just reads
  a number. Transport keys nudge the watcher for an immediate re-read.
- Track, artist and cover come from the Windows media session through
  `nowplaying.exe` — PowerShell 5.1 cannot cast the WinRT stream objects, so the
  small C# helper does it and writes the thumbnail to a temp PNG. In VLC mode the
  same fields come from `/requests/status.json` and cover art from `/art`, which
  is read with `curl` because VLC's headers use a bare CR that .NET rejects.
- Transport is one function, `Send-Transport`: media keys for Spotify, VLC's own
  `pl_pause` / `pl_next` / `pl_previous` commands for VLC. Every trigger — hotkey,
  controller, tray menu, game start/stop, focus pause — goes through it.
- Cover art resolution is a ladder: VLC's `/art`, then a Deezer album search, then
  MusicBrainz + Cover Art Archive. A match must agree on the album name (and the
  artist for Deezer), because a wrong cover is worse than none. The result is kept
  in `%LOCALAPPDATA%\VIMusicOverlay\art`, one file per album.
- Everything is scaled DPI-aware (`SetProcessDPIAware`), because on a scaled
  desktop an unaware process sees a smaller resolution than the game.
- The animation only advances while playing, so pause freezes the sign exactly
  where it is and resume carries on from that frame.

## Notes

- The music is paused when the game exits, whether the overlay started it or you
  did. The track stays where it was, so the next game session picks it up again,
  and `[` + `]` + `S` starts it by hand at any time.
- If you launch the game through a wrapper script, you can start the overlay from
  there instead of from the tray.
- Only Spotify is started on demand; VLC has no sensible "resume where I left off"
  without a playlist, so in VLC mode start it yourself and the overlay takes over.
