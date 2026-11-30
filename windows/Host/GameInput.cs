using System.Text.Json;
using Microsoft.Web.WebView2.Core;
namespace ROSurvivors.Windows;
public sealed class GameInput {
    private readonly CoreWebView2 web;
    private readonly HashSet<int> pressed=[];
    private readonly SemaphoreSlim gate=new(1);
    private CancellationTokenSource? lease;
    private static readonly Dictionary<int,(string code,string key,int vk)> keys=new() {
        [0]=("KeyA","a",65),[1]=("KeyS","s",83),[2]=("KeyD","d",68),[13]=("KeyW","w",87),
        [7]=("KeyX","x",88),[8]=("KeyC","c",67),[18]=("Digit1","1",49),[19]=("Digit2","2",50),[20]=("Digit3","3",51),[49]=("Space"," ",32),[53]=("Escape","Escape",27)
    };
    public GameInput(CoreWebView2 web) {this.web=web;}
    private Task Call(string method,object value)=>web.CallDevToolsProtocolMethodAsync(method,JsonSerializer.Serialize(value));
    private async Task Key(int key,bool down) {
        if(!keys.TryGetValue(key,out var k))throw new InvalidOperationException("未知按键："+key);
        await Call("Input.dispatchKeyEvent",new {type=down?"keyDown":"keyUp",code=k.code,key=k.key,windowsVirtualKeyCode=k.vk,nativeVirtualKeyCode=k.vk});
        if(down)pressed.Add(key);else pressed.Remove(key);
    }
    private async Task ReleaseUnsafe() {foreach(var key in pressed.ToArray())await Key(key,false);}
    public async Task Release() {await ReleaseWithSnapshot();}
    public async Task<int[]> ReleaseWithSnapshot() {
        lease?.Cancel();await gate.WaitAsync();
        try{var held=pressed.Order().ToArray();await ReleaseUnsafe();return held;}finally{gate.Release();}
    }
    public async Task Apply(Reply reply,Func<bool> allowed,Func<string,Task> surface) {
        lease?.Cancel();await gate.WaitAsync();
        try {
            foreach(var a in reply.actions) {
                if(!allowed()){await ReleaseUnsafe();return;}
                switch(a.kind) {
                    case "release":await ReleaseUnsafe();break;
                    case "keyDown":await Key(a.key!.Value,true);break;
                    case "keyUp":await Key(a.key!.Value,false);break;
                    case "click": case "drag":
                        var x=Coordinate(a.x,920);var y=Coordinate(a.y,617);
                        var sx=a.kind=="drag"?Coordinate(a.fromX,920):x;var sy=a.kind=="drag"?Coordinate(a.fromY,617):y;
                        await Mouse("mouseMoved",sx,sy,"none",0);
                        await Mouse("mousePressed",sx,sy,"left",1);
                        if(a.kind=="drag")await Mouse("mouseMoved",x,y,"left",1);
                        await Mouse("mouseReleased",x,y,"left",0);break;
                    case "redraw":case "reload":await ReleaseUnsafe();await surface(a.kind);break;
                    default:throw new InvalidOperationException("未知引擎动作："+a.kind);
                }
            }
            if(!allowed()||!reply.active){await ReleaseUnsafe();return;}
            var desired=reply.keys.ToHashSet();
            foreach(var key in pressed.Except(desired).ToArray())await Key(key,false);
            foreach(var key in desired.Except(pressed).ToArray())await Key(key,true);
            if(desired.Count>0) {
                lease=new CancellationTokenSource();var token=lease.Token;
                _=Expire(Math.Clamp(reply.leaseSeconds,0.05,1.2),token);
            }
        } finally{gate.Release();}
    }
    private static double Coordinate(double? value,int size) {
        if(value is null || !double.IsFinite(value.Value)||value<0||value>1)throw new InvalidOperationException("无效点击坐标。");
        return value.Value*size;
    }
    private Task Mouse(string type,double x,double y,string button,int buttons)=>Call("Input.dispatchMouseEvent",new {type,x,y,button,buttons,clickCount=1});
    private async Task Expire(double seconds,CancellationToken token) {
        try {await Task.Delay(TimeSpan.FromSeconds(seconds),token);await gate.WaitAsync(token);
            try {if(!token.IsCancellationRequested)await ReleaseUnsafe();}finally{gate.Release();}
        }catch(OperationCanceledException){}catch(Exception){/* Main capture loop also stops on browser failure. */}
    }
}
