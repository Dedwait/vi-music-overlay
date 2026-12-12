using System;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Drawing.Text;
using System.Windows.Forms;

// A single line of purple neon text: the track and artist, stroked with a soft halo
// and filled with a bright core.
public sealed class NeonText : Control
{
    static readonly Color Purple = Color.FromArgb(196, 74, 255);
    static readonly Color Core = Color.FromArgb(250, 235, 255);
    static readonly Color Back = Color.FromArgb(16, 16, 18);

    const float HaloPad = 8f;

    public string Track = "";
    public int MaxTextWidth = 700;

    public NeonText()
    {
        SetStyle(ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer |
                 ControlStyles.UserPaint | ControlStyles.ResizeRedraw, true);
        BackColor = Back;
    }

    public Font TrackFont { get { return new Font("Segoe UI", 13f, FontStyle.Bold, GraphicsUnit.Pixel); } }

    static GraphicsPath MakePath(string text, Font font, float boxWidth)
    {
        var path = new GraphicsPath();
        var fmt = new StringFormat();
        fmt.Alignment = StringAlignment.Near;
        fmt.LineAlignment = StringAlignment.Near;
        float em = font.Size * 96f / 72f;   // the font above is pixel-sized
        path.AddString(text, font.FontFamily, (int)font.Style, em, new RectangleF(0, 0, boxWidth, 2000f), fmt);
        return path;
    }

    static void DrawNeonPath(Graphics g, GraphicsPath path, Color glow)
    {
        using (var pen = new Pen(Color.FromArgb(40, glow), 9f)) { pen.LineJoin = LineJoin.Round; g.DrawPath(pen, path); }
        using (var pen = new Pen(Color.FromArgb(75, glow), 5.5f)) { pen.LineJoin = LineJoin.Round; g.DrawPath(pen, path); }
        using (var pen = new Pen(Color.FromArgb(135, glow), 2.8f)) { pen.LineJoin = LineJoin.Round; g.DrawPath(pen, path); }
        using (var pen = new Pen(Color.FromArgb(245, glow), 1.2f)) { pen.LineJoin = LineJoin.Round; g.DrawPath(pen, path); }
    }

    public Size Measure()
    {
        var font = TrackFont;
        float tw = 0, th = 0;
        if (!string.IsNullOrEmpty(Track))
            using (var p = MakePath(Track, font, MaxTextWidth)) { var b = p.GetBounds(); tw = b.Width; th = b.Height; }

        return new Size(Math.Max((int)Math.Ceiling(tw) + (int)(HaloPad * 2), 24),
                        Math.Max((int)Math.Ceiling(th) + (int)(HaloPad * 2), 24));
    }

    protected override void OnPaint(PaintEventArgs e)
    {
        var g = e.Graphics;
        g.SmoothingMode = SmoothingMode.AntiAlias;
        g.TextRenderingHint = TextRenderingHint.AntiAliasGridFit;
        g.Clear(Back);

        if (string.IsNullOrEmpty(Track)) return;

        using (var path = MakePath(Track, TrackFont, MaxTextWidth))
        {
            var b = path.GetBounds();
            g.TranslateTransform(HaloPad - b.Left, HaloPad - b.Top);
            DrawNeonPath(g, path, Purple);
            using (var fill = new SolidBrush(Core)) g.FillPath(fill, path);
            g.ResetTransform();
        }
    }
}
