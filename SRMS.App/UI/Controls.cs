using System.ComponentModel;
using System.Drawing.Drawing2D;
using SRMS.Security;

namespace SRMS.UI;

static class PaintHelper
{
    public static Color BackOf(Control? c)
    {
        for (; c != null; c = c.Parent)
            if (c.BackColor.A == 255) return c.BackColor;
        return Theme.Background;
    }
}

public class Card : Panel
{
    const int Radius = 10;

    public Card()
    {
        BackColor = Theme.Card;
        Padding = new Padding(4);
        DoubleBuffered = true;
        SetStyle(ControlStyles.ResizeRedraw | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer, true);
    }

    protected override void OnPaintBackground(PaintEventArgs e)
    {
        var g = e.Graphics;
        g.Clear(PaintHelper.BackOf(Parent));
        g.SmoothingMode = SmoothingMode.AntiAlias;
        using var path = Pill.Rounded(new Rectangle(0, 0, Width - 1, Height - 1), Radius);
        using var fill = new SolidBrush(BackColor);
        using var pen = new Pen(Theme.Border);
        g.FillPath(fill, path);
        g.DrawPath(pen, path);
    }
}

public sealed class RoundButton : Button
{
    bool hover, pressed;

    [DesignerSerializationVisibility(DesignerSerializationVisibility.Hidden)]
    public Color Line { get; set; } = Theme.Border;

    [DesignerSerializationVisibility(DesignerSerializationVisibility.Hidden)]
    public Color HoverColor { get; set; } = Theme.Background;

    public RoundButton()
    {
        SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer |
                 ControlStyles.ResizeRedraw | ControlStyles.SupportsTransparentBackColor, true);
        FlatStyle = FlatStyle.Flat;
        FlatAppearance.BorderSize = 0;
    }

    protected override void OnMouseEnter(EventArgs e) { hover = true; Invalidate(); base.OnMouseEnter(e); }
    protected override void OnMouseLeave(EventArgs e) { hover = pressed = false; Invalidate(); base.OnMouseLeave(e); }
    protected override void OnMouseDown(MouseEventArgs e) { pressed = true; Invalidate(); base.OnMouseDown(e); }
    protected override void OnMouseUp(MouseEventArgs e) { pressed = false; Invalidate(); base.OnMouseUp(e); }

    protected override void OnPaint(PaintEventArgs e)
    {
        var g = e.Graphics;
        g.Clear(PaintHelper.BackOf(Parent));
        g.SmoothingMode = SmoothingMode.AntiAlias;
        var fill = !Enabled ? Color.FromArgb(160, BackColor) : pressed ? ControlPaint.Dark(HoverColor, 0.05f) : hover ? HoverColor : BackColor;
        using var path = Pill.Rounded(new Rectangle(0, 0, Width - 1, Height - 1), 8);
        using (var b = new SolidBrush(fill)) g.FillPath(b, path);
        if (Line != BackColor) using (var p = new Pen(Line)) g.DrawPath(p, path);
        TextRenderer.DrawText(g, Text, Font, ClientRectangle, Enabled ? ForeColor : Theme.Muted,
            TextFormatFlags.HorizontalCenter | TextFormatFlags.VerticalCenter | TextFormatFlags.SingleLine);
    }
}

public sealed class Pill : Control
{
    public Pill(string text, Color back, Color fore)
    {
        Text = text;
        BackColor = back;
        ForeColor = fore;
        Font = Theme.Chip;
        DoubleBuffered = true;
        SetStyle(ControlStyles.SupportsTransparentBackColor | ControlStyles.ResizeRedraw, true);
        Margin = new Padding(6, 4, 0, 0);
        FitText();
    }

    public void Set(string text, Color back, Color fore)
    {
        Text = text;
        BackColor = back;
        ForeColor = fore;
        FitText();
        Invalidate();
    }

    void FitText()
    {
        var s = TextRenderer.MeasureText(Text, Font);
        Size = new Size(s.Width + 16, s.Height + 6);
    }

    protected override void OnPaintBackground(PaintEventArgs e) => e.Graphics.Clear(PaintHelper.BackOf(Parent));

    protected override void OnPaint(PaintEventArgs e)
    {
        e.Graphics.SmoothingMode = SmoothingMode.AntiAlias;
        using var path = Rounded(new Rectangle(0, 0, Width - 1, Height - 1), Height / 2);
        using var brush = new SolidBrush(BackColor);
        e.Graphics.FillPath(brush, path);
        TextRenderer.DrawText(e.Graphics, Text, Font, ClientRectangle, ForeColor,
            TextFormatFlags.HorizontalCenter | TextFormatFlags.VerticalCenter);
    }

