using SRMS.Data;
using SRMS.Security;

namespace SRMS.UI.Panels;

public sealed class DisciplinaryPanel : ClassifiedPanel
{
    readonly DataGridView grid = new();

    public DisciplinaryPanel(AppSession s)
        : base(s, "Disciplinary Records",
               "Disciplinary cases. Top Secret.",
               Theme.GShield, Levels.TopSecret)
    {
        PrimaryGrid = grid;
        if (s.Is("Admin"))
            Actions.Controls.Add(Theme.Primary("Add record", () => _ = RunAsync(Add)));
        SetContent(Ui.GridCard(grid));
    }

    protected override async Task LoadDataAsync() => GridFormatter.Bind(grid, await CallAsync("api.usp_Disciplinary_List"));

    async Task Add()
    {
        var student = Ui.Combo(300);
        Ui.Fill(student, await CallAsync("api.usp_Students_List"), "FullName", "StudentID");
        var date = Ui.Date();
        date.MaxDate = DateTime.Today;
        var description = Ui.Txt(420, multiline: true);

        using var dlg = new DialogBase("Add disciplinary record", "Saved as a Top Secret record.", Levels.TopSecret, "Add record");
        dlg.Add("Student", student, isRequired: true);
        dlg.Add("Incident date", date);
        dlg.Add("Description", description, isRequired: true);
        dlg.Submit = () => Later("api.usp_Disciplinary_Add", ("@StudentID", Ui.SelectedInt(student)),
                                  ("@IncidentDate", date.Value.Date), ("@Description", description.Text.Trim()));
        if (!OpenDialog(dlg)) return;
        Toast("Disciplinary record added.");
        await ReloadAsync();
    }
}
