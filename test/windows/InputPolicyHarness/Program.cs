using ROSurvivors.Windows;

ActionMessage Action(string kind,int? key=null)=>new(kind,key,null,null,null,null);
Reply Reply(params ActionMessage[] actions)=>new(true,"test","battle",actions,[],1.2,"test");
void Check(bool condition,string message) {if(!condition)throw new Exception(message);}
// Transcribed last reply from f503922 run 20261130-162904-151, 08:30:40Z:
// age=1218.9999 ms, scene=battle, keyDown=1, keys=[1], leaseSeconds=1.2.
var actual=Reply(Action("keyDown",1)) with {keys=[1]};
Check(!StaleInputPolicy.RequiresStop(actual),"Rejected S movement must release and await a fresh frame, not terminate");
foreach(var key in new[]{0,1,2,13}) {
    Check(!StaleInputPolicy.RequiresStop(Reply(Action("release"),Action("keyUp",key),Action("keyDown",key)) with {keys=[key]}),"WASD-only reply must remain recoverable");
}
foreach(var key in new[]{7,8,18,19,20,49,53,999}) {
    Check(StaleInputPolicy.RequiresStop(Reply(Action("keyDown",key))),"Undelivered UI shortcut must stop");
    Check(StaleInputPolicy.RequiresStop(Reply(Action("keyUp",key))),"UI key release is not movement");
}
foreach(var kind in new[]{"click","drag","reload","redraw","unknown"})
    Check(StaleInputPolicy.RequiresStop(Reply(Action("keyDown",1),Action(kind))),"Mixed movement and UI transition must stop");
Check(StaleInputPolicy.RequiresStop(Reply(Action("keyDown"))),"Missing key must not enter movement recovery");
Check(StaleInputPolicy.RequiresStop(Reply() with {keys=[49]}),"Desired UI key must not enter movement recovery");
Check(!StaleInputPolicy.RequiresStop(Reply(Action("release"))),"Release-only reply can await fresh frame");
Console.WriteLine("Stale input: real Wuying movement, WASD recovery, UI shortcuts, mixed actions and malformed keys passed");
