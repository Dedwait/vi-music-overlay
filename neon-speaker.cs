using System;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Windows.Forms;

// An 80s round neon sunset sign: blue bands up top, pink and magenta below, dark
// palm silhouettes, and a cyan-to-pink neon rim. The band lines flutter on a
// heartbeat while the track plays and hold still when it pauses.
public sealed class NeonSpeaker : Control
{
    static readonly Color Cyan = Color.FromArgb(0, 240, 255);
    static readonly Color Pink = Color.FromArgb(255, 47, 176);
    static readonly Color Magenta = Color.FromArgb(196, 60, 235);
    static readonly Color Back = Color.FromArgb(16, 16, 18);
    static readonly Color Silhouette = Color.FromArgb(14, 10, 24);

    // the sign: centre and radius inside the 72 px canvas
    const float Cx = 36f, Cy = 36f, R = 30f;

    // where the rim switches from cyan to pink, kept equal to the top of the first
    // pink band so the outline and the stripes break colour on the same line
    const float RimSplit = 31f;

    // horizontal bands, top to bottom: the boundary heights and the colour each
    // band is filled with
    static readonly float[] Edge =
    {
        6f, 11f, 15f, 19f, 24f, 28f, 31f, 35f, 39f, 43f, 47f, 51f, 55f, 59f, 62f, 66f
    };
    static readonly Color[] Band =
    {
        Color.FromArgb(12, 44, 140),    // deep blue
        Color.FromArgb(28, 88, 220),    // blue
        Color.FromArgb(0, 200, 255),    // cyan sliver
        Color.FromArgb(28, 88, 220),    // blue
        Color.FromArgb(0, 200, 255),    // cyan sliver
        Color.FromArgb(45, 110, 235),   // light blue, just above the horizon
        Color.FromArgb(255, 47, 176),   // pink
        Color.FromArgb(196, 60, 235),   // magenta
        Color.FromArgb(255, 47, 176),   // pink
        Color.FromArgb(196, 60, 235),   // magenta
        Color.FromArgb(230, 40, 160),   // deep pink
        Color.FromArgb(150, 40, 210),   // purple
        Color.FromArgb(120, 30, 190),   // purple
        Color.FromArgb(74, 20, 120),    // deep purple
        Color.FromArgb(30, 10, 46),     // near black, under the horizon
    };

    float phase = 0f;

    public NeonSpeaker()
    {
        SetStyle(ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer |
                 ControlStyles.UserPaint | ControlStyles.ResizeRedraw, true);
        BackColor = Back;
        Width = 72;
        Height = 72;
    }

    public void Advance()
    {
        phase += 0.14f;
        if (phase > 10000f) phase = 0f;
        Invalidate();
    }

    // for the test harness: draw a specific frame without the timer
    public void SetPhase(float p) { phase = p; Invalidate(); }

    // A heartbeat: one sharp thump, a softer second one, then a rest. Zero between
    // beats, so the bands lie flat and the picture is calm when paused.
    static float Heartbeat(float t)
    {
        float lub = (float)Math.Exp(-Math.Pow((t - 0.10f) / 0.055f, 2));
        float dub = 0.65f * (float)Math.Exp(-Math.Pow((t - 0.30f) / 0.070f, 2));
        float v = lub + dub;
        return v > 1f ? 1f : v;
    }

    // the palm from the equaliser's old life: trunk plus five drooping fronds
    static GraphicsPath PalmPath()
    {
        var p = new GraphicsPath();
        var crown = new PointF(35.4f, 22.5f);

        p.AddBezier(29.8f, 39.0f, 31.4f, 33.5f, 33.4f, 27.5f, 35.0f, 22.5f);
        p.AddBezier(35.0f, 22.5f, 36.6f, 27.5f, 34.8f, 33.5f, 33.0f, 39.0f);
        p.CloseFigure();

        Frond(p, crown, new PointF(32.5f, 12.0f), new PointF(23.0f, 11.0f), new PointF(11.0f, 26.5f),
                       new PointF(19.5f, 23.5f), new PointF(28.5f, 24.5f));
        Frond(p, crown, new PointF(38.5f, 12.0f), new PointF(48.0f, 11.0f), new PointF(60.0f, 26.0f),
                       new PointF(51.5f, 23.5f), new PointF(42.5f, 24.5f));
        Frond(p, crown, new PointF(29.5f, 19.5f), new PointF(21.0f, 23.5f), new PointF(15.0f, 34.5f),
                       new PointF(21.5f, 33.0f), new PointF(30.0f, 27.5f));
        Frond(p, crown, new PointF(41.5f, 19.5f), new PointF(50.0f, 23.5f), new PointF(56.0f, 34.5f),
                       new PointF(49.5f, 33.0f), new PointF(41.0f, 27.5f));
        Frond(p, crown, new PointF(30.0f, 15.0f), new PointF(31.5f, 10.5f), new PointF(35.6f, 10.2f),
                       new PointF(39.8f, 10.5f), new PointF(41.5f, 15.0f));
        return p;
    }

    static void Frond(GraphicsPath p, PointF crown, PointF a, PointF b, PointF tip, PointF c, PointF d)
    {
        p.AddBezier(crown, a, b, tip);
        p.AddBezier(tip, c, d, crown);
        p.CloseFigure();
    }

