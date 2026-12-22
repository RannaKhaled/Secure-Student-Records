using System.Reflection;
using SRMS.Data;
using SRMS.UI;

namespace SRMS.Forms;

public sealed class AboutDialog : Form
{
    public AboutDialog()
    {
        Text = "About SRMS";
        FormBorderStyle = FormBorderStyle.FixedDialog;
        MaximizeBox = MinimizeBox = false;
        ShowInTaskbar = false;
        StartPosition = FormStartPosition.CenterParent;
        BackColor = Theme.Card;
        ClientSize = new Size(560, 522);
        Font = Theme.Base;

        var version = Assembly.GetExecutingAssembly().GetName().Version?.ToString(3) ?? "1.0.0";
        var band = new Panel { Dock = DockStyle.Top, Height = 104, BackColor = Theme.Header };
        band.Controls.Add(new Label { Text = Theme.GShield, Font = Theme.Icon(30f), ForeColor = Color.FromArgb(96, 165, 250), AutoSize = false,
                                      Size = new Size(84, 104), Location = new Point(16, 0), TextAlign = ContentAlignment.MiddleCenter });
        band.Controls.Add(new Label { Text = "SRMS", Font = Theme.Title, ForeColor = Color.White, AutoSize = true, Location = new Point(100, 22) });
        band.Controls.Add(new Label { Text = $"Secure Student Records Management System  -  version {version}", Font = Theme.Small,
                                      ForeColor = Theme.SidebarText, AutoSize = true, Location = new Point(102, 60) });

        (string, string)[] models =
        [
            ("Access control", "SQL roles with GRANT / DENY / REVOKE; every operation is a stored procedure that re-verifies the role."),
            ("Inference control", "Query-set-size control (n >= 3), restricted views, suppressed small cells."),
            ("Flow control", "Triggers block downward flow; copy, export and print of Secret data are blocked."),
            ("Multilevel security", "Bell-LaPadula: clearance, session level, No Read Up and No Write Down."),
            ("Encryption", "AES-256 at rest (EncryptByKey / DecryptByKey), salted SHA-512 passwords, TLS connection."),
            ("Role request workflow", "Students / TAs request the next role up; only an Admin can approve it, which updates Users.Role."),
        ];
        int y = 124;
        foreach (var (title, text) in models)
        {
            Controls.Add(new Label { Text = Theme.GCheck, Font = Theme.Icon(10f), ForeColor = Theme.Success, AutoSize = true, Location = new Point(28, y + 2) });
            Controls.Add(new Label { Text = title, Font = Theme.Bold, ForeColor = Theme.Text, AutoSize = true, Location = new Point(54, y) });
            Controls.Add(new Label { Text = text, Font = Theme.Small, ForeColor = Theme.Muted, AutoSize = true, MaximumSize = new Size(480, 0), Location = new Point(54, y + 20) });
            y += 52;
        }
        Controls.Add(new Label { Text = $"C# .NET {Environment.Version.Major} Windows Forms  -  SQL Server  -  {AppConfig.ServerLabel}",
                                 Font = Theme.Small, ForeColor = Theme.Muted, AutoSize = true, Location = new Point(28, y + 4) });
        var ok = Theme.Primary("Close", Close);
        ok.AutoSize = false;
        ok.Size = new Size(100, 36);
        ok.Location = new Point(560 - 128, 522 - 54);
        Controls.Add(ok);
        Controls.Add(band);
        AcceptButton = ok;
    }
}
