using System.Data;
using SRMS.Data;
using SRMS.Security;

namespace SRMS.UI.Panels;

public sealed class DashboardPanel : ClassifiedPanel
{
    readonly Panel body = new() { AutoScroll = true, BackColor = Color.Transparent };

    public DashboardPanel(AppSession s)
        : base(s, "Dashboard", $"Welcome back, {s.DisplayName}.",
               Theme.GHome, Levels.TopSecret, searchable: false, exportable: false, actionsInHeader: true)
    {
        body.Resize += (_, _) => Arrange();
        SetContent(body);
    }

    Card? context, perms;
    Label? contextText;
    readonly List<KpiCard> kpiCards = [];

    protected override async Task LoadDataAsync()
    {
        var kpis = await CallAsync("api.usp_Dashboard");
        body.SuspendLayout();
        body.Controls.Clear();
        kpiCards.Clear();
        context = ContextCard();
        body.Controls.Add(context);
        foreach (DataRow r in kpis.Rows)
        {
            var card = new KpiCard((string)r["Title"], r["Value"] as string, (string)r["Note"], Convert.ToInt32(r["Level"]), S.Level);
            kpiCards.Add(card);
            body.Controls.Add(card);
        }
        perms = PermissionsCard();
        body.Controls.Add(perms);
        Arrange();
        body.ResumeLayout();
    }

    void Arrange()
    {
        if (context is null || perms is null) return;
        const int gap = 16;
        int width = Math.Max(700, body.ClientSize.Width - SystemInformation.VerticalScrollBarWidth - 4);
        int cardW = (width - 2 * gap) / 3;
        context.SetBounds(0, -body.VerticalScroll.Value, width, context.Height);
        if (contextText != null) contextText.MaximumSize = new Size(width - 130, 0);
        int y = context.Bottom + gap;
        for (int i = 0; i < kpiCards.Count; i++)
            kpiCards[i].SetBounds(i % 3 * (cardW + gap), y + i / 3 * (kpiCards[i].Height + gap), cardW, kpiCards[i].Height);
        if (kpiCards.Count > 0) y = kpiCards[^1].Bottom + gap;
        perms.SetBounds(0, y, width, perms.Height);
    }
    public override void ClearData()
    {
        body.Controls.Clear();
        base.ClearData();
    }

    Card ContextCard()
    {
        var card = new Card { Size = new Size(812, 118), Margin = new Padding(0, 0, 0, 16) };
        var avatar = new Avatar(S.DisplayName, 64, Theme.Accent) { Location = new Point(22, 26) };
        var name = new Label { Text = S.DisplayName, Font = Theme.H2, ForeColor = Theme.Text, AutoSize = true, Location = new Point(104, 16) };
        var chips = Ui.Flow(
            new Pill(S.Role.ToUpperInvariant(), Theme.Header, Color.White),
            new Pill("CLEARANCE: " + Levels.Name(S.Clearance), Levels.Back(S.Clearance), Levels.Fore(S.Clearance)),
            new Pill("SESSION: " + Levels.Name(S.Level), Levels.Back(S.Level), Levels.Fore(S.Level)));
        chips.Location = new Point(98, 44);
        var text = contextText = new Label
        {
            AutoSize = true, MaximumSize = new Size(690, 0), ForeColor = Theme.Muted, Font = Theme.Small, Location = new Point(104, 76),
            Text = S.Level == S.Clearance
                ? $"Working at {Levels.Title(S.Level)}. Lower the session level to edit lower-level data."
                : $"Working below your clearance - data above {Levels.Title(S.Level)} is hidden.",
        };
        card.Controls.AddRange([avatar, name, chips, text]);
        return card;
    }

    Card PermissionsCard()
    {
        string[] lines = S.Role switch
        {
            "Admin" => ["Manage user accounts, roles and clearances", "Approve or deny role upgrade requests", "View and edit grades and attendance", "Read Top Secret disciplinary records and the audit log", "View and edit your own profile"],
            "Instructor" => ["Enter, view and publish grades of your courses", "View and record attendance of your courses", "View students registered in your courses", "View and edit your own profile"],
            "TA" => ["Manage attendance of the courses you assist", "View students of your courses (restricted view)", "No access to grades", "View and edit your own profile", "Request a role upgrade (TA → Instructor)"],
            _ => ["View your own profile", "View your own attendance", "View your published grades", "Course statistics (groups of 3 or more only)", "Request a role upgrade (Student → TA)"],
        };
        var card = new Card { Size = new Size(812, 58 + lines.Length * 24), Margin = new Padding(0, 0, 0, 16) };
        card.Controls.Add(new Label { Text = "Your permissions", Font = Theme.Bold, ForeColor = Theme.Text, AutoSize = true, Location = new Point(22, 16) });
        for (int i = 0; i < lines.Length; i++)
        {
            card.Controls.Add(new Label { Text = Theme.GCheck, Font = Theme.Icon(9f), ForeColor = Theme.Success, AutoSize = true, Location = new Point(24, 46 + i * 24) });
            card.Controls.Add(new Label { Text = lines[i], Font = Theme.Base, ForeColor = Theme.Text, AutoSize = true, Location = new Point(48, 43 + i * 24) });
        }
        return card;
    }
}
