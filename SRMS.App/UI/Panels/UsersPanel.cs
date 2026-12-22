using System.Data;
using SRMS.Data;
using SRMS.Security;

namespace SRMS.UI.Panels;

public sealed class UsersPanel : ClassifiedPanel
{
    static readonly string[] Roles = ["Admin", "Instructor", "TA", "Student", "Guest"];
    const string ClearanceHint = "Allowed: Admin = Top Secret, Instructor = Secret, TA = Confidential or Secret, Student = Confidential, Guest = Unclassified.";

    readonly DataGridView grid = new();

    public UsersPanel(AppSession s)
        : base(s, "User Management",
               "Accounts, roles and clearances.",
               Theme.GUsers, Levels.TopSecret)
    {
        PrimaryGrid = grid;
        Actions.Controls.Add(Theme.Secondary("New profile", () => _ = RunAsync(NewProfile)));
        Actions.Controls.Add(Theme.Secondary("Reset password", () => _ = RunAsync(ResetPassword)));
        Actions.Controls.Add(Theme.Secondary("Edit account", () => _ = RunAsync(EditAccount)));
        Actions.Controls.Add(Theme.Primary("New account", () => _ = RunAsync(NewAccount)));
        grid.CellDoubleClick += (_, e) => { if (e.RowIndex >= 0) _ = RunAsync(EditAccount); };
        SetContent(Ui.GridCard(grid));
    }

    protected override async Task LoadDataAsync() => GridFormatter.Bind(grid, await CallAsync("api.usp_Admin_ListUsers"));

    static ComboBox RoleBox(string? selected = null)
    {
        var c = Ui.Combo(220);
        c.Items.AddRange(Roles);
        c.SelectedItem = selected ?? "Student";
        return c;
    }

    static ComboBox ClearanceBox(int selected)
    {
        var c = Ui.Combo(220);
        Ui.Fill(c, Levels.Table(), "Text", "Value");
        c.SelectedValue = selected;
        return c;
    }

    static int DefaultClearance(string role) => role switch { "Admin" => 4, "Instructor" => 3, "Guest" => 1, _ => 2 };

    async Task NewAccount()
    {
        var profiles = await CallAsync("api.usp_Admin_UnlinkedProfiles");
        var username = Ui.Txt(220);
        var password = Ui.Txt(220, password: true);
        var role = RoleBox();
        var clearance = ClearanceBox(2);
        var profile = Ui.Combo(320);

        void FillProfiles()
        {
            var r = (string)role.SelectedItem!;
            clearance.SelectedValue = DefaultClearance(r);
            var t = new DataTable();
            t.Columns.Add("Key");
            t.Columns.Add("Display");
            if (r == "Guest") t.Rows.Add("", "(guests have no profile)");
            foreach (DataRow p in profiles.Rows)
                if ((string)p["ProfileType"] == r) t.Rows.Add($"{p["ProfileType"]}:{p["ProfileID"]}", p["FullName"]);
            Ui.Fill(profile, t, "Display", "Key");
        }
        role.SelectedIndexChanged += (_, _) => FillProfiles();

        using var dlg = new DialogBase("New login account",
            "Pick the person this account belongs to.", Levels.TopSecret, "Create account");
        dlg.Add("Username", username, isRequired: true, hint: "3-50 characters: letters, digits, dot, dash, underscore.");
        dlg.Add("Password", password, isRequired: true, hint: "8+ characters with upper case, lower case, digit and symbol.");
        dlg.Add("Role", role, isRequired: true);
        dlg.Add("Clearance", clearance, isRequired: true, hint: ClearanceHint);
        dlg.Add("Profile", profile, hint: "Only profiles of the selected role without an account are listed.");
        dlg.Shown += (_, _) => FillProfiles();
        dlg.Check = () => (string)role.SelectedItem! != "Guest" && profile.Items.Count == 0 ? "There is no free profile of this type. Create one with \"New profile\"." : null;
        dlg.Submit = () =>
        {
            string? type = null; int? id = null;
            if (Ui.SelectedString(profile) is { Length: > 0 } key) { var parts = key.Split(':'); type = parts[0]; id = int.Parse(parts[1]); }
            return Later("api.usp_Admin_CreateUser", ("@Username", username.Text.Trim()), ("@Password", password.Text),
                   ("@Role", role.SelectedItem as string), ("@Clearance", Ui.SelectedInt(clearance)),
                   ("@ProfileType", type), ("@ProfileID", id));
        };
        if (!OpenDialog(dlg)) return;
        Toast($"Account '{username.Text.Trim()}' created.");
        await ReloadAsync();
    }

