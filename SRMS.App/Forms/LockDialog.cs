using SRMS.Data;
using SRMS.UI;

namespace SRMS.Forms;

public sealed class LockDialog : Form
{
    readonly AppSession s;
    readonly TextBox password = Ui.Txt(300, password: true);
    readonly Label error = new() { AutoSize = true, ForeColor = Theme.Danger, Font = Theme.Bold, Location = new Point(40, 252) };
    readonly Button unlock;

    public LockDialog(AppSession session, string reason)
    {
        s = session;
        Text = "SRMS - Session locked";
        FormBorderStyle = FormBorderStyle.FixedDialog;
        ControlBox = false;
        ShowInTaskbar = false;
        StartPosition = FormStartPosition.CenterParent;
        BackColor = Theme.Card;
        ClientSize = new Size(440, 360);
        Font = Theme.Base;

        var band = new Panel { Dock = DockStyle.Top, Height = 110, BackColor = Theme.Header };
        band.Controls.Add(new Label { Text = Theme.GLock, Font = Theme.Icon(26f), ForeColor = Color.FromArgb(96, 165, 250), AutoSize = false,
                                      Size = new Size(80, 110), Location = new Point(20, 0), TextAlign = ContentAlignment.MiddleCenter });
        band.Controls.Add(new Label { Text = "Session locked", Font = Theme.Title, ForeColor = Color.White, AutoSize = true, Location = new Point(104, 26) });
        band.Controls.Add(new Label { Text = reason, Font = Theme.Small, ForeColor = Theme.SidebarText, AutoSize = true, Location = new Point(106, 64) });

        Controls.Add(new Label { Text = $"{s.DisplayName}  ({s.Username})", Font = Theme.Bold, ForeColor = Theme.Text, AutoSize = true, Location = new Point(40, 130) });
        Controls.Add(new Label { Text = "Classified data was cleared from the screen. Enter your password to continue.",
                                 Font = Theme.Small, ForeColor = Theme.Muted, AutoSize = true, MaximumSize = new Size(370, 0), Location = new Point(40, 154) });
        Controls.Add(new Label { Text = "Password", Font = Theme.Bold, ForeColor = Theme.Text, AutoSize = true, Location = new Point(40, 196) });
        password.Location = new Point(40, 218);
        password.Width = 360;
        Controls.Add(password);
        Controls.Add(error);

        unlock = Theme.Primary("Unlock", async () => await Unlock());
        unlock.AutoSize = false;
        unlock.Size = new Size(120, 38);
        unlock.Location = new Point(280, 296);
        var signOut = Theme.Secondary("Sign out", () => { DialogResult = DialogResult.No; });
        signOut.AutoSize = false;
        signOut.Size = new Size(110, 38);
        signOut.Location = new Point(160, 296);
        Controls.AddRange([unlock, signOut, band]);
        AcceptButton = unlock;
        Shown += (_, _) => password.Focus();
    }

    async Task Unlock()
    {
        error.Text = "";
        if (password.Text.Length == 0) { error.Text = "Enter your password."; return; }
        unlock.Enabled = false;
        string pwd = password.Text;
        try
        {
            await Task.Run(() => s.Call("api.usp_Session_Unlock", ("@Password", pwd)));
            DialogResult = DialogResult.OK;
        }
        catch (SrmsException ex) when (ex.SessionExpired)
        {
            DialogResult = DialogResult.Abort;
        }
        catch (SrmsException ex)
        {
            error.Text = ex.Message;
            password.Clear();
            password.Focus();
        }
        finally
        {
            if (!IsDisposed) unlock.Enabled = true;
        }
    }
}
