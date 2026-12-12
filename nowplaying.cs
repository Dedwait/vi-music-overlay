using System;
using System.IO;
using Windows.Media.Control;
using Windows.Storage.Streams;

// nowplaying.exe [save.png] [app-id-filter] [--list]
//
// Reads the current media session and prints one line:
//   title|artist|album|status|cover
// cover is "saved" (written to the path given), "none" (no art), or "error: ...".
//
// app-id-filter is a substring of the session's SourceAppUserModelId, so
// "Spotify" or "vlc" picks that player and an empty string means "whatever the
// system considers current". --list prints every session instead, one per line:
//   appid | status | title | artist | art:yes/no
//
// Built with the Windows SDK metadata so it can read the media session properly:
//   csc -out:nowplaying.exe -r:Windows.winmd -r:System.Runtime.dll -r:System.Runtime.WindowsRuntime.dll nowplaying.cs
public static class Cover
{
    public static int Main(string[] args)
    {
        bool list = false;
        string savePath = null;
        string filter = null;

        foreach (var a in args)
        {
            if (string.Equals(a, "--list", StringComparison.OrdinalIgnoreCase)) list = true;
            else if (savePath == null) savePath = a;
            else if (filter == null) filter = a;
        }

        Console.OutputEncoding = System.Text.Encoding.UTF8;
        try
        {
            var mgr = GlobalSystemMediaTransportControlsSessionManager.RequestAsync().AsTask().GetAwaiter().GetResult();

            if (list)
            {
                int found = 0;
                foreach (var s in mgr.GetSessions())
                {
                    string title = "", artist = "", art = "no", status = "?";
                    try
                    {
                        var p = s.TryGetMediaPropertiesAsync().AsTask().GetAwaiter().GetResult();
                        title = p.Title;
                        artist = p.Artist;
                        art = p.Thumbnail != null ? "yes" : "no";
                        status = s.GetPlaybackInfo().PlaybackStatus.ToString();
                    }
                    catch (Exception ex) { status = "error:" + ex.GetType().Name; }
                    Console.WriteLine(s.SourceAppUserModelId + " | " + status + " | " + title + " | " + artist + " | art:" + art);
                    found++;
                }
                if (found == 0) Console.WriteLine("(no media sessions)");
                return found > 0 ? 0 : 1;
            }

            foreach (var s in mgr.GetSessions())
            {
                if (!string.IsNullOrEmpty(filter) &&
                    s.SourceAppUserModelId.IndexOf(filter, StringComparison.OrdinalIgnoreCase) < 0) continue;

                var p = s.TryGetMediaPropertiesAsync().AsTask().GetAwaiter().GetResult();
                string status = s.GetPlaybackInfo().PlaybackStatus.ToString();
                string cover = "none";
                if (p.Thumbnail != null && !string.IsNullOrEmpty(savePath))
                {
                    try
                    {
                        var st = p.Thumbnail.OpenReadAsync().AsTask().GetAwaiter().GetResult();
                        using (var net = st.AsStreamForRead())
                        using (var f = File.Create(savePath))
                        {
                            net.CopyTo(f);
                        }
                        cover = "saved";
                    }
                    catch (Exception ex) { cover = "error: " + ex.GetType().Name; }
                }
                Console.WriteLine(p.Title + "|" + p.Artist + "|" + p.AlbumTitle + "|" + status + "|" + cover);
                return 0;
            }
            Console.WriteLine("|||NoSession|none");
            return 1;
        }
        catch (Exception ex)
        {
            Console.WriteLine("|||Error|error: " + ex.GetType().Name);
            return 2;
        }
    }
}
