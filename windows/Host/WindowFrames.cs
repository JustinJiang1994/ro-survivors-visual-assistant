using System.Diagnostics;
using System.Runtime.InteropServices;
using System.Runtime.InteropServices.WindowsRuntime;
using System.Windows;
using System.Windows.Interop;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using Microsoft.Web.WebView2.Wpf;
using Windows.Graphics.Capture;
using Windows.Graphics.DirectX;
using Windows.Graphics.DirectX.Direct3D11;
using Windows.Graphics.Imaging;

namespace ROSurvivors.Windows;

// Capture only this application's window. No desktop pixels, DOM or game state.
// Raw BGRA avoids Chromium PNG encoding, Base64 transport and PNG decoding.
internal sealed class WindowFrames : IDisposable {
    private readonly nint hwnd;
    private readonly IDirect3DDevice device;
    private readonly Direct3D11CaptureFramePool pool;
    private readonly GraphicsCaptureSession session;
    private readonly object gate=new();
    private TaskCompletionSource<Direct3D11CaptureFrame>? pending;
    private bool disposed;

    public WindowFrames(Window window) {
        if(!GraphicsCaptureSession.IsSupported())throw new NotSupportedException("Windows Graphics Capture unavailable");
        hwnd=new WindowInteropHelper(window).Handle;
        var item=CreateItem(hwnd);
        device=CreateDevice();
        try {
            pool=Direct3D11CaptureFramePool.CreateFreeThreaded(device,DirectXPixelFormat.B8G8R8A8UIntNormalized,2,item.Size);
            try {
                session=pool.CreateCaptureSession(item);
                try {
                    session.IsCursorCaptureEnabled=false;
                    pool.FrameArrived+=OnFrame;
                    session.StartCapture();
                }catch {session.Dispose();throw;}
            }catch {pool.Dispose();throw;}
        }catch {device.Dispose();throw;}
    }

    private void OnFrame(Direct3D11CaptureFramePool sender,object args) {
        lock(gate) {
            if(disposed)return;
            try {
                var frame=sender.TryGetNextFrame();
                if(frame==null)return;
                // Never retain an unrequested frame: each request waits for a new one.
                if(pending==null || !pending.TrySetResult(frame))frame.Dispose();
                pending=null;
            }catch(Exception e){pending?.TrySetException(e);pending=null;}
        }
    }

    public async Task<(BitmapSource image,double capturedAt)> Capture(WebView2 browser,CancellationToken token) {
        var requestedAt=DateTimeOffset.UtcNow.ToUnixTimeMilliseconds()/1000.0;
        var completion=new TaskCompletionSource<Direct3D11CaptureFrame>(TaskCreationOptions.RunContinuationsAsynchronously);
        lock(gate) {
            ObjectDisposedException.ThrowIf(disposed,this);
            if(pending!=null)throw new InvalidOperationException("Concurrent capture");
            // Flush frames already queued before the request, including a final static frame.
            while(pool.TryGetNextFrame() is { } old)old.Dispose();
            pending=completion;
        }
        using var timeout=CancellationTokenSource.CreateLinkedTokenSource(token);
        timeout.CancelAfter(TimeSpan.FromSeconds(2));
        using var registration=timeout.Token.Register(()=>completion.TrySetCanceled(timeout.Token));
        Direct3D11CaptureFrame frame;
        try {frame=await completion.Task;}
        catch(OperationCanceledException) when(!token.IsCancellationRequested) {throw new TimeoutException("Window frame timed out");}
        finally {lock(gate){if(ReferenceEquals(pending,completion))pending=null;}}
        using(frame) {
            token.ThrowIfCancellationRequested();
            // SystemRelativeTime is QPC time. Include queued-frame age in the existing
            // 1.2s guard; never pretend an old frame was captured after readback/OCR.
            // Read the native frame timestamp first, then sample QPC. Retain both
            // values on failure so negative age and a delayed frame are distinguishable.
            var frameTicks=frame.SystemRelativeTime.Ticks;
            var qpc=Stopwatch.GetTimestamp();
            var age=qpc/(double)Stopwatch.Frequency-frameTicks/(double)TimeSpan.TicksPerSecond;
            // Wuying returned a frame timestamp 20.28ms ahead of QPC. Wait for
            // a small lead to elapse, rather than disabling WGC for the run.
            // Never clamp the age or move capturedAt forward: re-read QPC and
            // retain the original age checks and request-start lower bound.
            var timestampWait=Stopwatch.StartNew();
            while(age<0 && age>=-0.1 && timestampWait.ElapsedMilliseconds<150) {
                // A single fractional-millisecond delay can wake slightly early
                // on Windows: Wuying still reported -0.093ms after that delay.
                // Wait again against the same native timestamp, with an integer
                // delay and a strict bound. Never relabel a future frame as fresh.
                await Task.Delay(Math.Max(10,(int)Math.Ceiling(-age*1000)+2),token);
                qpc=Stopwatch.GetTimestamp();
                age=qpc/(double)Stopwatch.Frequency-frameTicks/(double)TimeSpan.TicksPerSecond;
            }
            if(age<0 || age>2)throw new InvalidOperationException(FormattableString.Invariant(
                $"Invalid window frame timestamp: ageSeconds={age:R}, frameTicks={frameTicks}, qpc={qpc}, frequency={Stopwatch.Frequency}, requestElapsedMs={(DateTimeOffset.UtcNow.ToUnixTimeMilliseconds()/1000.0-requestedAt)*1000:R}"));
            var capturedAt=Math.Min(requestedAt,DateTimeOffset.UtcNow.ToUnixTimeMilliseconds()/1000.0-age);
            Marshal.ThrowExceptionForHR(DwmGetWindowAttribute(hwnd,9,out var bounds,Marshal.SizeOf<NativeRect>()));
            if(Math.Abs(frame.ContentSize.Width-(bounds.right-bounds.left))>2 || Math.Abs(frame.ContentSize.Height-(bounds.bottom-bounds.top))>2)
                throw new InvalidOperationException($"Window frame size changed: frame={frame.ContentSize.Width}x{frame.ContentSize.Height}, bounds={bounds.left},{bounds.top},{bounds.right},{bounds.bottom}");
            var top=browser.PointToScreen(new Point(0,0));
            var bottom=browser.PointToScreen(new Point(browser.ActualWidth,browser.ActualHeight));
            var crop=new Int32Rect((int)Math.Round(top.X-bounds.left),(int)Math.Round(top.Y-bounds.top),
                (int)Math.Round(bottom.X-top.X),(int)Math.Round(bottom.Y-top.Y));
            if(crop.X<0 || crop.Y<0 || crop.Width<460 || crop.Height<300 || crop.X+crop.Width>frame.ContentSize.Width || crop.Y+crop.Height>frame.ContentSize.Height)
                throw new InvalidOperationException("Game view lies outside captured window");
            using var software=await SoftwareBitmap.CreateCopyFromSurfaceAsync(frame.Surface,BitmapAlphaMode.Premultiplied);
            token.ThrowIfCancellationRequested();
            var pixels=new byte[software.PixelWidth*software.PixelHeight*4];
            software.CopyToBuffer(pixels.AsBuffer());
            var source=BitmapSource.Create(software.PixelWidth,software.PixelHeight,96,96,PixelFormats.Pbgra32,null,pixels,software.PixelWidth*4);
            var image=new CroppedBitmap(source,crop);image.Freeze();
            return(image,capturedAt);
        }
    }

