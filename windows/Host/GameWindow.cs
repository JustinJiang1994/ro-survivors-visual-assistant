using System.IO;
using System.Text.Json;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Interop;
using System.Windows.Media;
using System.Runtime.InteropServices;
using Microsoft.Web.WebView2.Core;
using Microsoft.Web.WebView2.Wpf;
using Microsoft.Win32;
namespace ROSurvivors.Windows;
public sealed class GameWindow : Window {
    private readonly WebView2 browser=new(){Width=920,Height=617};
    private readonly TextBlock status=new(){Text="正在启动…",Margin=new Thickness(8),TextWrapping=TextWrapping.Wrap};
    private readonly ComboBox stage=new(){Width=170,Margin=new Thickness(4)};
    private readonly Button start=new(){Content="开始",Width=70,Margin=new Thickness(4),IsEnabled=false};
    private readonly Button stop=new(){Content="停止",Width=70,Margin=new Thickness(4),IsEnabled=false};
    private readonly Button difficultyButton=new(){Content="出征设置",Margin=new Thickness(4)};
    private readonly CheckBox mute=new(){Content="静音",Margin=new Thickness(8)};
    private readonly Button diagnose=new(){Content="识别诊断",Margin=new Thickness(4)};
    private readonly ComboBox captureMode=new(){ItemsSource=ScreenshotCapture.Modes,SelectedIndex=0,Width=85,Margin=new Thickness(4),ToolTip="原生窗口需要足够桌面空间；切换后先在暂停画面运行性能对比"};
    private readonly Button compareCapture=new(){Content="性能对比",Margin=new Thickness(4)};
    private CancellationTokenSource? diagnosticRun;
    private readonly string root=Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),"ROSurvivorsVisual");
    private readonly string[] stages=["普隆德拉原野","普隆德拉地下水道","失事輪","柏伊亞嵐島","斐揚森林","斐揚洞穴"];
    private int[] difficulty=[100,100,100,100,100];
    private EngineClient? engine;private GameInput? input;
    private CancellationTokenSource? run;private bool active;private bool initialized;private bool configuringCapture;
    private string runDirectory="";private int epoch;
    public GameWindow() {
        Title="RO Survivors 视觉助手 · Windows";ResizeMode=ResizeMode.CanMinimize;SizeToContent=SizeToContent.WidthAndHeight;
        Directory.CreateDirectory(root);
        stage.ItemsSource=stages;stage.SelectedIndex=0;
        LoadSettings();
        var panel=new StackPanel();panel.Children.Add(browser);
        var bar=new StackPanel{Orientation=Orientation.Horizontal};
        foreach(var child in new UIElement[]{stage,difficultyButton,start,stop,mute})bar.Children.Add(child);
        var logs=new Button{Content="运行记录",Margin=new Thickness(4)};
        logs.Click+=(_,_)=>System.Diagnostics.Process.Start(new System.Diagnostics.ProcessStartInfo(root){UseShellExecute=true});bar.Children.Add(logs);
        var reload=new Button{Content="刷新 / 换账号",Margin=new Thickness(4)};
        reload.Click+=async(_,_)=>{await Stop("已停止；可在游戏内退出并切换账号");browser.CoreWebView2?.Reload();};bar.Children.Add(reload);
        bar.Children.Add(diagnose);diagnose.Click+=async(_,_)=>await Diagnose();
        bar.Children.Add(captureMode);bar.Children.Add(compareCapture);
        captureMode.SelectionChanged+=async(_,_)=> {
            if(!initialized||configuringCapture)return;
            configuringCapture=true;start.IsEnabled=false;captureMode.IsEnabled=false;compareCapture.IsEnabled=false;diagnose.IsEnabled=false;
            try {await ConfigureCaptureView();SaveSettings();}
            catch(Exception e){
                captureMode.SelectedIndex=0;
                try {await ConfigureCaptureView();SaveSettings();}catch(Exception fallback){status.Text=e.Message+"；恢复失败："+fallback.Message;return;}
                status.Text=e.Message;
            }
            finally {configuringCapture=false;start.IsEnabled=initialized&&!active&&diagnosticRun==null;captureMode.IsEnabled=!active&&diagnosticRun==null;compareCapture.IsEnabled=captureMode.IsEnabled;diagnose.IsEnabled=diagnosticRun==null;}
        };
        compareCapture.Click+=async(_,_)=>await CompareCapture();
        panel.Children.Add(bar);panel.Children.Add(status);Content=panel;
        Loaded+=async(_,_)=>await Initialize();
        start.Click+=async(_,_)=>await Start();stop.Click+=async(_,_)=>await Stop("用户停止；游戏本身不会自动暂停");
        difficultyButton.Click+=(_,_)=>EditDifficulty();
        mute.Click+=(_,_)=>{if(initialized)browser.CoreWebView2.IsMuted=mute.IsChecked==true;SaveSettings();};
        StateChanged+=async(_,_)=>{if(WindowState==WindowState.Minimized)await Stop("窗口已最小化");};
        SystemEvents.SessionSwitch+=SessionChanged;
        Closed+=(_,_)=>{active=false;epoch++;run?.Cancel();diagnosticRun?.Cancel();engine?.Dispose();SystemEvents.SessionSwitch-=SessionChanged;browser.Dispose();};
        Closing+=async(_,_)=>await Stop("窗口关闭");
    }
    private async void SessionChanged(object sender,SessionSwitchEventArgs e) {
        if(e.Reason is SessionSwitchReason.SessionLock or SessionSwitchReason.RemoteDisconnect or SessionSwitchReason.ConsoleDisconnect)
            await Dispatcher.InvokeAsync(async()=>await Stop("桌面已锁定或远程会话断开，已释放按键"));
    }
    private async Task Initialize() {
        try {
            var environment=await CoreWebView2Environment.CreateAsync(null,Path.Combine(root,"WebView2"));
            await browser.EnsureCoreWebView2Async(environment);
            browser.CoreWebView2.Settings.IsZoomControlEnabled=false;
            try {await ConfigureCaptureView();}catch {captureMode.SelectedIndex=0;await ConfigureCaptureView();}
            browser.CoreWebView2.IsMuted=mute.IsChecked==true;
            browser.CoreWebView2.NewWindowRequested+=(_,e)=>{e.Handled=true;status.Text="游戏请求打开新窗口，请使用游戏内返回导航。";};
            browser.CoreWebView2.ProcessFailed+=async(_,_)=>await Stop("游戏浏览器进程异常，请刷新后重试");
            browser.CoreWebView2.NavigationStarting+=async(_,e)=>{
                if(!Uri.TryCreate(e.Uri,UriKind.Absolute,out var uri)||uri.Scheme!="https"||uri.Host!="ro-survivors.com") {
                    e.Cancel=true;await Stop("已阻止游戏窗口跳转到其他地址");
                }
            };
            browser.CoreWebView2.Navigate("https://ro-survivors.com/");initialized=true;start.IsEnabled=true;
            status.Text="请在游戏内登录并选择角色，再选择关卡和系数。开始后无限循环；停止立即释放按键。";
        }catch(Exception e){status.Text="启动失败："+e.Message+"。请安装 Microsoft Edge WebView2 Runtime。";}
    }
    private async Task ConfigureCaptureView() {
        bool native=captureMode.SelectedIndex==3;
        // Keep native pixels intact; recover desktop space from our own chrome.
        // A wrapping status row can otherwise prevent a 1234px view fitting on
        // a 1440px desktop with a 150% taskbar and window decorations.
        status.Margin=new Thickness(native?2:8);
        status.FontSize=native?11:SystemFonts.MessageFontSize;
        status.TextWrapping=native?TextWrapping.NoWrap:TextWrapping.Wrap;
        status.TextTrimming=native?TextTrimming.CharacterEllipsis:TextTrimming.None;
        status.Width=Math.Max(1,browser.Width-(native?4:16));
        status.SetBinding(ToolTipProperty,new System.Windows.Data.Binding("Text"){Source=status});
        UpdateLayout();
        var dpi=VisualTreeHelper.GetDpi(browser);
        double targetWidth=native?1840/dpi.DpiScaleX:920;
        double targetHeight=native?1234/dpi.DpiScaleY:617;
        var hwnd=new WindowInteropHelper(this).Handle;
        var monitor=new MonitorInfo{size=Marshal.SizeOf<MonitorInfo>()};
        if(native) {
            if(!GetMonitorInfo(MonitorFromWindow(hwnd,2),ref monitor)||!GetWindowRect(hwnd,out var bounds))
                throw new IOException("无法读取当前显示器工作区，未启用原生窗口。");
            // Both operands are physical screen pixels in this PerMonitorV2
            // process. SystemParameters.WorkArea uses primary-monitor WPF units.
            double extraWidth=Math.Max(0,bounds.right-bounds.left-browser.ActualWidth*dpi.DpiScaleX);
            double extraHeight=Math.Max(0,bounds.bottom-bounds.top-browser.ActualHeight*dpi.DpiScaleY);
            double requiredWidth=1840+extraWidth,requiredHeight=1234+extraHeight;
            int availableWidth=monitor.work.right-monitor.work.left,availableHeight=monitor.work.bottom-monitor.work.top;
            var fits=requiredWidth<=availableWidth&&requiredHeight<=availableHeight;
            File.WriteAllText(Path.Combine(root,"native-view-layout.json"),JsonSerializer.Serialize(new {
                time=DateTimeOffset.UtcNow,dpi.DpiScaleX,dpi.DpiScaleY,requiredWidth,requiredHeight,
                availableWidth,availableHeight,extraWidth,extraHeight,fits,
                wpfWorkWidth=SystemParameters.WorkArea.Width,wpfWorkHeight=SystemParameters.WorkArea.Height
            },new JsonSerializerOptions{WriteIndented=true}));
            if(!fits)throw new InvalidOperationException($"原生窗口需{requiredWidth:F0}×{requiredHeight:F0}像素，工作区{availableWidth}×{availableHeight}；尺寸记录已保存。");
        }
        browser.Width=targetWidth;browser.Height=targetHeight;
        status.Width=targetWidth-(native?4:16);
        // Native mode uses the real surface with two physical pixels per CSS
        // pixel. Combining page zoom with device emulation retained the old
        // 1380x926 visible surface on Wuying, leaving black pixels around it.
        browser.ZoomFactor=native?2/dpi.DpiScaleX:1;
        UpdateLayout();
        if(native) {
            if(!GetWindowRect(hwnd,out var bounds))throw new IOException("无法读取原生窗口位置。");
            int left=Math.Max(monitor.work.left,Math.Min(bounds.left,monitor.work.right-(bounds.right-bounds.left)));
            int top=Math.Max(monitor.work.top,Math.Min(bounds.top,monitor.work.bottom-(bounds.bottom-bounds.top)));
            if(!SetWindowPos(hwnd,0,left,top,0,0,0x0015))throw new IOException("无法将原生窗口放入工作区。");
        }
        await browser.CoreWebView2.CallDevToolsProtocolMethodAsync(
            native?"Emulation.clearDeviceMetricsOverride":"Emulation.setDeviceMetricsOverride",
            native?"{}":"{\"width\":920,\"height\":617,\"deviceScaleFactor\":2,\"mobile\":false}");
    }
    private async Task VerifyCaptureViewport() {
        if(captureMode.SelectedIndex!=3)return;
        var metrics=await browser.CoreWebView2.CallDevToolsProtocolMethodAsync("Page.getLayoutMetrics","{}");
        await File.WriteAllTextAsync(Path.Combine(root,"native-page-metrics.json"),metrics);
        using var document=JsonDocument.Parse(metrics);
        var viewport=document.RootElement.GetProperty("cssLayoutViewport");
        double width=viewport.GetProperty("clientWidth").GetDouble(),height=viewport.GetProperty("clientHeight").GetDouble();
        if(Math.Abs(width-920)>1||Math.Abs(height-617)>1)
            throw new InvalidOperationException($"原生页面尺寸{width}×{height}不匹配920×617，已保存页面尺寸，未发送游戏操作。");
    }
    [StructLayout(LayoutKind.Sequential)] private struct ScreenRect {public int left,top,right,bottom;}
    [StructLayout(LayoutKind.Sequential)] private struct MonitorInfo {public int size;public ScreenRect monitor,work;public uint flags;}
    [DllImport("user32.dll")] private static extern nint MonitorFromWindow(nint hwnd,uint flags);
    [DllImport("user32.dll",EntryPoint="GetMonitorInfoW")]
    [return:MarshalAs(UnmanagedType.Bool)] private static extern bool GetMonitorInfo(nint monitor,ref MonitorInfo info);
    [DllImport("user32.dll")]
    [return:MarshalAs(UnmanagedType.Bool)] private static extern bool GetWindowRect(nint hwnd,out ScreenRect rect);
    [DllImport("user32.dll")]
    [return:MarshalAs(UnmanagedType.Bool)] private static extern bool SetWindowPos(nint hwnd,nint after,int x,int y,int width,int height,uint flags);
    private async Task Start() {
        if(active||!initialized||diagnosticRun!=null||configuringCapture)return;
        active=true;var generation=++epoch;start.IsEnabled=false;stop.IsEnabled=true;stage.IsEnabled=false;difficultyButton.IsEnabled=false;captureMode.IsEnabled=false;compareCapture.IsEnabled=false;
        run=new CancellationTokenSource();var token=run.Token;
        try {
            await ConfigureCaptureView();await VerifyCaptureViewport();
            if(!active||token.IsCancellationRequested||generation!=epoch)return;
            SaveSettings();using var reader=new ScreenReader(this,browser);input=new GameInput(browser.CoreWebView2);
            runDirectory=Path.Combine(root,"runs",DateTime.Now.ToString("yyyyMMdd-HHmmss-fff"));Directory.CreateDirectory(runDirectory);
            engine?.Dispose();engine=new EngineClient(runDirectory);
            var versionPath=Path.Combine(AppContext.BaseDirectory,"build-version.txt");var version=await File.ReadAllTextAsync(versionPath);
            var reply=await engine.SendAsync(new {command="start",stage=stage.SelectedItem!.ToString(),difficulty,directory=runDirectory,version});
            if(generation!=epoch)return;
            status.Text=reply.status;
            while(active&&!token.IsCancellationRequested&&generation==epoch) {
                var drive=new DriveInfo(Path.GetPathRoot(root)!);
                if(drive.AvailableFreeSpace<2L*1024*1024*1024)throw new IOException("磁盘剩余不足 2 GB，已停止保存和操作。");
                var frame=await reader.Capture(browser.CoreWebView2,runDirectory,token,captureMode.SelectedIndex);
                if(!active||generation!=epoch)break;
                var decisionTimer=System.Diagnostics.Stopwatch.StartNew();
                reply=await engine.SendAsync(new {command="frame",frame.rgbaPath,frame.pngPath,frame.width,frame.height,frame.observations,frame.capturedAt});
                var decisionMs=decisionTimer.Elapsed.TotalMilliseconds;
                if(!active||generation!=epoch)break;
                // A result arriving late may still contain a valid-looking move: reject it.
                var frameAgeMs=(DateTimeOffset.UtcNow.ToUnixTimeMilliseconds()/1000.0-frame.capturedAt)*1000;
                var stale=frameAgeMs>1200;
                if(stale) {
                    await input.Release();
                    // Bounded evidence survives even when the engine rejects every
                    // frame before its normal scene-change snapshot writer runs.
                    File.Copy(frame.pngPath,Path.Combine(runDirectory,"last-stale.png"),true);
                    await File.WriteAllTextAsync(Path.Combine(runDirectory,"last-stale.json"),
                        JsonSerializer.Serialize(new {frame.capturedAt,frame.timings,frame.capture,frame.observations,frameAgeMs,reply.scene}));
                    status.Text=$"画面处理超时：截图 {frame.timings.captureMs:F0}、转换 {frame.timings.rasterMs:F0}、识别 {frame.timings.recognitionMs:F0}、编码 {frame.timings.encodingMs:F0}、保存 {frame.timings.persistMs:F0}、决策 {decisionMs:F0} 毫秒";
                } else {
                    await input.Apply(reply,()=>active&&generation==epoch,kind=>{
                        if(kind=="reload")browser.CoreWebView2.Reload();
                        else RepaintGame();
                        return Task.CompletedTask;
                    });
                    status.Text=reply.status;
                }
                await File.AppendAllTextAsync(Path.Combine(runDirectory,"decisions.jsonl"),JsonSerializer.Serialize(new {time=DateTimeOffset.UtcNow,frame.capturedAt,frame.timings,frame.capture,decisionMs,frameAgeMs,stale,inputDisposition=stale?"rejected-stale":active&&generation==epoch?"applied":"interrupted",reply})+"\n");
                // If IPC/evidence writing crossed the deadline after a UI
                // transition was proposed, its controller state is speculative.
                // Stop rather than wait for an input the host never delivered.
                if(stale&&StaleInputPolicy.RequiresStop(reply)) {
                    await Stop("操作因画面过期未发送；已停止，避免等待未执行的界面操作");break;
                }
                if(!reply.active){await Stop(reply.status);break;}
                await Task.Delay(180,token);
            }
        }catch(OperationCanceledException){}catch(Exception e){if(generation==epoch)await Stop("自动操作失败："+e.Message);}
    }
    private void RepaintGame() {
        // Hiding WebView2 triggers the game's visibility pause. Repaint the
        // existing native surface without changing visibility, focus or viewport.
        const uint invalidate=0x0001,allChildren=0x0080,updateNow=0x0100;
        var hwnd=new WindowInteropHelper(this).Handle;
        if(hwnd==0||!RedrawWindow(hwnd,0,0,invalidate|allChildren|updateNow))
            throw new IOException("游戏画面重绘失败，已停止。");
    }
    [DllImport("user32.dll")]
    [return:MarshalAs(UnmanagedType.Bool)]
    private static extern bool RedrawWindow(nint hwnd,nint updateRect,nint updateRegion,uint flags);
    private async Task Stop(string reason) {
        diagnosticRun?.Cancel();
        active=false;epoch++;run?.Cancel();engine?.Dispose();engine=null;
        bool? releaseCommandsCompleted=null;string? releaseError=null;int[]? heldKeysBeforeRelease=null;
        if(input!=null)try{heldKeysBeforeRelease=await input.ReleaseWithSnapshot();releaseCommandsCompleted=true;}catch(Exception e){releaseCommandsCompleted=false;releaseError=e.Message;}
        if(!string.IsNullOrEmpty(runDirectory))try {
            await File.AppendAllTextAsync(Path.Combine(runDirectory,"stop-events.jsonl"),JsonSerializer.Serialize(new {
                time=DateTimeOffset.UtcNow,reason,heldKeysBeforeRelease,releaseCommandsCompleted,releaseError,
                note="Command completion is not independent proof of in-game movement stopping."
            })+"\n");
        }catch(Exception e){reason+="；停止记录保存失败："+e.Message;}
        start.IsEnabled=initialized&&diagnosticRun==null;stop.IsEnabled=false;stage.IsEnabled=true;difficultyButton.IsEnabled=true;
        captureMode.IsEnabled=diagnosticRun==null;compareCapture.IsEnabled=initialized&&diagnosticRun==null;status.Text=reason;
    }
    private async Task CompareCapture() {
        if(diagnosticRun!=null||!initialized||configuringCapture)return;
        await Stop("准备截图性能对比…");
        using var cancellation=new CancellationTokenSource();diagnosticRun=cancellation;
        start.IsEnabled=false;diagnose.IsEnabled=false;captureMode.IsEnabled=false;compareCapture.IsEnabled=false;stop.IsEnabled=true;
        try {
            await VerifyCaptureViewport();
            status.Text="正在比较原生无损截图；不操作游戏。请保持暂停画面，可点停止取消。";
            var version=await File.ReadAllTextAsync(Path.Combine(AppContext.BaseDirectory,"build-version.txt"));
            var output=await ScreenshotCapture.Compare(browser.CoreWebView2,root,version,cancellation.Token,captureMode.SelectedIndex==3?this:null,browser);
            status.Text="截图性能对比已保存："+output;
            System.Diagnostics.Process.Start(new System.Diagnostics.ProcessStartInfo(output){UseShellExecute=true});
        }catch(OperationCanceledException){status.Text="截图对比已取消，完成的样本已保留。";}
        catch(Exception e){status.Text="截图对比失败："+e.Message;}
        finally {diagnosticRun=null;start.IsEnabled=initialized;diagnose.IsEnabled=true;captureMode.IsEnabled=true;compareCapture.IsEnabled=true;stop.IsEnabled=false;}
    }
    private async Task Diagnose() {
        if(diagnosticRun!=null||!diagnose.IsEnabled)return;
        diagnose.IsEnabled=false;
        await Stop("准备识别诊断…");
        using var cancellation=new CancellationTokenSource();diagnosticRun=cancellation;
        start.IsEnabled=false;diagnose.IsEnabled=false;captureMode.IsEnabled=false;compareCapture.IsEnabled=false;stop.IsEnabled=true;
        try {
            var runsPath=Path.Combine(root,"runs");
            var latest=Directory.Exists(runsPath)?Directory.GetDirectories(runsPath).OrderByDescending(x=>x).FirstOrDefault():null;
            if(latest==null)throw new IOException("尚无截图，请先运行助手并保存记录。");
            var picker=new Microsoft.Win32.OpenFileDialog{Title="选择要诊断的运行截图",InitialDirectory=latest,FileName="current.png",Filter="运行截图 (*.png)|*.png",CheckFileExists=true};
            if(picker.ShowDialog(this)!=true){status.Text="识别诊断已取消。";return;}
            var source=picker.FileName;
            status.Text="正在对所选截图比较完整、灰度、分区和局部识别；不会操作游戏，可点停止取消。";
            var version=await File.ReadAllTextAsync(Path.Combine(AppContext.BaseDirectory,"build-version.txt"));
            var output=await OcrDiagnostic.Run(source,version,cancellation.Token);
            status.Text="识别诊断已保存："+output;
        }catch(OperationCanceledException){status.Text="识别诊断已取消，已完成的样本保留。";}
        catch(Exception e){status.Text="识别诊断失败："+e.Message;}
        finally {diagnosticRun=null;start.IsEnabled=initialized;diagnose.IsEnabled=true;captureMode.IsEnabled=true;compareCapture.IsEnabled=true;stop.IsEnabled=false;}
    }
    private void EditDifficulty() {
        if(active)return;
        var dialog=new Window{Title="出征系数",Owner=this,SizeToContent=SizeToContent.WidthAndHeight,ResizeMode=ResizeMode.NoResize,WindowStartupLocation=WindowStartupLocation.CenterOwner};
        var panel=new StackPanel{Margin=new Thickness(16)};string[] labels=["敌人数量","敌人伤害","敌人血量","敌人速度","事件数量"];int[] max=[350,175,250,175,250];
        var inputs=new ComboBox[5];
        for(int i=0;i<5;i++) {panel.Children.Add(new TextBlock{Text=labels[i]});inputs[i]=new ComboBox{ItemsSource=Enumerable.Range(0,(max[i]-100)/25+1).Select(x=>100+x*25),SelectedItem=difficulty[i],Width=200,Margin=new Thickness(0,4,0,8)};panel.Children.Add(inputs[i]);}
        var save=new Button{Content="保存"};save.Click+=(_,_)=>{difficulty=inputs.Select(x=>(int)x.SelectedItem).ToArray();SaveSettings();dialog.Close();};panel.Children.Add(save);dialog.Content=panel;dialog.ShowDialog();
    }
    private void SaveSettings()=>File.WriteAllText(Path.Combine(root,"settings.json"),JsonSerializer.Serialize(new Settings(stage.SelectedItem?.ToString()??stages[0],difficulty,mute.IsChecked==true,captureMode.SelectedIndex)));
    private void LoadSettings() {
        try {var s=JsonSerializer.Deserialize<Settings>(File.ReadAllText(Path.Combine(root,"settings.json")));if(s==null)return;
            if(stages.Contains(s.Stage))stage.SelectedItem=s.Stage;
            int[] max=[350,175,250,175,250];if(s.Difficulty.Length==5&&s.Difficulty.Select((x,i)=>x>=100&&x<=max[i]&&x%25==0).All(x=>x))difficulty=s.Difficulty;
            mute.IsChecked=s.Muted;
            captureMode.SelectedIndex=s.CaptureMode>=0&&s.CaptureMode<ScreenshotCapture.Modes.Length?s.CaptureMode:0;
        }catch(IOException){}catch(JsonException){}
    }
    private sealed record Settings(string Stage,int[] Difficulty,bool Muted,int CaptureMode=0);
}