    async Task EditAccount()
    {
        if (Ui.SelectedRow(grid) is not { } r) { Notify.Toast(this, "Select an account first.", ToastKind.Warning); return; }
        int userId = Convert.ToInt32(r["UserID"]);
        var role = RoleBox((string)r["Role"]);
        var clearance = ClearanceBox(Convert.ToInt32(r["ClearanceLevel"]));
        var active = new CheckBox { Text = "Account is active", Checked = (string)r["IsActive"] == "Active", AutoSize = true, Margin = new Padding(0, 6, 0, 0) };
        var unlock = new CheckBox { Text = "Unlock (reset failed logins)", Checked = (string)r["IsLocked"] == "Locked", AutoSize = true, Margin = new Padding(0, 6, 0, 0) };

        using var dlg = new DialogBase($"Edit account: {r["Username"]}", $"{r["FullName"]} ({r["ProfileType"]}). Changing the role moves the account to a profile of the new role and ends its open sessions.", Levels.TopSecret);
        dlg.Add("Role", role, isRequired: true);
        dlg.Add("Clearance", clearance, isRequired: true, hint: ClearanceHint);
        dlg.Add("Status", active);
        dlg.Add("Lock-out", unlock);
        role.SelectedIndexChanged += (_, _) => clearance.SelectedValue = DefaultClearance((string)role.SelectedItem!);
        dlg.Submit = () => Later("api.usp_Admin_UpdateUser", ("@UserID", userId), ("@Role", role.SelectedItem as string),
                                  ("@Clearance", Ui.SelectedInt(clearance)), ("@IsActive", active.Checked), ("@Unlock", unlock.Checked));
        if (!OpenDialog(dlg)) return;
        Toast("Account updated.");
        await ReloadAsync();
    }

    async Task ResetPassword()
    {
        if (Ui.SelectedRow(grid) is not { } r) { Notify.Toast(this, "Select an account first.", ToastKind.Warning); return; }
        int userId = Convert.ToInt32(r["UserID"]);
        var pwd = Ui.Txt(220, password: true);
        using var dlg = new DialogBase($"Reset password: {r["Username"]}", "The user's open sessions are ended.", Levels.TopSecret, "Reset password");
        dlg.Add("New password", pwd, isRequired: true, hint: "8+ characters with upper case, lower case, digit and symbol.");
        dlg.Submit = () => Later("api.usp_Admin_ResetPassword", ("@UserID", userId), ("@NewPassword", pwd.Text));
        if (OpenDialog(dlg)) Toast("Password reset.");
        await Task.CompletedTask;
    }

    async Task NewProfile()
    {
        var type = Ui.Combo(220);
        type.Items.AddRange(["Student", "Instructor", "TA", "Admin"]);
        type.SelectedIndex = 0;
        var name = Ui.Txt(300);
        var email = Ui.Txt(300);
        var phone = Ui.Txt(180);
        var studentNo = Ui.Txt(180);
        var dob = Ui.Date();
        dob.MaxDate = DateTime.Today.AddYears(-15);
        dob.Value = DateTime.Today.AddYears(-20);
        var dept = Ui.Txt(300);
        type.SelectedIndexChanged += (_, _) => studentNo.Enabled = dob.Enabled = dept.Enabled = (string)type.SelectedItem! == "Student";

        using var dlg = new DialogBase("New profile",
            "Profiles are Confidential - save from a Confidential session.",
            Levels.Confidential, "Create profile");
        dlg.Add("Type", type, isRequired: true);
        dlg.Add("Full name", name, isRequired: true);
        dlg.Add("E-mail", email, isRequired: true);
        dlg.Add("Phone", phone);
        dlg.Add("Student number", studentNo, hint: "Students only.");
        dlg.Add("Date of birth", dob);
        dlg.Add("Department", dept);
        dlg.Check = () => (string)type.SelectedItem! == "Student" && (studentNo.Text.Trim().Length == 0 || dept.Text.Trim().Length == 0)
            ? "Students need a student number and a department." : null;
        dlg.Submit = () =>
        {
            bool student = (string?)type.SelectedItem == "Student";
            return Later("api.usp_Admin_CreateProfile",
                ("@ProfileType", type.SelectedItem as string), ("@FullName", name.Text.Trim()), ("@Email", email.Text.Trim()),
                ("@Phone", string.IsNullOrWhiteSpace(phone.Text) ? null : phone.Text.Trim()),
                ("@DOB", student ? dob.Value.Date : null), ("@Department", student ? dept.Text.Trim() : null),
                ("@StudentNo", student ? studentNo.Text.Trim() : null));
        };
        if (OpenDialog(dlg)) Toast("Profile created. You can now create a login account for it.");
        await Task.CompletedTask;
    }
}
