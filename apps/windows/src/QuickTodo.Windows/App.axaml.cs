using Avalonia;
using Avalonia.Controls;
using Avalonia.Controls.ApplicationLifetimes;
using Avalonia.Markup.Xaml;
using QuickTodo.Windows.Ui;

namespace QuickTodo.Windows;

public partial class App : Application
{
    public static string[] StartupArgs = Array.Empty<string>();
    public static Controller? ControllerInstance;

    public override void Initialize()
    {
        AvaloniaXamlLoader.Load(this);
    }

    public override void OnFrameworkInitializationCompleted()
    {
        if (ApplicationLifetime is IClassicDesktopStyleApplicationLifetime desktop)
        {
            desktop.ShutdownMode = ShutdownMode.OnExplicitShutdown;
            try
            {
                var controller = new Controller(desktop);
                ControllerInstance = controller;
                controller.Start();
            }
            catch (Exception ex)
            {
                Diag.Error("OnFrameworkInitializationCompleted", ex);
                desktop.Shutdown();
            }
        }
        base.OnFrameworkInitializationCompleted();
    }
}