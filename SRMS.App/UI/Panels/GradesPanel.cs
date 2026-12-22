using SRMS.Data;
using SRMS.Security;

namespace SRMS.UI.Panels;

public sealed class GradesPanel : ClassifiedPanel
{
    readonly DataGridView grid = new();
    readonly ComboBox course;

    public GradesPanel(AppSession s)
        : base(s, "Grades",
               "Enter grades for your courses. Students only see a course's grades after you publish it.",
               Theme.GGrades, Levels.Secret)
    {
        PrimaryGrid = grid;
        course = AddCourseFilter(LoadGradesAsync);
        Actions.Controls.Add(Theme.Secondary("Publish course", () => _ = RunAsync(Publish)));
        Actions.Controls.Add(Theme.Secondary("Edit selected", () => _ = RunAsync(() => EnterGrade(true))));
        Actions.Controls.Add(Theme.Primary("Enter grade", () => _ = RunAsync(() => EnterGrade(false))));
        grid.CellDoubleClick += (_, e) => { if (e.RowIndex >= 0) _ = RunAsync(() => EnterGrade(true)); };
        SetContent(Ui.GridCard(grid));
    }

    protected override async Task LoadDataAsync()
    {
        await FillCoursesAsync(course);
        await LoadGradesAsync();
    }

    async Task LoadGradesAsync() =>
        GridFormatter.Bind(grid, await CallAsync("api.usp_Grades_List", ("@CourseID", Ui.SelectedInt(course))),
                           S.Role == "Instructor" ? [] : ["DateEntered"]);

    async Task EnterGrade(bool editSelected)
    {
        int? cid = Ui.SelectedInt(course), sid = null;
        decimal value = 0;
        if (editSelected)
        {
            if (Ui.SelectedRow(grid) is not { } r) { Notify.Toast(this, "Select a grade first.", ToastKind.Warning); return; }
            cid = Convert.ToInt32(r["CourseID"]);
            sid = Convert.ToInt32(r["StudentID"]);
            value = r["Grade"] is decimal d ? d : 0;
        }

        var courseBox = Ui.Combo(300);
        var studentBox = Ui.Combo(300);
        var grade = new NumericUpDown { Minimum = 0, Maximum = 100, DecimalPlaces = 2, Increment = 0.5m, Width = 110, Value = value, Font = Theme.Base };
        Ui.Fill(courseBox, await CallAsync("api.usp_Course_Mine"), "CourseName", "CourseID");
        if (cid is int c) courseBox.SelectedValue = c;

        async Task LoadStudents()
        {
            if (Ui.SelectedInt(courseBox) is not int id) return;
            Ui.Fill(studentBox, await CallAsync("api.usp_Students_List", ("@CourseID", id)), "FullName", "StudentID");
        }
        await LoadStudents();
        if (sid is int st) studentBox.SelectedValue = st;
        courseBox.SelectedIndexChanged += async (_, _) => { try { await LoadStudents(); } catch (SrmsException ex) { Notify.Error(FindForm(), ex); } };

        using var dlg = new DialogBase(editSelected ? "Edit grade" : "Enter grade",
            "Saved as a draft until the course is published.", Levels.Secret);
        dlg.Add("Course", courseBox, isRequired: true);
        dlg.Add("Student", studentBox, isRequired: true);
        dlg.Add("Grade (0 - 100)", grade);
        dlg.Submit = () => Later("api.usp_Grade_Save", ("@StudentID", Ui.SelectedInt(studentBox)),
                                  ("@CourseID", Ui.SelectedInt(courseBox)), ("@Grade", grade.Value));
        if (!OpenDialog(dlg)) return;
        Toast("Grade saved as a Secret draft.");
        await LoadGradesAsync();
    }

    async Task Publish()
    {
        if (Ui.SelectedInt(course) is not int cid) { Notify.Toast(this, "Choose a course in the filter first.", ToastKind.Warning); return; }
        if (!Notify.Confirm(FindForm(), "Publish grades",
                "Publish all draft grades of this course? Students will be able to see them."))
            return;
        var r = await CallAsync("api.usp_Grade_Publish", ("@CourseID", cid));
        Toast($"{r.Rows[0]["PublishedCount"]} grade(s) published.");
        await LoadGradesAsync();
    }
}
