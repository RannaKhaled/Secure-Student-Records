using SRMS.Data;
using SRMS.Security;

namespace SRMS.UI.Panels;

public sealed class StudentsPanel : ClassifiedPanel
{
    readonly DataGridView grid = new();
    readonly ComboBox course;

    public StudentsPanel(AppSession s)
        : base(s, "Students", s.Role switch
          {
              "TA" => "Students in the courses you assist.",
              "Instructor" => "Students in your courses.",
              _ => "All registered students.",
          }, Theme.GStudents, Levels.Confidential)
    {
        PrimaryGrid = grid;
        course = AddCourseFilter(LoadStudentsAsync);
        SetContent(Ui.GridCard(grid));
    }

    protected override async Task LoadDataAsync()
    {
        await FillCoursesAsync(course);
        await LoadStudentsAsync();
    }

    async Task LoadStudentsAsync() =>
        GridFormatter.Bind(grid, await CallAsync("api.usp_Students_List", ("@CourseID", Ui.SelectedInt(course))));
}
