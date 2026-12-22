using SRMS.Data;
using SRMS.Security;

namespace SRMS.UI.Panels;

public sealed class RoleRequestPanel : ClassifiedPanel
{
    readonly DataGridView grid = new();

    public RoleRequestPanel(AppSession s)
        : base(s, "Request Role Upgrade",
               "Ask the administrator for a higher role. Your role does not change until an Admin approves the request.",
               Theme.GRequest, Levels.Confidential)
    {
        PrimaryGrid = grid;
        Actions.Controls.Add(Theme.Primary("Request role upgrade", () => _ = RunAsync(NewRequest)));
        SetContent(Ui.GridCard(grid));
    }

    protected override async Task LoadDataAsync() =>
        GridFormatter.Bind(grid, await CallAsync("api.usp_RoleRequest_Mine"));

    async Task NewRequest()
    {
        var targets = await CallAsync("api.usp_RoleRequest_Targets");
        if (targets.Rows.Count == 0)
        {
            Notify.Toast(this, "There is no higher role you can request.", ToastKind.Warning);
            return;
        }

        var current = new Label { Text = S.Role, AutoSize = true, Font = Theme.Bold, ForeColor = Theme.Text, Margin = new Padding(0, 9, 0, 0) };
        var role = Ui.Combo(220);
        Ui.Fill(role, targets, "Role", "Role");
        var reason = Ui.Txt(420, multiline: true);
        reason.MaxLength = 500;
        var comments = Ui.Txt(420, multiline: true);
        comments.MaxLength = 500;

        using var dlg = new DialogBase("Request role upgrade",
            "Your request is sent to the administrator with status Pending. Nothing changes until an Admin approves it.",
            Levels.Confidential, "Submit request");
        dlg.Add("Current role", current);
        dlg.Add("Requested role", role, isRequired: true, hint: "Only the next role up can be requested (Student → TA, TA → Instructor).");
        dlg.Add("Reason", reason, isRequired: true, hint: "Why do you need this role? At least 10 characters.");
        dlg.Add("Comments", comments, hint: "Optional.");
        dlg.Check = () => reason.Text.Trim().Length < 10 ? "Please give a reason of at least 10 characters." : null;
        dlg.Submit = () => Later("api.usp_RoleRequest_Submit",
            ("@RequestedRole", Ui.SelectedString(role)),
            ("@Reason", reason.Text.Trim()),
            ("@Comments", string.IsNullOrWhiteSpace(comments.Text) ? null : comments.Text.Trim()));
        if (!OpenDialog(dlg)) return;
        Toast("Request submitted. Status: Pending.");
        await ReloadAsync();
    }
}
