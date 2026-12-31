using Microsoft.UI.Xaml;

namespace Deviceomatic;

public partial class App : Application
{
    Window? okno;
    public App()
    {
        UnhandledException += (_, e) =>
        {
            try { Directory.CreateDirectory(Okno.Katalog); File.AppendAllText(Path.Combine(Okno.Katalog, "proba.log"), $"{DateTime.Now:HH:mm:ss.f} AWARIA {e.Message}\n{e.Exception}\n"); } catch (IOException) { }
        };
        InitializeComponent();
    }
    protected override void OnLaunched(LaunchActivatedEventArgs args)
    {
        okno = new Okno();
        okno.Activate();
    }
}
