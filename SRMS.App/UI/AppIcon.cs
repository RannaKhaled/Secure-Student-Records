namespace SRMS.UI;

public static class AppIcon
{
    static Icon? cached;

    public static Icon Get()
    {
        if (cached != null) return cached;
        try { cached = Icon.ExtractAssociatedIcon(Application.ExecutablePath); }
        catch {  }
        return cached ??= SystemIcons.Shield;
    }
}
