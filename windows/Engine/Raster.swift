import Foundation
// The shared vision code needs RGBA scaling and cropping only. No Apple APIs.
struct CGImage {
    let width:Int
    let height:Int
    let bytes:[UInt8] // top-down, RGBA8, premultiplied
    func cropping(to rect:CGRect)->CGImage? {
        let x=max(0,Int(rect.minX)), y=max(0,Int(rect.minY))
        let w=min(width-x,Int(rect.width)), h=min(height-y,Int(rect.height))
        guard w>0,h>0 else {return nil}
        var result=[UInt8]();result.reserveCapacity(w*h*4)
        for row in y..<y+h {result.append(contentsOf:bytes[((row*width+x)*4)..<((row*width+x+w)*4)])}
        return CGImage(width:w,height:h,bytes:result)
    }
}
enum CGImageAlphaInfo:UInt32 {case premultipliedLast=1}
func CGColorSpaceCreateDeviceRGB()->Int {0}
enum RasterQuality {case none,low,medium,high}
final class CGContext {
    let data:UnsafeMutableRawPointer;let width:Int;let height:Int;let stride:Int
    var interpolationQuality=RasterQuality.low
    init?(data:UnsafeMutableRawPointer?,width:Int,height:Int,bitsPerComponent:Int,bytesPerRow:Int,space:Int,bitmapInfo:UInt32) {
        guard let data,width>0,height>0,bitsPerComponent==8,bytesPerRow>=width*4 else {return nil}
        self.data=data;self.width=width;self.height=height;self.stride=bytesPerRow
    }
    func draw(_ image:CGImage,in rect:CGRect) {
        let target=data.assumingMemoryBound(to:UInt8.self)
        if interpolationQuality != .none {
            func weights(_ source:Int,_ target:Int,phase:Double)->[[(Int,Double)]] {
                let scale=max(1,Double(source)/Double(target))
                func cubic(_ d:Double)->Double {
                    let x=abs(d)
                    if x<1 {return 1.5*x*x*x-2.5*x*x+1}
                    if x<2 {return -0.5*x*x*x+2.5*x*x-4*x+2}
                    return 0
                }
                return (0..<target).map { i in
                    let center=(Double(i)+0.5)*Double(source)/Double(target)-0.5+(scale-1)*phase
                    var values=[(Int,Double)]();var sum=0.0
                    for j in Int(ceil(center-2*scale))...Int(floor(center+2*scale)) {
                        let d=(Double(j)-center)/scale
                        let weight=cubic(d)
                        values.append((max(0,min(source-1,j)),weight));sum+=weight
                    }
                    return values.map {($0.0,$0.1/sum)}
                }
            }
            // Match the calibrated high-quality minimap sampling phase across
            // Quartz's bottom-up raster and this top-down RGBA buffer.
            let wx=weights(image.width,width,phase:0.375),wy=weights(image.height,height,phase:-0.375)
            var horizontal=[Double](repeating:0,count:width*image.height*4)
            for y in 0..<image.height {for x in 0..<width {for c in 0..<4 {
                var value=0.0
                for (sx,w) in wx[x] {value+=Double(image.bytes[(y*image.width+sx)*4+c])*w}
                horizontal[(y*width+x)*4+c]=value
            }}}
            for y in 0..<height {for x in 0..<width {for c in 0..<4 {
                var value=0.0
                for (sy,w) in wy[y] {value+=horizontal[(sy*width+x)*4+c]*w}
                target[y*stride+x*4+c]=UInt8(max(0,min(255,value.rounded())))
            }}}
            return
        }
        // Area resampling preserves thin gold rims and tiny minimap glyphs
        // when shrinking a 2x screenshot; point bilinear sampling drops them.
        let scaleX=Double(image.width)/Double(width),scaleY=Double(image.height)/Double(height)
        for y in 0..<height {
            let top=Double(y)*scaleY,bottom=Double(y+1)*scaleY
            for x in 0..<width {
                let left=Double(x)*scaleX,right=Double(x+1)*scaleX
                var sums=[Double](repeating:0,count:4)
                for sy in Int(top)..<min(image.height,Int(ceil(bottom))) {
                    let wy=min(bottom,Double(sy+1))-max(top,Double(sy))
                    for sx in Int(left)..<min(image.width,Int(ceil(right))) {
                        let weight=wy*(min(right,Double(sx+1))-max(left,Double(sx)))
                        let index=(sy*image.width+sx)*4
                        for c in 0..<4 {sums[c]+=Double(image.bytes[index+c])*weight}
                    }
                }
                for c in 0..<4 {target[y*stride+x*4+c]=UInt8(max(0,min(255,(sums[c]/(scaleX*scaleY)).rounded())))}
            }
        }
    }
}
struct CGPoint {let x:Double;let y:Double}
struct CGRect {
    let minX:Double;let minY:Double;let width:Double;let height:Double
    var maxX:Double {minX+width};var maxY:Double {minY+height}
    init(x:Double,y:Double,width:Double,height:Double) {minX=x;minY=y;self.width=width;self.height=height}
    init(x:Int,y:Int,width:Int,height:Int) {self.init(x:Double(x),y:Double(y),width:Double(width),height:Double(height))}
    func contains(_ p:CGPoint)->Bool {p.x>=minX && p.x<=maxX && p.y>=minY && p.y<=maxY}
    func union(_ r:CGRect)->CGRect {let x=min(minX,r.minX),y=min(minY,r.minY);return CGRect(x:x,y:y,width:max(maxX,r.maxX)-x,height:max(maxY,r.maxY)-y)}
    func insetBy(dx:Double,dy:Double)->CGRect {CGRect(x:minX+dx,y:minY+dy,width:width-2*dx,height:height-2*dy)}
    func intersection(_ r:CGRect)->CGRect {let x=max(minX,r.minX),y=max(minY,r.minY);return CGRect(x:x,y:y,width:max(0,min(maxX,r.maxX)-x),height:max(0,min(maxY,r.maxY)-y))}
}
