using SRMS.Data;
using SRMS.Security;

namespace SRMS.UI.Panels;

public sealed class AttendancePanel : ClassifiedPanel
{
    readonly DataGridView grid = new();
    readonly ComboBox course;

    public AttendancePanel(AppSession s)
        : base(s, s.Role == "Student" ? "My Attendance" : "Attendance", s.Role switch
          {
              "Student" => "Your attendance this term.",
              "TA" => "Attendance for the courses you assist.",
              _ => "Attendance for your courses. To record attendance, switch your session to Confidential.",
          }, Theme.GAttendance, Levels.Secret)
    {
        PrimaryGrid = grid;
        course = AddCourseFilter(LoadRowsAsync);
        if (s.Is("Admin", "Instructor", "TA"))
        {
            Actions.Controls.Add(Theme.Primary("Record attendance", () => _ = RunAsync(Record)));
            grid.CellDoubleClick += (_, e) => { if (e.RowIndex >= 0) _ = RunAsync(Record); };
        }
        SetContent(Ui.GridCard(grid));
    }

    protected override async Task LoadDataAsync()
    {
        await FillCoursesAsync(course);
        await LoadRowsAsync();
    }

    async Task LoadRowsAsync() =>
        GridFormatter.Bind(grid, await CallAsync("api.usp_Attendance_List", ("@CourseID", Ui.SelectedInt(course))));

    async Task Record()
    {
        var selected = Ui.SelectedRow(grid);
        var courseBox = Ui.Combo(300);
        var studentBox = Ui.Combo(300);
        var date = Ui.Date();
        date.MaxDate = DateTime.Today;
        var present = new CheckBox { Text = "Present", Checked = true, AutoSize = true, Font = Theme.Base, Margin = new Padding(0, 6, 0, 0) };

        Ui.Fill(courseBox, await CallAsync("api.usp_Course_Mine"), "CourseName", "CourseID");
        int? cid = selected != null ? Convert.ToInt32(selected["CourseID"]) : Ui.SelectedInt(course);
        if (cid is int c) courseBox.SelectedValue = c;

        async Task LoadStudents()
        {
            if (Ui.SelectedInt(courseBox) is not int id) return;
            Ui.Fill(studentBox, await CallAsync("api.usp_Students_List", ("@CourseID", id)), "FullName", "StudentID");
        }
        await LoadStudents();
        if (selected != null)
        {
            studentBox.SelectedValue = Convert.ToInt32(selected["StudentID"]);
            date.Value = (DateTime)selected["SessionDate"];
            present.Checked = (string)selected["Status"] == "Present";
        }
        courseBox.SelectedIndexChanged += async (_, _) => { try { await LoadStudents(); } catch (SrmsException ex) { Notify.Error(FindForm(), ex); } };

        using var dlg = new DialogBase("Record attendance",
            "Saving a date that already exists updates it.", Levels.Confidential);
        dlg.Add("Course", courseBox, isRequired: true);
        dlg.Add("Student", studentBox, isRequired: true);
        dlg.Add("Lecture date", date);
        dlg.Add("Status", present);
        dlg.Submit = () => Later("api.usp_Attendance_Record", ("@StudentID", Ui.SelectedInt(studentBox)), ("@CourseID", Ui.SelectedInt(courseBox)),
                                  ("@SessionDate", date.Value.Date), ("@Present", present.Checked));
        if (!OpenDialog(dlg)) return;
        Toast("Attendance saved.");
        await LoadRowsAsync();
    }
}
