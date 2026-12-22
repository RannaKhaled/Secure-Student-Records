using SRMS.Data;
using SRMS.Security;
using SRMS.UI;
using SRMS.UI.Panels;

namespace SRMS.Forms;

public sealed class MainForm : Form
{
    readonly AppSession s;
    readonly Panel content = new() { Dock = DockStyle.Fill, BackColor = Theme.Background };
    readonly FlowLayoutPanel nav = new() { Dock = DockStyle.Fill, FlowDirection = FlowDirection.TopDown, WrapContents = false, AutoScroll = true, Padding = new Padding(4, 8, 4, 8), BackColor = Theme.Sidebar };
    readonly Label topBar = Banner(), bottomBar = Banner();
    readonly ComboBox level = Ui.Combo(150);
    readonly Pill sessionPill = Pill.ForLevel(1);
    readonly ToolStripStatusLabel stLevel = new(), stPanel = new(), stSession = new() { Spring = true, TextAlign = ContentAlignment.MiddleRight }, stServer = new();
    readonly List<(ClassifiedPanel Panel, NavButton Button)> pages = [];
    readonly System.Windows.Forms.Timer clock = new() { Interval = 1000 };
    readonly IdleMonitor idle = new();
    ClassifiedPanel? current;
    bool changingLevel, levelBusy, ending, locked;

    public bool LoggedOut { get; private set; }

    public MainForm(AppSession session)
    {
        s = session;
        Text = "SRMS - Secure Student Records Management System";
        Icon = AppIcon.Get();
        Font = Theme.Base;
        BackColor = Theme.Background;
        StartPosition = FormStartPosition.CenterScreen;
        var area = Screen.PrimaryScreen?.WorkingArea ?? new Rectangle(0, 0, 1400, 880);
        Size = new Size(Math.Min(1400, area.Width - 24), Math.Min(880, area.Height - 24));
        MinimumSize = new Size(Math.Min(1150, area.Width), Math.Min(680, area.Height));
        if (area.Width < 1300 || area.Height < 760) WindowState = FormWindowState.Maximized;
        KeyPreview = true;

        var header = BuildHeader();
        var sidebar = BuildSidebar();
        var status = new StatusStrip { BackColor = Theme.Card, SizingGrip = false, Font = Theme.Small, Padding = new Padding(12, 2, 12, 2) };
        stServer.Text = $"Connected: {AppConfig.ServerLabel} (TLS)";
        status.Items.AddRange([stLevel, new ToolStripSeparator(), stPanel, stSession, new ToolStripSeparator(), stServer]);

        Controls.Add(content);
        Controls.Add(sidebar);
        Controls.Add(status);
        Controls.Add(header);
        Controls.Add(bottomBar);
        Controls.Add(topBar);
        topBar.Dock = DockStyle.Top;
        bottomBar.Dock = DockStyle.Bottom;

        Load += (_, _) =>
        {
            changingLevel = true;
            Ui.Fill(level, Levels.Table(s.Clearance), "Text", "Value");
            level.SelectedValue = s.Level;
            changingLevel = false;
            Application.AddMessageFilter(idle);
        };
        Shown += async (_, _) => { if (pages.Count > 0) await Open(pages[0].Panel); clock.Start(); };
        AppSession.SwitchLevel = async target =>
        {
            changingLevel = true;
            level.SelectedValue = target;
            changingLevel = false;
            await ChangeLevel();
            return s.Level == target;
        };
        FormClosed += (_, _) => AppSession.SwitchLevel = null;
        FormClosing += (_, _) => EndSession();
        clock.Tick += (_, _) => Tick();
    }

    static Label Banner() => new() { Height = 22, TextAlign = ContentAlignment.MiddleCenter, Font = Theme.Chip, AutoSize = false };

