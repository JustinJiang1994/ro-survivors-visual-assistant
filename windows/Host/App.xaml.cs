using System.Windows;
namespace ROSurvivors.Windows;
public partial class App : Application {
    protected override void OnStartup(StartupEventArgs e) {
        base.OnStartup(e);
        DispatcherUnhandledException += (_,args) => {MessageBox.Show(args.Exception.Message,"运行错误");args.Handled=true;};
        MainWindow=new GameWindow(); MainWindow.Show();
    }
}