    public static GraphicsPath Rounded(Rectangle r, int radius)
    {
        var p = new GraphicsPath();
        int d = Math.Max(1, radius * 2);
        p.AddArc(r.X, r.Y, d, d, 180, 90);
        p.AddArc(r.Right - d, r.Y, d, d, 270, 90);
        p.AddArc(r.Right - d, r.Bottom - d, d, d, 0, 90);
        p.AddArc(r.X, r.Bottom - d, d, d, 90, 90);
        p.CloseFigure();
        return p;
    }

    public static Pill ForLevel(int level) => new(Levels.Name(level), Levels.Back(level), Levels.Fore(level));
}

public sealed class Avatar : Control
{
    public Avatar(string name, int size, Color back)
    {
        Text = string.Concat(name.Replace("Dr.", "").Split(' ', StringSplitOptions.RemoveEmptyEntries).Take(2).Select(w => char.ToUpperInvariant(w[0])));
        BackColor = back;
        ForeColor = Color.White;
        Size = new Size(size, size);
        Font = new Font("Segoe UI Semibold", size / 3.2f);
        DoubleBuffered = true;
    }

    protected override void OnPaintBackground(PaintEventArgs e) => e.Graphics.Clear(PaintHelper.BackOf(Parent));

    protected override void OnPaint(PaintEventArgs e)
    {
        e.Graphics.SmoothingMode = SmoothingMode.AntiAlias;
        using var b = new SolidBrush(BackColor);
        e.Graphics.FillEllipse(b, 0, 0, Width - 1, Height - 1);
        TextRenderer.DrawText(e.Graphics, Text, Font, ClientRectangle, ForeColor,
            TextFormatFlags.HorizontalCenter | TextFormatFlags.VerticalCenter);
    }
}

public sealed class NavButton : Control
{
    readonly string glyph;
    bool hover;
    bool active;

    public NavButton(string glyph, string text)
    {
        this.glyph = glyph;
        Text = text;
        Size = new Size(240, 38);
        Margin = new Padding(0, 1, 0, 1);
        Cursor = Cursors.Hand;
        Font = Theme.Base;
        DoubleBuffered = true;
    }

    [DesignerSerializationVisibility(DesignerSerializationVisibility.Hidden)]
    public bool Active
    {
        get => active;
        set { active = value; Invalidate(); }
    }

    protected override void OnMouseEnter(EventArgs e) { hover = true; Invalidate(); base.OnMouseEnter(e); }
    protected override void OnMouseLeave(EventArgs e) { hover = false; Invalidate(); base.OnMouseLeave(e); }

    protected override void OnPaint(PaintEventArgs e)
    {
        var g = e.Graphics;
        g.Clear(active ? Theme.SidebarHover : hover ? Color.FromArgb(41, 54, 74) : Theme.Sidebar);
        if (active)
            using (var b = new SolidBrush(Theme.Accent)) g.FillRectangle(b, 0, 6, 4, Height - 12);
        var fore = active ? Color.White : Theme.SidebarText;
        using var icon = Theme.Icon(12f);
        TextRenderer.DrawText(g, glyph, icon, new Rectangle(18, 0, 26, Height), fore,
            TextFormatFlags.VerticalCenter | TextFormatFlags.HorizontalCenter);
        TextRenderer.DrawText(g, Text, active ? Theme.Bold : Theme.Base, new Rectangle(52, 0, Width - 56, Height), fore,
            TextFormatFlags.VerticalCenter | TextFormatFlags.EndEllipsis);
    }
}

public sealed class IconButton : Button
{
    public IconButton(string glyph, string tooltip, Action onClick, Color back, Color fore)
    {
        Text = glyph;
        Font = Theme.Icon(11f);
        Size = new Size(38, 34);
        FlatStyle = FlatStyle.Flat;
        BackColor = back;
        ForeColor = fore;
        Cursor = Cursors.Hand;
        Margin = new Padding(4, 0, 0, 0);
        FlatAppearance.BorderSize = 0;
        FlatAppearance.MouseOverBackColor = Theme.SidebarHover;
        new ToolTip().SetToolTip(this, tooltip);
        Click += (_, _) => onClick();
    }
}

