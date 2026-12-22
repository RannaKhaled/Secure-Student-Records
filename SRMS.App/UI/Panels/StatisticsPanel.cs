using SRMS.Data;
using SRMS.Security;

namespace SRMS.UI.Panels;

public sealed class StatisticsPanel : ClassifiedPanel
{
    readonly DataGridView grid = new();
    readonly ComboBox course;
    readonly Label result = new() { AutoSize = true, Font = Theme.Bold, ForeColor = Theme.Text, Margin = new Padding(0, 0, 0, 8) };

    public StatisticsPanel(AppSession s)
        : base(s, "Statistics",
               "Course and department figures. Groups with fewer than 3 students are hidden.",
               Theme.GStats, Levels.Secret, searchable: false)
    {
        PrimaryGrid = grid;
        course = AddCourseFilter(() => { grid.DataSource = null; result.Text = "Choose a statistic."; return Task.CompletedTask; });
        if (s.Is("Admin", "Instructor", "TA"))
            Actions.Controls.Add(Theme.Secondary("By department", () => _ = RunAsync(() => Show("api.usp_Stats_Department", false, "Attendance by department"))));
        if (s.Is("Admin", "Instructor", "TA"))
            Actions.Controls.Add(Theme.Secondary("Course attendance", () => _ = RunAsync(() => Show("api.usp_Stats_Attendance", true, "Course attendance"))));
        if (s.Is("Admin", "Instructor", "Student"))
            Actions.Controls.Add(Theme.Primary("Course grades", () => _ = RunAsync(() => Show("api.usp_Stats_CourseGrades", true, "Course grade statistics"))));

        var info = new Card { Height = 76, Padding = new Padding(20, 14, 20, 10) };
        info.Controls.Add(new Label
        {
            Dock = DockStyle.Fill, Font = Theme.Small, ForeColor = Theme.Muted,
            Text = "With fewer than 3 students, an average would give away individual grades, so those results are not shown.",
        });
        info.Controls.Add(new Label { Dock = DockStyle.Top, Text = "Why are some results hidden?", Font = Theme.Bold, ForeColor = Theme.Text, Height = 22 });

        var top = Ui.Flow(result);
        SetContent(Ui.Rows((top, 0), (Ui.GridCard(grid), 100), (new Panel { Height = 12 }, 0), (info, 0)));
    }

    protected override async Task LoadDataAsync()
    {
        await FillCoursesAsync(course, allowAll: false);
        grid.DataSource = null;
        result.Text = "Choose a course and a statistic.";
    }

    async Task Show(string procedure, bool needsCourse, string caption)
    {
        grid.DataSource = null;
        result.Text = caption;
        if (!needsCourse) { GridFormatter.Bind(grid, await CallAsync(procedure)); return; }
        if (Ui.SelectedInt(course) is not int cid) { Notify.Toast(this, "Choose a course.", ToastKind.Warning); return; }
        try
        {
            GridFormatter.Bind(grid, await CallAsync(procedure, ("@CourseID", cid)));
        }
        catch (SrmsException ex) when (ex.Model == "Inference Control")
        {
            result.Text = caption + "  -  suppressed by inference control";
            throw;
        }
    }
}