    // one silhouette: the palm path, scaled and moved to its spot. Width and height
    // scale separately so the palms can grow up towards the middle of the sign
    // without growing so wide that the two of them merge.
    static void DrawPalm(Graphics g, GraphicsPath palm, float cx, float baseY, float sx, float sy, Color fill)
    {
        var state = g.Save();
        var m = new Matrix();
        m.Translate(-35.5f, -39f);                    // origin at the base of the trunk
        m.Scale(sx, sy, MatrixOrder.Append);
        m.Translate(cx, baseY, MatrixOrder.Append);
        // multiplied into the canvas transform, not assigned over it, or the palms
        // would be drawn at the sign's 72 px scale while everything else grew
        g.MultiplyTransform(m);
        using (var b = new SolidBrush(fill)) g.FillPath(b, palm);
        g.Restore(state);
    }

    protected override void OnPaint(PaintEventArgs e)
    {
        var g = e.Graphics;
        g.SmoothingMode = SmoothingMode.AntiAlias;
        g.Clear(Back);

        // Everything below is drawn in the 72 px canvas this sign was designed in.
        // The panel sizes the control to the height of its rectangle, so scale the
        // canvas to fit instead of leaving the sign small inside a bigger box.
        if (Width != 72 || Height != 72)
            g.ScaleTransform(Width / 72f, Height / 72f);

        float pulse = 0.7f + 0.3f * (float)Math.Sin(phase * 0.22f);
        float beat = Heartbeat((phase * 0.55f) % 1f);

        using (var disc = new GraphicsPath())
        {
            disc.AddEllipse(Cx - R, Cy - R, R * 2f, R * 2f);

            // everything inside the sign is clipped to the disc
            var state = g.Save();
            g.SetClip(disc);

            // Straight horizontal lines that shift up and down together, so the whole
            // sky breathes vertically. Moving as one block means neighbouring stripes
            // can never swallow each other, whatever the amplitude. At rest (beat 0)
            // the shift is zero and every line sits on its designed height.
            float shift = beat * (5.2f * (float)Math.Sin(phase * 0.75f) +
                                  1.6f * (float)Math.Sin(phase * 1.7f + 0.9f));

            for (int i = 0; i < Band.Length; i++)
            {
                // the first and last bands reach past the disc, so no background can
                // show at the top or bottom edge while the sky is shifted
                float top = Edge[i] + shift - (i == 0 ? 12f : 0f);
                float bottom = Edge[i + 1] + shift + (i == Band.Length - 1 ? 12f : 0f);
                using (var b = new SolidBrush(Band[i]))
                    g.FillRectangle(b, -4f, top, 80f, bottom - top);
            }

            // a dim glow along the horizon, the way the poster fades at the bottom
            using (var b = new LinearGradientBrush(new RectangleF(0f, 44f, 72f, 22f),
                       Color.FromArgb(0, 0, 0, 0), Color.FromArgb(90, 10, 4, 20), LinearGradientMode.Vertical))
                g.FillRectangle(b, 0f, 44f, 72f, 22f);

            // palms silhouetted against the bands
            using (var palm = PalmPath())
            {
                DrawPalm(g, palm, 22.0f, 57.0f, 0.50f, 0.74f, Silhouette);
                DrawPalm(g, palm, 49.5f, 58.5f, 0.54f, 0.80f, Silhouette);
            }

            g.Restore(state);

            // The rim changes colour on the same line where the blue bands give way
            // to pink (the top of the first pink band), not at the middle of the sign.
            float splitDx = RimSplit - Cy;                                  // negative: above centre
            float splitDeg = (float)(Math.Asin(Math.Max(-1f, Math.Min(1f, -splitDx / R))) * 180.0 / Math.PI);
            float leftAngle = 180f + splitDeg;
            float rightAngle = 360f - splitDeg;
            float cyanSweep = rightAngle - leftAngle;

            using (var top = new GraphicsPath())
            using (var bottom = new GraphicsPath())
            {
                top.AddArc(Cx - R, Cy - R, R * 2f, R * 2f, leftAngle, cyanSweep);
                bottom.AddArc(Cx - R, Cy - R, R * 2f, R * 2f, rightAngle, 360f - cyanSweep);

                Glow(g, top, Cyan, 6f, 70, pulse);
                Glow(g, top, Cyan, 2.6f, 150, pulse);
                using (var pen = new Pen(Color.FromArgb(250, Cyan), 1.6f)) g.DrawPath(pen, top);

                Glow(g, bottom, Magenta, 6f, 70, pulse);
                Glow(g, bottom, Pink, 2.6f, 150, pulse);
                using (var pen = new Pen(Color.FromArgb(250, Pink), 1.6f)) g.DrawPath(pen, bottom);
            }
        }
    }

    static void Glow(Graphics g, GraphicsPath path, Color c, float width, int alpha, float pulse)
    {
        int a = (int)(alpha * pulse);
        if (a < 0) a = 0;
        if (a > 255) a = 255;
        using (var pen = new Pen(Color.FromArgb(a, c), width)) g.DrawPath(pen, path);
    }
}
