using SRMS.Data;

namespace SRMS.UI;

public enum ToastKind { Success, Info, Warning }

public static class Notify
{
    public static void Toast(Control? owner, string message, ToastKind kind = ToastKind.Success)
    {
        var form = owner?.FindForm();
        if (form is null) return;
        new ToastForm(form, message, kind).Show(form);
    }

    public static void Error(IWin32Window? owner, SrmsException ex)
    {
        using var dlg = new DeniedDialog(ex.Model, ex.Message, ex.Model is "Validation" ? "Please check your input" : ex.Model is "Database" ? "Database problem" : null);
        dlg.ShowDialog(owner);
    }

    public static void Denied(IWin32Window? owner, string model, string message)
    {
        using var dlg = new DeniedDialog(model, message, null);
        dlg.ShowDialog(owner);
    }

    public static bool Confirm(IWin32Window? owner, string title, string message) =>
        MessageBox.Show(owner, message, title, MessageBoxButtons.YesNo, MessageBoxIcon.Question) == DialogResult.Yes;

    sealed class ToastForm : Form
    {
        readonly System.Windows.Forms.Timer timer = new() { Interval = 3200 };
        protected override bool ShowWithoutActivation => true;

        public ToastForm(Form owner, string message, ToastKind kind)
        {
            FormBorderStyle = FormBorderStyle.None;
            ShowInTaskbar = false;
            StartPosition = FormStartPosition.Manual;
            BackColor = Theme.Header;
            Size = new Size(380, 64);
            var color = kind switch { ToastKind.Success => Theme.Success, ToastKind.Warning => Theme.Warning, _ => Theme.Accent };
            var glyph = kind == ToastKind.Success ? Theme.GCheck : kind == ToastKind.Warning ? Theme.GWarning : Theme.GInfo;
            Controls.Add(new Label { Text = message, ForeColor = Color.White, Font = Theme.Base, AutoSize = false,
                                     Location = new Point(56, 0), Size = new Size(314, 64), TextAlign = ContentAlignment.MiddleLeft });
            Controls.Add(new Label { Text = glyph, Font = Theme.Icon(14f), ForeColor = color, AutoSize = false,
                                     Location = new Point(14, 0), Size = new Size(36, 64), TextAlign = ContentAlignment.MiddleCenter });
            Controls.Add(new Panel { Dock = DockStyle.Left, Width = 5, BackColor = color });
            var area = owner.Bounds;
            Location = new Point(area.Right - Width - 28, area.Bottom - Height - 60);
            timer.Tick += (_, _) => { timer.Stop(); Close(); };
            timer.Start();
            Click += (_, _) => Close();
        }

        protected override void Dispose(bool disposing)
        {
            if (disposing) timer.Dispose();
            base.Dispose(disposing);
        }
    }

    sealed class DeniedDialog : Form
    {
        public DeniedDialog(string model, string message, string? problem)
        {
            bool validation = problem != null;
            Text = problem ?? "Access denied";
            FormBorderStyle = FormBorderStyle.FixedDialog;
            MaximizeBox = MinimizeBox = false;
            ShowInTaskbar = false;
            StartPosition = FormStartPosition.CenterParent;
            BackColor = Theme.Card;
            ClientSize = new Size(520, 10);
            var accent = validation ? Theme.Warning : Theme.Danger;

            var band = new Panel { Dock = DockStyle.Top, Height = 74, BackColor = validation ? Theme.WarningSoft : Theme.DangerSoft };
            band.Controls.Add(new Label { Text = validation ? Theme.GWarning : Theme.GBlocked, Font = Theme.Icon(22f), ForeColor = accent,
                                          AutoSize = false, Size = new Size(64, 74), Location = new Point(12, 0), TextAlign = ContentAlignment.MiddleCenter });
            band.Controls.Add(new Label { Text = problem ?? "Access denied", Font = Theme.H2, ForeColor = Theme.Text,
                                          AutoSize = true, Location = new Point(80, 14) });
            if (!validation)
                band.Controls.Add(new Pill(model.ToUpperInvariant(), accent, Color.White) { Location = new Point(82, 44) });

            var body = new Label
            {
                Text = message, Font = Theme.Base, ForeColor = Theme.Text, AutoSize = true,
                MaximumSize = new Size(470, 0), Location = new Point(24, 92),
            };
            Controls.Add(body);
            Controls.Add(band);
            int y = 92 + body.PreferredHeight + 10;
            if (!validation)
            {
                var note = new Label { Text = "This attempt has been recorded in the security audit log.", Font = Theme.Small,
                                       ForeColor = Theme.Muted, AutoSize = true, Location = new Point(24, y) };
                Controls.Add(note);
                y += 26;
            }
            var ok = Theme.Primary("OK", Close);
            ok.Location = new Point(520 - 24 - 80, y + 8);
            ok.Width = 80;
            ok.AutoSize = false;
            Controls.Add(ok);
            AcceptButton = ok;
            ClientSize = new Size(520, y + 60);
        }
    }
}
