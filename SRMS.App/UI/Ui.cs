using System.Data;

namespace SRMS.UI;

public static class Ui
{
    public static TextBox Txt(int width = 260, bool password = false, bool multiline = false) => new()
    {
        Width = width,
        UseSystemPasswordChar = password,
        Multiline = multiline,
        Height = multiline ? 90 : 28,
        ScrollBars = multiline ? ScrollBars.Vertical : ScrollBars.None,
        Font = Theme.Base,
        BorderStyle = BorderStyle.FixedSingle,
        Margin = new Padding(0, 2, 0, 2),
    };

    public static ComboBox Combo(int width = 260) => new()
    {
        DropDownStyle = ComboBoxStyle.DropDownList, Width = width, Font = Theme.Base,
        FlatStyle = FlatStyle.System, Margin = new Padding(0, 2, 0, 2), BindingContext = new BindingContext(),
    };

    public static DateTimePicker Date() => new() { Format = DateTimePickerFormat.Custom, CustomFormat = "dd MMM yyyy", Width = 160, Font = Theme.Base };

    public static Label Lbl(string text, Font? font = null, Color? color = null) => new()
    {
        Text = text, AutoSize = true, Font = font ?? Theme.Base, ForeColor = color ?? Theme.Text,
        Margin = new Padding(0, 8, 8, 0),
    };

    public static Label Hint(string text, int maxWidth = 900) => new()
    {
        Text = text, AutoSize = true, ForeColor = Theme.Muted, Font = Theme.Small,
        MaximumSize = new Size(maxWidth, 0), Margin = new Padding(0, 4, 0, 0),
    };

    public static FlowLayoutPanel Flow(params Control[] controls)
    {
        var f = new FlowLayoutPanel { AutoSize = true, AutoSizeMode = AutoSizeMode.GrowAndShrink, WrapContents = false, Margin = new Padding(0), BackColor = Color.Transparent };
        f.Controls.AddRange(controls);
        return f;
    }

    public static Panel Rows(params (Control Control, float Percent)[] rows)
    {
        var panel = new Panel { Dock = DockStyle.Fill, BackColor = Color.Transparent };
        int fill = Array.FindIndex(rows, r => r.Percent > 0);
        if (fill < 0) fill = rows.Length;
        if (fill < rows.Length) { rows[fill].Control.Dock = DockStyle.Fill; panel.Controls.Add(rows[fill].Control); }
        for (int i = fill + 1; i < rows.Length; i++) { rows[i].Control.Dock = DockStyle.Bottom; panel.Controls.Add(rows[i].Control); }
        for (int i = fill - 1; i >= 0; i--) { rows[i].Control.Dock = DockStyle.Top; panel.Controls.Add(rows[i].Control); }
        return panel;
    }

    public static Card GridCard(DataGridView grid)
    {
        GridFormatter.Attach(grid);
        grid.Dock = DockStyle.Fill;
        var card = new Card { Dock = DockStyle.Fill };
        var footer = new Label
        {
            Dock = DockStyle.Bottom, Height = 30, Font = Theme.Small, ForeColor = Theme.Muted,
            TextAlign = ContentAlignment.MiddleLeft, Padding = new Padding(10, 0, 0, 0), BackColor = Theme.Card,
        };
        grid.DataBindingComplete += (_, _) => footer.Text = GridFormatter.CountText(grid);
        grid.DataSourceChanged += (_, _) => { if (grid.DataSource is null) footer.Text = ""; };
        card.Controls.Add(grid);
        card.Controls.Add(footer);
        return card;
    }

    public static void Fill(ComboBox combo, DataTable source, string display, string value, string? allText = null)
    {
        var t = new DataTable();
        t.Columns.Add("Value", typeof(object));
        t.Columns.Add("Text", typeof(string));
        if (allText != null) t.Rows.Add(DBNull.Value, allText);
        foreach (DataRow r in source.Rows) t.Rows.Add(r[value], Convert.ToString(r[display]));
        combo.DataSource = null;
        combo.DisplayMember = "Text";
        combo.ValueMember = "Value";
        combo.DataSource = t;
    }

    static object? ValueOf(ComboBox combo) =>
        combo.InvokeRequired ? combo.Invoke(() => combo.SelectedValue) : combo.SelectedValue;

    public static int? SelectedInt(ComboBox combo) =>
        ValueOf(combo) is { } v and not DBNull ? Convert.ToInt32(v) : null;

    public static string? SelectedString(ComboBox combo) =>
        ValueOf(combo) is { } v and not DBNull ? Convert.ToString(v) : null;

    public static DataRowView? SelectedRow(DataGridView grid) => grid.CurrentRow?.DataBoundItem as DataRowView;

    public static IEnumerable<Control> Descendants(Control root)
    {
        foreach (Control c in root.Controls)
        {
            yield return c;
            foreach (var d in Descendants(c)) yield return d;
        }
    }
}
