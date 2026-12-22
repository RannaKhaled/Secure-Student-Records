using SRMS.Data;
using SRMS.Security;

namespace SRMS.UI.Panels;

public sealed class MyGradesPanel : ClassifiedPanel
{
    readonly DataGridView grid = new();

    public MyGradesPanel(AppSession s)
        : base(s, "My Grades",
               "Grades released by your instructors.",
               Theme.GGrades, Levels.Confidential)
    {
        PrimaryGrid = grid;
        SetContent(Ui.GridCard(grid));
    }

    protected override async Task LoadDataAsync() => GridFormatter.Bind(grid, await CallAsync("api.usp_MyGrades"));
}
