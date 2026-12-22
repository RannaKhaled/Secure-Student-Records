using System.Data;
using System.Text;
using SRMS.Data;
using SRMS.Security;

namespace SRMS.UI;

public abstract class ClassifiedPanel : UserControl
{
    protected readonly AppSession S;
    protected readonly FlowLayoutPanel Actions = Ui.Flow();
    protected readonly FlowLayoutPanel Filters = Ui.Flow();
    protected DataGridView? PrimaryGrid;

    readonly Pill chip = Pill.ForLevel(1);
    readonly Label crumb = new() { AutoSize = true, Font = Theme.Small, ForeColor = Theme.Muted, Margin = new Padding(2, 0, 0, 2) };

    [System.ComponentModel.DesignerSerializationVisibility(System.ComponentModel.DesignerSerializationVisibility.Hidden)]
    public string Breadcrumb { get => crumb.Text; set => crumb.Text = value; }
    readonly TextBox search = Ui.Txt(210);
    readonly TableLayoutPanel filterRow = new() { AutoSize = true, ColumnCount = 2, BackColor = Color.Transparent };
    readonly Panel notice = new() { Height = 64, BackColor = Theme.DangerSoft, Visible = false, Padding = new Padding(1) };
    readonly Label noticeText = new() { AutoSize = false, Font = Theme.Base, ForeColor = Theme.Text, TextAlign = ContentAlignment.MiddleLeft };
    readonly Pill noticeModel = new("", Theme.Danger, Color.White);
    readonly Panel bodyHost = new() { Dock = DockStyle.Fill, BackColor = Color.Transparent };
    readonly Panel busy = new() { Dock = DockStyle.Fill, BackColor = Theme.Background, Visible = false };
    readonly bool exportable;
    int busyCount;

    public string Title { get; }
    public string Glyph { get; }
    public int MaxLevel { get; }
    public int PanelLevel => Math.Min(MaxLevel, S.Level);
    public FlowBlock Restriction => FlowGuard.Check(PanelLevel, S.Level);
    public bool IsLoaded { get; private set; }

    public event Action? SessionExpired;
    public event Action? LevelShown;

