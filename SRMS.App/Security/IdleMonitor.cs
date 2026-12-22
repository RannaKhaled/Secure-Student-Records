namespace SRMS.Security;

public sealed class IdleMonitor : IMessageFilter
{
    const int WM_KEYDOWN = 0x100, WM_SYSKEYDOWN = 0x104, WM_MOUSEMOVE = 0x200, WM_LBUTTONDOWN = 0x201,
              WM_RBUTTONDOWN = 0x204, WM_MOUSEWHEEL = 0x20A;

    public DateTime LastInput { get; private set; } = DateTime.Now;
    Point lastCursor = Cursor.Position;

    public TimeSpan Idle => DateTime.Now - LastInput;

    public void Reset() => LastInput = DateTime.Now;

    public bool PreFilterMessage(ref Message m)
    {
        if (m.Msg is WM_KEYDOWN or WM_SYSKEYDOWN or WM_LBUTTONDOWN or WM_RBUTTONDOWN or WM_MOUSEWHEEL)
            LastInput = DateTime.Now;
        else if (m.Msg == WM_MOUSEMOVE && Cursor.Position != lastCursor)
        {
            lastCursor = Cursor.Position;
            LastInput = DateTime.Now;
        }
        return false;
    }
}
