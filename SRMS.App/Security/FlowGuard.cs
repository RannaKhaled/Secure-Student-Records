using System.Runtime.InteropServices;
using SRMS.Data;
using SRMS.UI;

namespace SRMS.Security;

public enum FlowBlock { None, Classified, WriteDown }

public static class FlowGuard
{
    public static bool IsRestricted(int level) => level >= Levels.Secret;

    public static FlowBlock Check(int panelLevel, int sessionLevel) =>
        panelLevel >= Levels.Secret ? FlowBlock.Classified : sessionLevel > panelLevel ? FlowBlock.WriteDown : FlowBlock.None;

    static readonly ContextMenuStrip NoMenu = new();

    public static void Apply(Control root, bool restricted)
    {
        foreach (var c in Ui.Descendants(root))
        {
            switch (c)
            {
                case DataGridView g:
                    g.ClipboardCopyMode = restricted ? DataGridViewClipboardCopyMode.Disable
                                                     : DataGridViewClipboardCopyMode.EnableWithAutoHeaderText;
                    g.ContextMenuStrip = restricted ? NoMenu : null;
                    g.AllowDrop = false;
                    break;
                case TextBoxBase t:
                    if (t is not TextBox { UseSystemPasswordChar: true }) t.ShortcutsEnabled = !restricted;
                    t.AllowDrop = false;
                    break;
            }
        }
    }

    public static string? BlockedAction(Keys keyData) => keyData switch
    {
        Keys.Control | Keys.C or Keys.Control | Keys.Insert or Keys.Control | Keys.Shift | Keys.C => "COPY",
        Keys.Control | Keys.X or Keys.Shift | Keys.Delete => "CUT",
        Keys.Control | Keys.V or Keys.Shift | Keys.Insert => "PASTE",
        Keys.Control | Keys.P => "PRINT",
        Keys.Control | Keys.S => "SAVE",
        _ => null,
    };

    public static void Block(IWin32Window? owner, AppSession session, string action, string panel, int level)
    {
        bool writeDown = Check(level, session.Level) == FlowBlock.WriteDown;
        string model = writeDown ? "MLS" : "FLOW";
        Task.Run(() =>
        {
            try { session.Call("api.usp_Flow_LogClientEvent", ("@Action", action), ("@Panel", panel), ("@PanelLevel", level), ("@Model", model)); }
            catch (SrmsException) {  }
        });
        if (writeDown)
            Notify.Denied(owner, "Multilevel Security (Bell-LaPadula)",
                $"MLS - No Write Down: your session is {Levels.Title(session.Level)}, but this screen is {Levels.Title(level)}. " +
                $"{action} would write data into a lower-classified location (a file or the clipboard).\n\n" +
                $"Lower your session level to {Levels.Title(level)} to {action.ToLowerInvariant()} this screen.");
        else
            Notify.Denied(owner, "Flow Control",
                $"{action} is blocked on this {Levels.Title(level)} screen.\n\n" +
                "Secret and Top Secret data may not leave the system by copy, export, print or save. " +
                "Lower-classified screens (Unclassified / Confidential) can still be exported from a session at their level.");
    }

    public static void ClearClipboard()
    {
        try { Clipboard.Clear(); }
        catch (ExternalException) { }
    }

    [DllImport("user32.dll")] static extern bool SetWindowDisplayAffinity(IntPtr hWnd, uint affinity);
    const uint WDA_NONE = 0x0, WDA_EXCLUDEFROMCAPTURE = 0x11;

    public static void SetCaptureProtection(Form form, bool on)
    {
        if (!AppConfig.BlockScreenCapture || !form.IsHandleCreated) return;
        SetWindowDisplayAffinity(form.Handle, on ? WDA_EXCLUDEFROMCAPTURE : WDA_NONE);
    }
}