    public void Dispose() {
        lock(gate) {
            if(disposed)return;
            disposed=true;pending?.TrySetException(new ObjectDisposedException(nameof(WindowFrames)));pending=null;
            pool.FrameArrived-=OnFrame;
        }
        session.Dispose();pool.Dispose();device.Dispose();
    }

    private static GraphicsCaptureItem CreateItem(nint hwnd) {
        const string name="Windows.Graphics.Capture.GraphicsCaptureItem";
        Marshal.ThrowExceptionForHR(WindowsCreateString(name,name.Length,out var text));
        nint factory=0,item=0;
        try {
            var iid=new Guid("3628E81B-3CAC-4C60-B7F4-23CE0E0C3356");
            Marshal.ThrowExceptionForHR(RoGetActivationFactory(text,ref iid,out factory));
            var interop=(ICaptureInterop)Marshal.GetObjectForIUnknown(factory);
            try {
                var itemId=new Guid("79C3F95B-31F7-4EC2-A464-632EF5D30760");
                item=interop.CreateForWindow(hwnd,ref itemId);
                return WinRT.MarshalInspectable<GraphicsCaptureItem>.FromAbi(item);
            }finally {Marshal.ReleaseComObject(interop);}
        }finally {if(item!=0)Marshal.Release(item);if(factory!=0)Marshal.Release(factory);WindowsDeleteString(text);}
    }

    private static IDirect3DDevice CreateDevice() {
        // BGRA support; WARP fallback also supports cloud desktops without a GPU.
        var hr=D3D11CreateDevice(0,1,0,0x20,0,0,7,out var native,out _,out var context);
        if(hr<0)hr=D3D11CreateDevice(0,5,0,0x20,0,0,7,out native,out _,out context);
        Marshal.ThrowExceptionForHR(hr);
        nint dxgi=0,wrapped=0;
        try {
            var iid=new Guid("54EC77FA-1377-44E6-8C32-88FD5F44C84C");
            Marshal.ThrowExceptionForHR(Marshal.QueryInterface(native,ref iid,out dxgi));
            Marshal.ThrowExceptionForHR(CreateDirect3D11DeviceFromDXGIDevice(dxgi,out wrapped));
            return WinRT.MarshalInterface<IDirect3DDevice>.FromAbi(wrapped);
        }finally {if(wrapped!=0)Marshal.Release(wrapped);if(dxgi!=0)Marshal.Release(dxgi);if(context!=0)Marshal.Release(context);Marshal.Release(native);}
    }

    [ComImport,Guid("3628E81B-3CAC-4C60-B7F4-23CE0E0C3356"),InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    private interface ICaptureInterop {nint CreateForWindow(nint hwnd,ref Guid iid);nint CreateForMonitor(nint monitor,ref Guid iid);}
    [StructLayout(LayoutKind.Sequential)] private struct NativeRect {public int left,top,right,bottom;}
    [DllImport("dwmapi.dll")] private static extern int DwmGetWindowAttribute(nint hwnd,int attribute,out NativeRect rect,int size);
    [DllImport("combase.dll",CharSet=CharSet.Unicode)] private static extern int WindowsCreateString(string value,int length,out nint text);
    [DllImport("combase.dll")] private static extern int WindowsDeleteString(nint text);
    [DllImport("combase.dll")] private static extern int RoGetActivationFactory(nint name,ref Guid iid,out nint factory);
    [DllImport("d3d11.dll")] private static extern int D3D11CreateDevice(nint adapter,int driver,nint software,uint flags,nint levels,uint levelCount,uint sdk,out nint device,out int level,out nint context);
    [DllImport("d3d11.dll")] private static extern int CreateDirect3D11DeviceFromDXGIDevice(nint dxgi,out nint device);
}