    Panel BuildHeader()
    {
        var header = new Panel { Dock = DockStyle.Top, Height = 66, BackColor = Theme.Header };
        header.Controls.Add(new Label { Text = Theme.GShield, Font = Theme.Icon(20f), ForeColor = Color.FromArgb(96, 165, 250), AutoSize = false,
                                        Size = new Size(52, 66), Location = new Point(16, 0), TextAlign = ContentAlignment.MiddleCenter });
        header.Controls.Add(new Label { Text = "SRMS", Font = new Font("Segoe UI Semibold", 15f), ForeColor = Color.White, AutoSize = true, Location = new Point(68, 9) });
        header.Controls.Add(new Label { Text = "Secure Student Records Management System", Font = Theme.Small, ForeColor = Theme.SidebarMuted, AutoSize = true, Location = new Point(71, 40) });

        var right = new FlowLayoutPanel { Dock = DockStyle.Right, AutoSize = true, FlowDirection = FlowDirection.RightToLeft, WrapContents = false,
                                          Padding = new Padding(0, 15, 16, 0), BackColor = Theme.Header };
        right.Controls.Add(new IconButton(Theme.GSignOut, "Sign out", Logout, Theme.Header, Color.White));
        right.Controls.Add(new IconButton(Theme.GLock, "Lock the screen", () => Lock("Locked by you."), Theme.Header, Color.White));
        right.Controls.Add(new IconButton(Theme.GInfo, "About SRMS", () => { using var a = new AboutDialog(); a.ShowDialog(this); }, Theme.Header, Color.White));
        right.Controls.Add(new Panel { Width = 18, Height = 30, BackColor = Theme.Header });
        level.Margin = new Padding(0, 4, 0, 0);
        level.SelectedIndexChanged += async (_, _) => await ChangeLevel();
        right.Controls.Add(level);
        right.Controls.Add(new Label { Text = "Session level", ForeColor = Theme.SidebarText, Font = Theme.Small, AutoSize = true, Margin = new Padding(0, 8, 8, 0) });
        right.Controls.Add(new Panel { Width = 18, Height = 30, BackColor = Theme.Header });
        right.Controls.Add(new Pill("CLEARANCE: " + Levels.Name(s.Clearance), Levels.Back(s.Clearance), Levels.Fore(s.Clearance)) { Margin = new Padding(6, 7, 0, 0) });
        right.Controls.Add(new Pill(s.Role.ToUpperInvariant(), Theme.SidebarHover, Color.White) { Margin = new Padding(10, 7, 0, 0) });
        right.Controls.Add(new Label { Text = s.DisplayName, ForeColor = Color.White, Font = Theme.Bold, AutoSize = true, Margin = new Padding(8, 7, 0, 0) });
        right.Controls.Add(new Avatar(s.DisplayName, 34, Theme.Accent) { Margin = new Padding(0, 0, 0, 0) });
        header.Controls.Add(right);
        return header;
    }

    Panel BuildSidebar()
    {
        var sidebar = new Panel { Dock = DockStyle.Left, Width = 250, BackColor = Theme.Sidebar };
        bool guest = s.Role == "Guest";

        Section("OVERVIEW");
        if (!guest) AddPage(new DashboardPanel(s));
        AddPage(new CoursesPanel(s));

        if (!guest)
        {
            Section("ACADEMIC");
            AddPage(new ProfilePanel(s));
            if (s.Is("Admin", "Instructor", "TA")) AddPage(new StudentsPanel(s));
            if (s.Is("Admin", "Instructor")) AddPage(new GradesPanel(s));
            if (s.Is("Student")) AddPage(new MyGradesPanel(s));
            AddPage(new AttendancePanel(s));
            AddPage(new StatisticsPanel(s));
        }
        if (s.Is("Student", "TA"))
        {
            Section("ACCOUNT");
            AddPage(new RoleRequestPanel(s));
        }
        if (s.Is("Admin", "Instructor"))
        {
            Section("RESTRICTED");
            AddPage(new DisciplinaryPanel(s));
        }
        if (s.Is("Admin"))
        {
            Section("ADMINISTRATION");
            AddPage(new AcademicPanel(s));
            AddPage(new UsersPanel(s));
            AddPage(new PendingRequestsPanel(s));
            AddPage(new AuditPanel(s));
        }

        var foot = new Label
        {
            Dock = DockStyle.Bottom, Height = 30, ForeColor = Theme.SidebarMuted, Font = Theme.Small, BackColor = Theme.Sidebar,
            Text = "  Database Security - Term Project", TextAlign = ContentAlignment.MiddleLeft,
        };
        sidebar.Controls.Add(nav);
        sidebar.Controls.Add(foot);
        return sidebar;
    }

    string section = "";

    void Section(string title)
    {
        section = System.Globalization.CultureInfo.InvariantCulture.TextInfo.ToTitleCase(title.ToLowerInvariant());
        nav.Controls.Add(new Label { Text = title, Font = Theme.Chip, ForeColor = Theme.SidebarMuted, AutoSize = true, Margin = new Padding(18, 10, 0, 4) });
    }

    void AddPage(ClassifiedPanel panel)
    {
        var button = new NavButton(panel.Glyph, panel.Title);
        panel.Breadcrumb = $"SRMS  \u203A  {section}  \u203A  {panel.Title}";
        button.Click += async (_, _) => await Open(panel);
        panel.Visible = false;
        panel.SessionExpired += OnSessionExpired;
        panel.LevelShown += () => { if (panel == current) UpdateChrome(); };
        content.Controls.Add(panel);
        nav.Controls.Add(button);
        pages.Add((panel, button));
    }

    async Task Open(ClassifiedPanel panel)
    {
        if (locked) return;
        foreach (var (p, b) in pages)
        {
            b.Active = p == panel;
            if (p != panel) p.Visible = false;
        }
        current = panel;
        panel.Visible = true;
        panel.BringToFront();
        UpdateChrome();
        if (!panel.IsLoaded) await panel.ReloadAsync();
    }

