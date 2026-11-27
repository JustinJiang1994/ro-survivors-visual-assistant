using System.Text.RegularExpressions;
using Windows.Media.Ocr;

namespace ROSurvivors.Windows;

internal static class OcrReadings {
    public static Observation[] Read(OcrResult result,int width,int height,int fullWidth,int fullHeight,int left=0,int top=0) {
        var readings=new List<Observation>();
        foreach(var line in result.Lines) {
            var groups=new List<List<OcrWord>>();List<OcrWord> group=[];
            foreach(var word in line.Words.OrderBy(w=>w.BoundingRect.X)) {
                if(group.Count>0&&word.BoundingRect.X-group[^1].BoundingRect.Right>fullWidth*.035){groups.Add(group);group=[];}
                group.Add(word);
            }
            if(group.Count>0)groups.Add(group);
            foreach(var words in groups) {
                var boxes=words.Select(w=>OcrGeometry.Restore(w.BoundingRect.X,w.BoundingRect.Y,
                    w.BoundingRect.Width,w.BoundingRect.Height,width,height,result.TextAngle)).ToArray();
                var x=boxes.Min(b=>b.X);var y=boxes.Min(b=>b.Y);
                var right=boxes.Max(b=>b.X+b.Width);var bottom=boxes.Max(b=>b.Y+b.Height);
                var text=Regex.Replace(string.Join(" ",words.Select(w=>w.Text)),@"(?<=[\p{IsCJKUnifiedIdeographs}])\s+(?=[\p{IsCJKUnifiedIdeographs}])","");
                readings.Add(new(text,1,(left+x)/fullWidth,1-(top+bottom)/fullHeight,(right-x)/fullWidth,(bottom-y)/fullHeight));
            }
        }
        return readings.ToArray();
    }
}
