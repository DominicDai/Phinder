import AppKit
let dir = URL(fileURLWithPath: ".build/Phinder.iconset")
try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
for size in [16,32,128,256,512] {
    for scale in 1...2 {
        let n = size*scale
        let bitmap = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:n,pixelsHigh:n,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep:bitmap)
        let ctx = NSGraphicsContext.current!.cgContext
        ctx.scaleBy(x:CGFloat(n)/1024,y:CGFloat(n)/1024)
        func color(_ hex:Int)->NSColor {
            NSColor(srgbRed:CGFloat(hex>>16)/255, green:CGFloat(hex>>8&255)/255, blue:CGFloat(hex&255)/255,alpha:1)
        }
        func box(_ x:Int,_ y:Int,_ w:Int,_ h:Int,_ radius:CGFloat,_ top:Int,_ bottom:Int) {
            let path = NSBezierPath(roundedRect:NSRect(x:x,y:y,width:w,height:h),xRadius:radius,yRadius:radius)
            NSGradient(starting:color(top),ending:color(bottom))!.draw(in:path,angle:-90)
        }
        box(60,60,904,904,210,0x184480,0x091b40)
        box(157,290,340,478,72,0x77efff,0x347cfb)
        box(157,253,710,444,72,0x78deff,0x2051da)
        box(157,220,710,429,72,0x42bbff,0x1540cc)
        let p = NSBezierPath()
        p.move(to:NSPoint(x:395,y:305))
        p.line(to:NSPoint(x:395,y:706))
        p.line(to:NSPoint(x:532,y:706))
        p.appendArc(withCenter:NSPoint(x:532,y:562),radius:144,startAngle:90,endAngle:-90,clockwise:true)
        p.line(to:NSPoint(x:395,y:418))
        p.lineWidth = 88
        p.lineCapStyle = .round
        p.lineJoinStyle = .round
        NSColor.white.setStroke()
        p.stroke()
        color(0x092962).setFill()
        NSBezierPath(ovalIn:NSRect(x:467,y:496,width:132,height:132)).fill()
        color(0x97faff).setFill()
        NSBezierPath(ovalIn:NSRect(x:537,y:562,width:38,height:38)).fill()
        NSGraphicsContext.restoreGraphicsState()
        try bitmap.representation(using:.png,properties:[:])!.write(to:dir.appendingPathComponent("icon_\(size)x\(size)\(scale==2 ? "@2x":"").png"))
    }
}
// Pack modern PNG representations directly so builds also work without iconservices.
func length(_ n:Int)->Data { withUnsafeBytes(of:UInt32(n).bigEndian){Data($0)} }
var body = Data()
for (size,code) in [(16,"icp4"),(32,"icp5"),(64,"icp6"),(128,"ic07"),(256,"ic08"),(512,"ic09"),(1024,"ic10")] {
    let base = size == 64 || size == 1024 ? size/2 : size
    let data = try Data(contentsOf:dir.appendingPathComponent("icon_\(base)x\(base)\(base == size ? "" : "@2x").png"))
    body += Data(code.utf8) + length(data.count+8) + data
}
try (Data("icns".utf8) + length(body.count+8) + body).write(to:URL(fileURLWithPath:".build/Phinder.app/Contents/Resources/Phinder.icns"))
