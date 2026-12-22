using System.ComponentModel;
using SRMS.Data;
using SRMS.Security;

namespace SRMS.UI;

public class DialogBase : Form
{
    readonly TableLayoutPanel fields = new()
    {
        AutoSize = true, AutoSizeMode = AutoSizeMode.GrowAndShrink, ColumnCount = 2, Padding = new Padding(24, 16, 24, 4),
    };
    readonly List<(Control Control, string Label)> required = [];
    readonly ErrorProvider errors = new() { BlinkStyle = ErrorBlinkStyle.NeverBlink };
    readonly Label error = new() { AutoSize = true, ForeColor = Theme.Danger, Font = Theme.Bold, Visible = false, MaximumSize = new Size(440, 0), Margin = new Padding(24, 0, 24, 0) };
    readonly Button ok;

    [DesignerSerializationVisibility(DesignerSerializationVisibility.Hidden)]
    public Func<Action>? Submit { get; set; }

    [DesignerSerializationVisibility(DesignerSerializationVisibility.Hidden)]
    public Func<string?>? Check { get; set; }

    public DialogBase(string title, string subtitle, int? dataLevel = null, string okText = "Save")
    {
        Text = title;
        FormBorderStyle = FormBorderStyle.FixedDialog;
        MaximizeBox = MinimizeBox = false;
        ShowInTaskbar = false;
        StartPosition = FormStartPosition.CenterParent;
        BackColor = Theme.Card;
        Font = Theme.Base;
        AutoSize = true;
        AutoSizeMode = AutoSizeMode.GrowAndShrink;
        fields.ColumnStyles.Add(new ColumnStyle(SizeType.AutoSize));
        fields.ColumnStyles.Add(new ColumnStyle(SizeType.AutoSize));

        var header = new FlowLayoutPanel { FlowDirection = FlowDirection.TopDown, AutoSize = true, WrapContents = false, Padding = new Padding(24, 20, 24, 0) };
        var titleRow = Ui.Flow(new Label { Text = title, Font = Theme.H2, ForeColor = Theme.Text, AutoSize = true, Margin = new Padding(0) });
        if (dataLevel is int lvl) titleRow.Controls.Add(Pill.ForLevel(lvl));
        header.Controls.Add(titleRow);
        header.Controls.Add(Ui.Hint(subtitle, 440));

        ok = Theme.Primary(okText, async () => await OnOk());
        var cancel = Theme.Secondary("Cancel", () => { DialogResult = DialogResult.Cancel; });
        var footer = new FlowLayoutPanel
        {
            FlowDirection = FlowDirection.RightToLeft, AutoSize = true, WrapContents = false,
            Padding = new Padding(24, 8, 24, 20), Dock = DockStyle.Fill,
        };
        footer.Controls.Add(ok);
        footer.Controls.Add(cancel);

        var stack = new FlowLayoutPanel { FlowDirection = FlowDirection.TopDown, AutoSize = true, WrapContents = false };
        stack.Controls.Add(header);
        stack.Controls.Add(fields);
        stack.Controls.Add(error);
        stack.Controls.Add(footer);
        Controls.Add(stack);
        AcceptButton = ok;
        CancelButton = cancel;

        Shown += (_, _) =>
        {
            footer.Width = stack.Width;
            if (dataLevel is int l) FlowGuard.Apply(this, FlowGuard.IsRestricted(l));
        };
    }

    public T Add<T>(string label, T control, bool isRequired = false, string? hint = null) where T : Control
    {
        fields.Controls.Add(new Label { Text = label, AutoSize = true, Font = Theme.Bold, ForeColor = Theme.Text, Margin = new Padding(0, 9, 16, 0) });
        if (hint is null)
            fields.Controls.Add(control);
        else
        {
            var box = new FlowLayoutPanel { FlowDirection = FlowDirection.TopDown, AutoSize = true, WrapContents = false, Margin = new Padding(0, 0, 0, 6) };
            box.Controls.Add(control);
            box.Controls.Add(Ui.Hint(hint, 300));
            fields.Controls.Add(box);
        }
        if (isRequired) required.Add((control, label));
        return control;
    }

    public void ShowError(string message)
    {
        error.Text = message;
        error.Visible = true;
    }

    async Task OnOk()
    {
        error.Visible = false;
        errors.Clear();
        bool valid = true;
        foreach (var (c, label) in required)
        {
            bool empty = c switch
            {
                ComboBox cb => cb.SelectedIndex < 0 || cb.SelectedValue is DBNull,
                TextBox tb => tb.Text.Trim().Length == 0,
                _ => false,
            };
            if (empty) { errors.SetError(c, $"{label} is required."); valid = false; }
        }
        if (!valid) { ShowError("Please fill in the highlighted fields."); return; }
        if (Check?.Invoke() is { } msg) { ShowError(msg); return; }
        if (Submit is null) { DialogResult = DialogResult.OK; return; }

        string original = ok.Text;
        ok.Enabled = false;
        ok.Text = "Working...";
        UseWaitCursor = true;
        try
        {
            var work = Submit();
            await Task.Run(work);
            DialogResult = DialogResult.OK;
        }
        catch (SrmsException ex) when (ex.Model == "Validation")
        {
            ShowError(ex.Message);
        }
        catch (SrmsException ex) when (ex.NeededLevel is int needed && AppSession.SwitchLevel != null)
        {
            UseWaitCursor = false;
            string level = Security.Levels.Title(needed);
            if (Notify.Confirm(this, "No Write Down",
                    $"{ex.Message}\n\nSwitch your session level to {level} and save?") &&
                await AppSession.SwitchLevel(needed))
            {
                retrying = true;
            }
        }
        catch (SrmsException ex)
        {
            Notify.Error(this, ex);
            if (ex.SessionExpired) DialogResult = DialogResult.Abort;
        }
        finally
        {
            UseWaitCursor = false;
            if (!IsDisposed) { ok.Enabled = true; ok.Text = original; }
        }
        if (retrying && !IsDisposed)
        {
            retrying = false;
            await OnOk();
        }
    }

    bool retrying;

    protected override void Dispose(bool disposing)
    {
        if (disposing) errors.Dispose();
        base.Dispose(disposing);
    }
}
