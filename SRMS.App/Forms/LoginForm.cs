using SRMS.Data;
using SRMS.UI;

namespace SRMS.Forms;

public sealed class LoginForm : Form
{
    readonly TextBox username = new() { Font = new Font("Segoe UI", 11.5f), BorderStyle = BorderStyle.FixedSingle, Width = 372 };
    readonly TextBox password = new() { Font = new Font("Segoe UI", 11.5f), BorderStyle = BorderStyle.FixedSingle, Width = 330, UseSystemPasswordChar = true };
    readonly Label caps = new() { AutoSize = true, ForeColor = Theme.Warning, Font = Theme.Small, Visible = false, Text = "Caps Lock is on" };
    readonly Label error = new() { AutoSize = false, Size = new Size(372, 40), ForeColor = Theme.Danger, Font = Theme.Bold, AutoEllipsis = true };
    readonly Button signIn;

    public AppSession? Session { get; private set; }

    public LoginForm()
    {
        Text = "SRMS - Sign in";
        FormBorderStyle = FormBorderStyle.FixedSingle;
        MaximizeBox = false;
        StartPosition = FormStartPosition.CenterScreen;
        ClientSize = new Size(900, 540);
        BackColor = Theme.Card;
        Font = Theme.Base;
        Icon = AppIcon.Get();

        var brand = new Panel { Dock = DockStyle.Left, Width = 390, BackColor = Theme.Header };
        brand.Controls.Add(new Label { Text = Theme.GShield, Font = Theme.Icon(40f), ForeColor = Color.FromArgb(96, 165, 250), AutoSize = true, Location = new Point(40, 160) });
        brand.Controls.Add(new Label { Text = "SRMS", Font = new Font("Segoe UI Semibold", 28f), ForeColor = Color.White, AutoSize = true, Location = new Point(36, 230) });
        brand.Controls.Add(new Label { Text = "Secure Student Records\nManagement System", Font = Theme.H2, ForeColor = Theme.SidebarText, AutoSize = true, Location = new Point(40, 286) });

        var form = new Panel { Dock = DockStyle.Fill, BackColor = Theme.Card };
        int x = 64;
        form.Controls.Add(new Label { Text = "Sign in", Font = new Font("Segoe UI Semibold", 22f), ForeColor = Theme.Text, AutoSize = true, Location = new Point(x - 3, 70) });
        form.Controls.Add(new Label { Text = "Sign in with your university account.", Font = Theme.Base,
                                      ForeColor = Theme.Muted, AutoSize = true, MaximumSize = new Size(400, 0), Location = new Point(x, 118) });
        form.Controls.Add(new Label { Text = "Username", Font = Theme.Bold, ForeColor = Theme.Text, AutoSize = true, Location = new Point(x, 176) });
        username.Location = new Point(x, 200);
        form.Controls.Add(username);
        form.Controls.Add(new Label { Text = "Password", Font = Theme.Bold, ForeColor = Theme.Text, AutoSize = true, Location = new Point(x, 252) });
        password.Location = new Point(x, 276);
        form.Controls.Add(password);
        var eye = new IconButton(Theme.GEye, "Show / hide password", () => { password.UseSystemPasswordChar = !password.UseSystemPasswordChar; password.Focus(); },
                                 Theme.Card, Theme.Muted) { Location = new Point(x + 334, 275), Size = new Size(38, password.Height + 2) };
        eye.FlatAppearance.MouseOverBackColor = Theme.Background;
        form.Controls.Add(eye);
        caps.Location = new Point(x, 314);
        form.Controls.Add(caps);
        error.Location = new Point(x, 338);
        form.Controls.Add(error);

        signIn = Theme.Primary("Sign in", async () => await DoLogin());
        signIn.AutoSize = false;
        signIn.Size = new Size(372, 44);
        signIn.Location = new Point(x, 384);
        signIn.Font = new Font("Segoe UI Semibold", 11f);
        form.Controls.Add(signIn);
        form.Controls.Add(new Label
        {
            Text = "After 5 wrong passwords the account is locked for 5 minutes.",
            Font = Theme.Small, ForeColor = Theme.Muted, AutoSize = true, MaximumSize = new Size(380, 0), Location = new Point(x, 446),
        });

        var settings = new LinkLabel
        {
            Text = "Database connection settings", AutoSize = true, Font = Theme.Small, Location = new Point(x, 500),
            LinkColor = Theme.Accent, ActiveLinkColor = Theme.AccentDark, LinkBehavior = LinkBehavior.HoverUnderline,
        };
        settings.LinkClicked += (_, _) => EditConnection();
        form.Controls.Add(settings);

        Controls.Add(form);
        Controls.Add(brand);
        AcceptButton = signIn;

        password.KeyUp += (_, _) => UpdateCaps();
        password.Enter += (_, _) => UpdateCaps();
        password.Leave += (_, _) => caps.Visible = false;
        Shown += (_, _) => username.Focus();
    }

    void EditConnection()
    {
        var current = new Microsoft.Data.SqlClient.SqlConnectionStringBuilder(AppConfig.ConnectionString);
        var server = Ui.Txt(280);
        var database = Ui.Txt(280);
        server.Text = current.DataSource;
        database.Text = current.InitialCatalog;
        using var dlg = new DialogBase("Database connection",
            "The SQL Server that holds the SRMS database.", okText: "Test and save");
        dlg.Add("Server", server, isRequired: true, hint: @"For example .\SQLEXPRESS, localhost or MYPC\SQLEXPRESS");
        dlg.Add("Database", database, isRequired: true);
        dlg.Submit = () =>
        {
            string host = server.Text.Trim(), db = database.Text.Trim();
            return () => { AppConfig.TestConnection(host, db); AppConfig.SaveConnection(host, db); };
        };
        if (dlg.ShowDialog(this) != DialogResult.OK) return;
        error.ForeColor = Theme.Success;
        error.Text = $"Connected to {server.Text.Trim()} / {database.Text.Trim()}.";
    }

    void UpdateCaps() => caps.Visible = IsKeyLocked(Keys.CapsLock);

    async Task DoLogin()
    {
        error.ForeColor = Theme.Danger;
        error.Text = "";
        if (username.Text.Trim().Length == 0 || password.Text.Length == 0)
        {
            error.Text = "Enter your username and password.";
            return;
        }
        signIn.Enabled = false;
        signIn.Text = "Signing in...";
        UseWaitCursor = true;
        string u = username.Text, p = password.Text;
        try
        {
            Session = await Task.Run(() => AppSession.Login(u, p));
            DialogResult = DialogResult.OK;
        }
        catch (SrmsException ex)
        {
            error.Text = ex.Message;
            password.Clear();
            password.Focus();
        }
        finally
        {
            UseWaitCursor = false;
            if (!IsDisposed) { signIn.Enabled = true; signIn.Text = "Sign in"; }
        }
    }
}
