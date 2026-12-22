using SRMS.Data;
using SRMS.Forms;

namespace SRMS;

static class Program
{
    [STAThread]
    static void Main()
    {
        ApplicationConfiguration.Initialize();
        AppConfig.Load();

        while (true)
        {
            AppSession? session;
            using (var login = new LoginForm())
            {
                if (login.ShowDialog() != DialogResult.OK) return;
                session = login.Session;
            }
            if (session is null) return;

            using var main = new MainForm(session);
            Application.Run(main);
            if (!main.LoggedOut) return;
        }
    }
}