    void UpdateChrome()
    {
        int lvl = current?.PanelLevel ?? s.Level;
        foreach (var bar in new[] { topBar, bottomBar })
        {
            bar.Text = $"{Levels.Name(lvl)}   //   SRMS   //   {Levels.Name(lvl)}";
            bar.BackColor = Levels.Back(lvl);
            bar.ForeColor = Levels.Fore(lvl);
        }
        stLevel.Text = $"Session level: {Levels.Title(s.Level)}";
        stPanel.Text = current is null ? "" :
            $"{current.Title}: {Levels.Title(lvl)}" + current.Restriction switch
            {
                FlowBlock.Classified => "  -  copy/export blocked (Flow Control)",
                FlowBlock.WriteDown => "  -  copy/export blocked (No Write Down)",
                _ => "  -  copy and export allowed",
            };
        FlowGuard.SetCaptureProtection(this, FlowGuard.IsRestricted(lvl));
    }

    async Task ChangeLevel()
    {
        if (changingLevel || levelBusy) return;
        levelBusy = true;
        int before = s.Level;
        try
        {
            while (Ui.SelectedInt(level) is int target && target != s.Level)
            {
                foreach (var (p, _) in pages) p.ClearData();
                var r = await Task.Run(() => s.Call("api.usp_SetSessionLevel", ("@Level", target)));
                s.Level = Convert.ToInt32(r.Rows[0]["SessionLevel"]);
            }
        }
        catch (SrmsException ex)
        {
            Notify.Error(this, ex);
            if (ex.SessionExpired) { OnSessionExpired(); return; }
        }
        finally
        {
            changingLevel = true;
            level.SelectedValue = s.Level;
            changingLevel = false;
            levelBusy = false;
        }
        if (s.Level == before) { if (current != null) await Open(current); return; }

        FlowGuard.ClearClipboard();
        foreach (var (p, _) in pages)
        {
            p.ClearData();
            p.ApplyClassification();
        }
        Notify.Toast(this, $"Session level is now {Levels.Title(s.Level)}. Screens were cleared.", ToastKind.Info);
        if (current != null) await Open(current);
    }

    void Tick()
    {
        var left = s.LastServerCall + AppSession.ServerTimeout - DateTime.Now;
        stSession.Text = left > TimeSpan.Zero ? $"Session expires in {left:mm\\:ss} without activity" : "Session expired";
        if (left <= TimeSpan.Zero) { OnSessionExpired(); return; }
        if (!locked && idle.Idle >= TimeSpan.FromMinutes(AppConfig.IdleLockMinutes))
            Lock($"Locked after {AppConfig.IdleLockMinutes} minute{(AppConfig.IdleLockMinutes == 1 ? "" : "s")} of inactivity.");
    }

    void Lock(string reason)
    {
        if (locked || ending) return;
        locked = true;
        FlowGuard.ClearClipboard();
        foreach (var (p, _) in pages) p.ClearData();
        content.Visible = false;
        var open = Application.OpenForms.Cast<Form>().Where(f => f != this && f.Visible).ToList();
        foreach (var f in open) f.Opacity = 0;
        using var dlg = new LockDialog(s, reason);
        var result = dlg.ShowDialog(this);
        foreach (var f in open.Where(f => !f.IsDisposed)) f.Opacity = 1;
        locked = false;
        idle.Reset();
        if (result == DialogResult.OK)
        {
            content.Visible = true;
            if (current != null) _ = Open(current);
        }
        else if (result == DialogResult.Abort) OnSessionExpired();
        else Logout();
    }

    void OnSessionExpired()
    {
        if (ending) return;
        ending = true;
        clock.Stop();
        MessageBox.Show(this, "Your session has expired or was ended by an administrator. Please sign in again.",
            "SRMS", MessageBoxButtons.OK, MessageBoxIcon.Information);
        LoggedOut = true;
        BeginInvoke(Close);
    }

    void Logout()
    {
        LoggedOut = true;
        Close();
    }

    void EndSession()
    {
        ending = true;
        clock.Stop();
        Application.RemoveMessageFilter(idle);
        FlowGuard.ClearClipboard();
        try { s.Call("api.usp_Logout"); } catch (SrmsException) { }
    }

    protected override bool ProcessCmdKey(ref Message msg, Keys keyData)
    {
        if (current is { } p && p.Restriction != FlowBlock.None && FlowGuard.BlockedAction(keyData) is { } action)
        {
            FlowGuard.Block(this, s, action, p.Title, p.PanelLevel);
            return true;
        }
        return base.ProcessCmdKey(ref msg, keyData);
    }

    protected override void OnKeyUp(KeyEventArgs e)
    {
        if (e.KeyCode == Keys.PrintScreen && current is { } p && p.Restriction != FlowBlock.None)
        {
            BeginInvoke(() => FlowGuard.ClearClipboard());
            FlowGuard.Block(this, s, "SCREENSHOT", p.Title, p.PanelLevel);
        }
        base.OnKeyUp(e);
    }

    protected override void Dispose(bool disposing)
    {
        if (disposing) clock.Dispose();
        base.Dispose(disposing);
    }
}
