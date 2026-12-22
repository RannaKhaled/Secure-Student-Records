using SRMS.Data;
using SRMS.Security;

namespace SRMS.UI.Panels;

public sealed class CoursesPanel : ClassifiedPanel
{
    readonly DataGridView grid = new();

    public CoursesPanel(AppSession s)
        : base(s, "Courses",
               s.Role == "Guest" ? "Public course information." : "Courses offered this term.",
               Theme.GCourses, Levels.Confidential)
    {
        PrimaryGrid = grid;
        if (s.Is("Admin", "Instructor"))
            Actions.Controls.Add(Theme.Primary("Edit course", () => _ = RunAsync(Edit)));
        SetContent(Ui.GridCard(grid));
    }

    protected override async Task LoadDataAsync() => GridFormatter.Bind(grid, await CallAsync("api.usp_Course_List"));

    async Task Edit()
    {
        if (Ui.SelectedRow(grid) is not { } r) { Notify.Toast(this, "Select a course first.", ToastKind.Warning); return; }
        var description = Ui.Txt(420, multiline: true);
        var publicInfo = Ui.Txt(420, multiline: true);
        description.Text = Convert.ToString(r["Description"]);
        publicInfo.Text = Convert.ToString(r["PublicInfo"]);
        int courseId = Convert.ToInt32(r["CourseID"]);

        using var dlg = new DialogBase($"Edit {r["CourseName"]}",
            "Course details are Unclassified - save from an Unclassified session.",
            Levels.Unclassified);
        dlg.Add("Description", description);
        dlg.Add("Public information", publicInfo, hint: "Shown to guests.");
        dlg.Submit = () => Later("api.usp_Course_UpdateInfo", ("@CourseID", courseId), ("@Description", description.Text.Trim()), ("@PublicInfo", publicInfo.Text.Trim()));
        if (!OpenDialog(dlg)) return;
        Toast("Course information saved.");
        await ReloadAsync();
    }
}
