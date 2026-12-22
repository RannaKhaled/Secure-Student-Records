using System.Data;
using SRMS.Data;
using SRMS.Security;

namespace SRMS.UI.Panels;

public sealed class AcademicPanel : ClassifiedPanel
{
    readonly DataGridView grid = new();

    sealed record Item(int Id, string Text)
    {
        public override string ToString() => Text;
    }

    public AcademicPanel(AppSession s)
        : base(s, "Academic Management",
               "Courses, teaching staff and enrolled students.",
               Theme.GEdit, Levels.Confidential)
    {
        PrimaryGrid = grid;
        Actions.Controls.Add(Theme.Secondary("Enrollment", () => _ = RunAsync(Enrollment)));
        Actions.Controls.Add(Theme.Secondary("Staffing", () => _ = RunAsync(Staffing)));
        Actions.Controls.Add(Theme.Secondary("Edit course", () => _ = RunAsync(() => EditCourse(false))));
        Actions.Controls.Add(Theme.Primary("New course", () => _ = RunAsync(() => EditCourse(true))));
        grid.CellDoubleClick += (_, e) => { if (e.RowIndex >= 0) _ = RunAsync(Staffing); };
        SetContent(Ui.GridCard(grid));
    }

    protected override async Task LoadDataAsync() =>
        GridFormatter.Bind(grid, await CallAsync("api.usp_Admin_Course_Overview"), "Description", "PublicInfo");

    (int Id, string Name)? Selected()
    {
        if (Ui.SelectedRow(grid) is not { } r) { Notify.Toast(this, "Select a course first.", ToastKind.Warning); return null; }
        return (Convert.ToInt32(r["CourseID"]), (string)r["CourseName"]);
    }

    async Task EditCourse(bool create)
    {
        int? id = null;
        var name = Ui.Txt(380);
        var description = Ui.Txt(380, multiline: true);
        var publicInfo = Ui.Txt(380, multiline: true);
        if (!create)
        {
            if (Ui.SelectedRow(grid) is not { } r) { Notify.Toast(this, "Select a course first.", ToastKind.Warning); return; }
            id = Convert.ToInt32(r["CourseID"]);
            name.Text = (string)r["CourseName"];
            description.Text = Convert.ToString(r["Description"]);
            publicInfo.Text = Convert.ToString(r["PublicInfo"]);
        }
        using var dlg = new DialogBase(create ? "New course" : "Edit course",
            "Course details are Unclassified - save from an Unclassified session.", Levels.Unclassified, create ? "Create course" : "Save");
        dlg.Add("Course name", name, isRequired: true);
        dlg.Add("Description", description);
        dlg.Add("Public information", publicInfo, hint: "Shown to guests.");
        dlg.Submit = () => Later("api.usp_Admin_Course_Save", ("@CourseID", id), ("@CourseName", name.Text.Trim()),
                                  ("@Description", description.Text.Trim()), ("@PublicInfo", publicInfo.Text.Trim()));
        if (!OpenDialog(dlg)) return;
        Toast(create ? $"Course '{name.Text.Trim()}' created." : "Course saved.");
        await ReloadAsync();
    }

    async Task Staffing()
    {
        if (Selected() is not { } course) return;
        var people = await CallAsync("api.usp_Admin_Course_Staffing", ("@CourseID", course.Id));

        var instructor = Ui.Combo(320);
        var choices = new DataTable();
        choices.Columns.Add("Id", typeof(object));
        choices.Columns.Add("Name", typeof(string));
        choices.Rows.Add(DBNull.Value, "(no instructor)");
        object current = DBNull.Value;
        var tas = new CheckedListBox { Width = 320, Height = 120, CheckOnClick = true, Font = Theme.Base, BorderStyle = BorderStyle.FixedSingle };
        var originalTas = new HashSet<int>();
        foreach (DataRow p in people.Rows)
        {
            int pid = Convert.ToInt32(p["PersonID"]);
            bool assigned = (bool)p["Assigned"];
            if ((string)p["Kind"] == "Instructor")
            {
                choices.Rows.Add(pid, p["FullName"]);
                if (assigned) current = pid;
            }
            else
            {
                tas.Items.Add(new Item(pid, (string)p["FullName"]), assigned);
                if (assigned) originalTas.Add(pid);
            }
        }
        Ui.Fill(instructor, choices, "Name", "Id");
        instructor.SelectedValue = current;
        object originalInstructor = current;

        using var dlg = new DialogBase($"Staffing: {course.Name}",
            "Staffing is Confidential - save from a Confidential session.", Levels.Confidential);
        dlg.Add("Instructor", instructor);
        dlg.Add("Teaching assistants", tas);
        dlg.Submit = () =>
        {
            object chosen = instructor.SelectedValue ?? DBNull.Value;
            var changed = tas.Items.Cast<Item>().Select(t => (t.Id, Now: tas.CheckedItems.Contains(t))).Where(t => t.Now != originalTas.Contains(t.Id)).ToList();
            return () =>
            {
                if (!Equals(chosen, originalInstructor))
                    S.Call("api.usp_Admin_Course_SetInstructor", ("@CourseID", course.Id), ("@InstructorID", chosen is DBNull ? null : chosen));
                foreach (var (staffId, now) in changed)
                    S.Call("api.usp_Admin_Course_SetTA", ("@CourseID", course.Id), ("@StaffID", staffId), ("@Assigned", now));
            };
        };
        if (!OpenDialog(dlg)) return;
        Toast("Staffing saved.");
        await ReloadAsync();
    }

    async Task Enrollment()
    {
        if (Selected() is not { } course) return;
        var roster = await CallAsync("api.usp_Admin_Course_Roster", ("@CourseID", course.Id));
        var list = new CheckedListBox { Width = 380, Height = 300, CheckOnClick = true, Font = Theme.Base, BorderStyle = BorderStyle.FixedSingle };
        var original = new HashSet<int>();
        foreach (DataRow r in roster.Rows)
        {
            int sid = Convert.ToInt32(r["StudentID"]);
            bool enrolled = (bool)r["Enrolled"];
            list.Items.Add(new Item(sid, $"{r["FullName"]}  ({r["Department"]})"), enrolled);
            if (enrolled) original.Add(sid);
        }

        using var dlg = new DialogBase($"Enrollment: {course.Name}",
            "Students with grades or attendance in this course can't be removed.", Levels.Confidential);
        dlg.Add("Students", list, hint: "Tick the registered students.");
        dlg.Submit = () =>
        {
            var changed = list.Items.Cast<Item>().Select(t => (Student: t, Now: list.CheckedItems.Contains(t))).Where(t => t.Now != original.Contains(t.Student.Id)).ToList();
            return () =>
            {
                var kept = new List<string>();
                foreach (var (student, now) in changed)
                {
                    try
                    {
                        S.Call("api.usp_Admin_Course_SetEnrollment", ("@CourseID", course.Id), ("@StudentID", student.Id), ("@Enrolled", now));
                    }
                    catch (SrmsException ex) when (ex.Model == "Validation")
                    {
                        kept.Add(student.Text);
                    }
                }
                if (kept.Count > 0)
                    throw new SrmsException("Validation",
                        "Saved, except: these students already have grades or attendance in the course, so they stay enrolled: " +
                        string.Join(", ", kept) + ".", 50050);
            };
        };
        bool ok = OpenDialog(dlg);
        await ReloadAsync();
        if (ok) Toast("Enrollment saved.");
    }
}
