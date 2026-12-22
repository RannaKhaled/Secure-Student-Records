using System.Data;
using SRMS.Data;
using SRMS.Security;

namespace SRMS.UI.Panels;

public sealed class ProfilePanel : ClassifiedPanel
{
    readonly Card card = new() { Dock = DockStyle.Top, Height = 360 };
    DataRow? profile;

    public ProfilePanel(AppSession s)
        : base(s, "My Profile", "Your personal details.",
               Theme.GProfile, Levels.Confidential, searchable: false, exportable: false, actionsInHeader: true)
    {
        if (s.Is("Admin", "Instructor", "TA"))
            Actions.Controls.Add(Theme.Primary("Edit profile", () => _ = RunAsync(EditProfile)));
        Actions.Controls.Add(Theme.Secondary("Change password", () => _ = RunAsync(ChangePassword)));
        var host = new Panel { BackColor = Color.Transparent, AutoScroll = true };
        host.Controls.Add(card);
        SetContent(host);
    }

    protected override async Task LoadDataAsync()
    {
        var t = await CallAsync("api.usp_MyProfile_Get");
        profile = t.Rows.Count > 0 ? t.Rows[0] : null;
        card.Controls.Clear();

        card.Controls.Add(new Avatar(S.DisplayName, 84, Theme.Accent) { Location = new Point(28, 28) });
        card.Controls.Add(new Label { Text = S.DisplayName, Font = Theme.Title, ForeColor = Theme.Text, AutoSize = true, Location = new Point(132, 30) });
        var chips = Ui.Flow(new Pill(S.Role.ToUpperInvariant(), Theme.Header, Color.White),
                            new Pill("CLEARANCE: " + Levels.Name(S.Clearance), Levels.Back(S.Clearance), Levels.Fore(S.Clearance)));
        chips.Location = new Point(126, 74);
        card.Controls.Add(chips);

        var fields = new List<(string, string)> { ("Username", S.Username), ("Role", S.Role), ("Clearance", Levels.Title(S.Clearance)), ("Session level", Levels.Title(S.Level)) };
        if (profile != null)
            foreach (DataColumn c in profile.Table.Columns)
            {
                if (c.ColumnName is "FullName") continue;
                string label = c.ColumnName switch
                {
                    "ProfileType" => "Profile type", "StudentNo" => "Student number", "DOB" => "Date of birth", "Email" => "E-mail", _ => c.ColumnName,
                };
                string value = profile[c] is DateTime d ? d.ToString("dd MMM yyyy") : Convert.ToString(profile[c]) ?? "";
                fields.Add((label, value.Length == 0 ? "-" : value));
            }

        int y = 136;
        for (int i = 0; i < fields.Count; i++)
        {
            int col = i % 2, row = i / 2;
            var (label, value) = fields[i];
            card.Controls.Add(new Label { Text = label.ToUpperInvariant(), Font = Theme.Chip, ForeColor = Theme.Muted, AutoSize = true, Location = new Point(32 + col * 380, y + row * 52) });
            card.Controls.Add(new Label { Text = value, Font = Theme.Base, ForeColor = Theme.Text, AutoSize = true, Location = new Point(32 + col * 380, y + 18 + row * 52) });
        }
        card.Height = y + (fields.Count + 1) / 2 * 52 + 20;
    }

    public override void ClearData()
    {
        card.Controls.Clear();
        profile = null;
        base.ClearData();
    }

    async Task EditProfile()
    {
        var email = Ui.Txt();
        var phone = Ui.Txt(180);
        email.Text = profile is null ? "" : Convert.ToString(profile["Email"]);
        phone.Text = profile is null ? "" : Convert.ToString(profile["Phone"]);
        using var dlg = new DialogBase("Edit my profile",
            "Profiles are Confidential - save from a Confidential session.",
            Levels.Confidential);
        dlg.Add("E-mail", email, isRequired: true);
        dlg.Add("Phone", phone, hint: "Digits, spaces, + and - only.");
        dlg.Submit = () => Later("api.usp_MyProfile_Update", ("@Email", email.Text.Trim()),
                                  ("@Phone", string.IsNullOrWhiteSpace(phone.Text) ? null : phone.Text.Trim()));
        if (!OpenDialog(dlg)) return;
        Toast("Profile saved.");
        await ReloadAsync();
    }

    Task ChangePassword()
    {
        var oldPwd = Ui.Txt(220, password: true);
        var newPwd = Ui.Txt(220, password: true);
        var newPwd2 = Ui.Txt(220, password: true);
        using var dlg = new DialogBase("Change password",
            "Choose a password you don't use anywhere else.", okText: "Change password");
        dlg.Add("Current password", oldPwd, isRequired: true);
        dlg.Add("New password", newPwd, isRequired: true, hint: "8+ characters with upper case, lower case, digit and symbol.");
        dlg.Add("Repeat new password", newPwd2, isRequired: true);
        dlg.Check = () => newPwd.Text != newPwd2.Text ? "The new passwords do not match." : null;
        dlg.Submit = () => Later("api.usp_ChangeMyPassword", ("@OldPassword", oldPwd.Text), ("@NewPassword", newPwd.Text));
        if (OpenDialog(dlg)) Toast("Password changed.");
        return Task.CompletedTask;
    }
}