    protected ClassifiedPanel(AppSession session, string title, string subtitle, string glyph, int maxLevel,
                              bool searchable = true, bool exportable = true, bool actionsInHeader = false)
    {
        S = session;
        Title = title;
        Glyph = glyph;
        MaxLevel = maxLevel;
        this.exportable = exportable;
        Dock = DockStyle.Fill;
        BackColor = Theme.Background;
        Padding = new Padding(28, 18, 28, 20);
        Font = Theme.Base;

        var titleRow = Ui.Flow(new Label { Text = title, Font = Theme.Title, ForeColor = Theme.Text, AutoSize = true, Margin = new Padding(0) }, chip);
        chip.Margin = new Padding(10, 12, 0, 0);
        var left = new FlowLayoutPanel { FlowDirection = FlowDirection.TopDown, AutoSize = true, WrapContents = false, Margin = new Padding(0) };
        left.Controls.Add(crumb);
        left.Controls.Add(titleRow);
        left.Controls.Add(Ui.Hint(subtitle, 1000));
        var header = new TableLayoutPanel { AutoSize = true, ColumnCount = 2, Padding = new Padding(0, 0, 0, 12) };
        header.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 100));
        header.ColumnStyles.Add(new ColumnStyle(SizeType.AutoSize));
        header.Controls.Add(left, 0, 0);

        search.PlaceholderText = "Search this table...";
        search.Margin = new Padding(16, 5, 0, 0);
        search.TextChanged += (_, _) => { if (PrimaryGrid != null) GridFormatter.Search(PrimaryGrid, search.Text); };
        var leftTools = Ui.Flow(Filters);
        if (searchable) leftTools.Controls.Add(search);
        filterRow.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 100));
        filterRow.ColumnStyles.Add(new ColumnStyle(SizeType.AutoSize));
        filterRow.Controls.Add(leftTools, 0, 0);
        if (actionsInHeader) { header.Controls.Add(Actions, 1, 0); filterRow.Visible = false; }
        else filterRow.Controls.Add(Actions, 1, 0);
        Actions.Anchor = AnchorStyles.Top | AnchorStyles.Right;
        Actions.Controls.Add(Theme.IconAction(Theme.GRefresh, "Refresh", () => _ = ReloadAsync()));
        if (exportable) Actions.Controls.Add(Theme.IconAction(Theme.GExport, "Export to CSV (Unclassified / Confidential screens only)", Export));

        var noticeBar = new Panel { Dock = DockStyle.Left, Width = 5, BackColor = Theme.Danger };
        var noticeIcon = new Label { Text = Theme.GBlocked, Font = Theme.Icon(16f), ForeColor = Theme.Danger, Dock = DockStyle.Left, Width = 52, TextAlign = ContentAlignment.MiddleCenter };
        var noticeTop = new Panel { Dock = DockStyle.Top, Height = 32 };
        noticeModel.Location = new Point(0, 9);
        noticeTop.Controls.Add(noticeModel);
        noticeText.Dock = DockStyle.Fill;
        var noticeBody = new Panel { Dock = DockStyle.Fill };
        noticeBody.Controls.Add(noticeText);
        noticeBody.Controls.Add(noticeTop);
        notice.Controls.Add(noticeBody);
        notice.Controls.Add(noticeIcon);
        notice.Controls.Add(noticeBar);
        notice.Margin = new Padding(0, 0, 0, 12);

        var spinner = new ProgressBar { Style = ProgressBarStyle.Marquee, Size = new Size(220, 6), MarqueeAnimationSpeed = 25 };
        var loading = new Label { Text = "Loading...", AutoSize = true, ForeColor = Theme.Muted, Font = Theme.Base };
        busy.Controls.Add(spinner);
        busy.Controls.Add(loading);
        busy.Resize += (_, _) =>
        {
            spinner.Location = new Point((busy.Width - spinner.Width) / 2, busy.Height / 2 - 20);
            loading.Location = new Point((busy.Width - loading.Width) / 2, busy.Height / 2);
        };
        bodyHost.Controls.Add(busy);

        Controls.Add(bodyHost);
        var gap = new Panel { Dock = DockStyle.Top, Height = 12 };
        Controls.Add(gap);
        notice.Dock = DockStyle.Top;
        Controls.Add(notice);
        filterRow.Dock = DockStyle.Top;
        Controls.Add(filterRow);
        header.Dock = DockStyle.Top;
        Controls.Add(header);
    }

    protected void SetContent(Control body)
    {
        body.Dock = DockStyle.Fill;
        bodyHost.Controls.Add(body);
        if (PrimaryGrid != null)
            PrimaryGrid.DataSourceChanged += (_, _) => { if (search.Text.Trim().Length > 0) GridFormatter.Search(PrimaryGrid, search.Text); };
        busy.BringToFront();
        ApplyClassification();
    }

    public void ApplyClassification()
    {
        int level = PanelLevel;
        chip.Set(Levels.Name(level), Levels.Back(level), Levels.Fore(level));
        FlowGuard.Apply(this, Restriction != FlowBlock.None);
        LevelShown?.Invoke();
    }

    public async Task ReloadAsync()
    {
        notice.Visible = false;
        SetBusy(true);
        try
        {
            await LoadDataAsync();
        }
        catch (SrmsException ex)
        {
            ClearData();
            ShowNotice(ex.Model, ex.Message);
            if (ex.SessionExpired) SessionExpired?.Invoke();
        }
        finally
        {
            SetBusy(false);
            IsLoaded = true;
            ApplyClassification();
        }
    }

    protected abstract Task LoadDataAsync();

    void ShowNotice(string model, string message)
    {
        noticeModel.Set(model.ToUpperInvariant(), Theme.Danger, Color.White);
        noticeText.Text = message;
        notice.Height = Math.Max(64, TextRenderer.MeasureText(message, Theme.Base, new Size(Math.Max(300, Width - 160), 0), TextFormatFlags.WordBreak).Height + 48);
        notice.Visible = true;
    }

    void SetBusy(bool on)
    {
        busyCount = Math.Max(0, busyCount + (on ? 1 : -1));
        busy.Visible = busyCount > 0;
        if (busy.Visible) busy.BringToFront();
    }

    protected Task<DataTable> CallAsync(string procedure, params (string Name, object? Value)[] args) =>
        Task.Run(() => S.Call(procedure, args));

    protected Action Later(string procedure, params (string Name, object? Value)[] args) => () => S.Call(procedure, args);

    protected async Task RunAsync(Func<Task> action)
    {
        try { await action(); }
        catch (SrmsException ex)
        {
            Notify.Error(FindForm(), ex);
            if (ex.SessionExpired) SessionExpired?.Invoke();
        }
    }

    bool fillingCourses;

    protected ComboBox AddCourseFilter(Func<Task> onChange)
    {
        var combo = Ui.Combo(250);
        Filters.Controls.Add(Ui.Lbl("Course", Theme.Bold, Theme.Muted));
        Filters.Controls.Add(combo);
        combo.SelectedIndexChanged += (_, _) => { if (!fillingCourses) _ = RunAsync(onChange); };
        return combo;
    }

    protected async Task FillCoursesAsync(ComboBox combo, bool allowAll = true)
    {
        var courses = await CallAsync("api.usp_Course_Mine");
        fillingCourses = true;
        try { Ui.Fill(combo, courses, "CourseName", "CourseID", allowAll ? "All my courses" : null); }
        finally { fillingCourses = false; }
    }

    protected bool OpenDialog(DialogBase dialog)
    {
        var result = dialog.ShowDialog(FindForm());
        if (result == DialogResult.Abort) SessionExpired?.Invoke();
        return result == DialogResult.OK;
    }

    protected void Toast(string message) => Notify.Toast(this, message);

    public virtual void ClearData()
    {
        fillingCourses = true;
        try
        {
            foreach (var c in Ui.Descendants(this))
            {
                if (c is DataGridView g) g.DataSource = null;
                else if (c is ComboBox cb && cb.DataSource != null) cb.DataSource = null;
            }
        }
        finally { fillingCourses = false; }
        search.Clear();
        notice.Visible = false;
        IsLoaded = false;
    }

    void Export()
    {
        int level = PanelLevel;
        if (Restriction != FlowBlock.None)
        {
            FlowGuard.Block(FindForm(), S, "EXPORT", Title, level);
            return;
        }
        if (PrimaryGrid?.DataSource is not DataView view || view.Count == 0)
        {
            Notify.Toast(this, "There is nothing to export.", ToastKind.Warning);
            return;
        }
        using var dlg = new SaveFileDialog { Filter = "CSV file (*.csv)|*.csv", FileName = $"{Title.Replace(' ', '_')}.csv" };
        if (dlg.ShowDialog(FindForm()) != DialogResult.OK) return;

        var table = view.ToTable();
        var visible = PrimaryGrid.Columns.Cast<DataGridViewColumn>().Where(c => c.Visible && c.DataPropertyName.Length > 0).OrderBy(c => c.DisplayIndex).ToList();
        var sb = new StringBuilder();
        sb.AppendLine($"# {Levels.Name(level)} - exported from SRMS by {S.Username} on {DateTime.Now:yyyy-MM-dd HH:mm}");
        sb.AppendLine(string.Join(",", visible.Select(c => Csv(c.HeaderText))));
        foreach (DataRow r in table.Rows)
            sb.AppendLine(string.Join(",", visible.Select(c => Csv(r[c.DataPropertyName] is DateTime d ? d.ToString("yyyy-MM-dd HH:mm") : Convert.ToString(r[c.DataPropertyName]) ?? ""))));
        try { File.WriteAllText(dlg.FileName, sb.ToString(), Encoding.UTF8); }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException)
        {
            Notify.Error(FindForm(), new SrmsException("Validation", $"The file could not be saved: {ex.Message}", 50050));
            return;
        }
        Notify.Toast(this, $"Exported {table.Rows.Count} row(s).");
    }

    static string Csv(string s) => s.IndexOfAny([',', '"', '\n', '\r']) >= 0 ? $"\"{s.Replace("\"", "\"\"")}\"" : s;
}
