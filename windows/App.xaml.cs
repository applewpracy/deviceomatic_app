using Microsoft.UI.Xaml;

namespace Deviceomatic;

public partial class App : Application
{
    Window? okno;
    public App() => InitializeComponent();
    protected override void OnLaunched(LaunchActivatedEventArgs args)
    {
        okno = new Okno();
        okno.Activate();
    }
}