public sealed class KpiCard : Card
{
    public KpiCard(string title, string? value, string note, int level, int sessionLevel)
    {
        Size = new Size(260, 112);
        Margin = new Padding(0, 0, 16, 16);
        bool restricted = value is null;

        var bar = new Panel { Dock = DockStyle.Left, Width = 4, BackColor = Levels.Back(level) };
        var titleL = new Label { Text = title.ToUpperInvariant(), Font = Theme.Chip, ForeColor = Theme.Muted, AutoSize = true, Location = new Point(18, 14) };
        string t = title.ToLowerInvariant();
        string glyph = t.Contains("denial") ? Theme.GShield : t.Contains("lock") ? Theme.GLock : t.Contains("account") ? Theme.GUsers
                     : t.Contains("grade") || t.Contains("average") ? Theme.GGrades : t.Contains("attend") || t.Contains("lecture") ? Theme.GAttendance
                     : t.Contains("student") ? Theme.GStudents : Theme.GCourses;
        var tile = new Label
        {
            Text = glyph, Font = Theme.Icon(14f), AutoSize = false, Size = new Size(42, 42), Location = new Point(18, 36),
            TextAlign = ContentAlignment.MiddleCenter, ForeColor = Levels.Back(level),
            BackColor = Color.FromArgb(28, Levels.Back(level)),
        };
        var valueL = new Label
        {
            Text = restricted ? "Restricted" : value, AutoSize = true, Location = new Point(68, 34),
            Font = restricted ? Theme.H2 : Theme.Kpi, ForeColor = restricted ? Theme.Muted : Theme.Text,
        };
        var noteL = new Label
        {
            Text = restricted ? $"Needs a {Levels.Title(level)} session (No Read Up)" : note,
            AutoSize = false, Size = new Size(230, 20), Location = new Point(18, 82), AutoEllipsis = true,
            Font = Theme.Small, ForeColor = restricted ? Theme.Warning : Theme.Muted,
        };
        var chip = Pill.ForLevel(level);
        chip.Location = new Point(Width - chip.Width - 14, 46);
        chip.Anchor = AnchorStyles.Top | AnchorStyles.Right;
        noteL.Anchor = AnchorStyles.Left | AnchorStyles.Top | AnchorStyles.Right;
        Controls.AddRange([chip, tile, titleL, valueL, noteL, bar]);
    }
}

public sealed class BarChart : Control
{
    readonly List<(string Label, int Value, Color Color)> items = [];
    [DesignerSerializationVisibility(DesignerSerializationVisibility.Hidden)]
    public string Caption { get; set; } = "";

    public BarChart()
    {
        DoubleBuffered = true;
        BackColor = Theme.Card;
        Font = Theme.Base;
        SetStyle(ControlStyles.ResizeRedraw, true);
    }

    public void SetData(IEnumerable<(string Label, int Value, Color Color)> data)
    {
        items.Clear();
        items.AddRange(data);
        Invalidate();
    }

    protected override void OnPaint(PaintEventArgs e)
    {
        var g = e.Graphics;
        g.Clear(BackColor);
        g.SmoothingMode = SmoothingMode.AntiAlias;
        TextRenderer.DrawText(g, Caption, Theme.Bold, new Point(16, 10), Theme.Text);
        if (items.Count == 0) return;

        int top = 40, labelW = 110, rowH = Math.Max(18, (Height - top - 10) / items.Count);
        int max = Math.Max(1, items.Max(i => i.Value));
        int barMax = Width - labelW - 80;
        for (int i = 0; i < items.Count; i++)
        {
            var (label, value, color) = items[i];
            int y = top + i * rowH;
            TextRenderer.DrawText(g, label, Theme.Small, new Rectangle(16, y, labelW - 20, rowH - 4), Theme.Muted,
                TextFormatFlags.VerticalCenter | TextFormatFlags.Right);
            int w = (int)(barMax * (value / (double)max));
            using (var track = new SolidBrush(Theme.Background))
                g.FillRectangle(track, labelW, y + 4, barMax, rowH - 12);
            if (w > 0)
                using (var b = new SolidBrush(color))
                using (var path = Pill.Rounded(new Rectangle(labelW, y + 4, Math.Max(w, 6), rowH - 12), 3))
                    g.FillPath(b, path);
            TextRenderer.DrawText(g, value.ToString(), Theme.Bold, new Rectangle(labelW + barMax + 8, y, 60, rowH - 4), Theme.Text,
                TextFormatFlags.VerticalCenter);
        }
    }
}
