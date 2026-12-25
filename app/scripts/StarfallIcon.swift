import AppKit
import SwiftUI

// Build together with the shared StarfallGeometry.swift file.
@main struct RenderStarfall {
    @MainActor static func main() throws {
        let dir = URL(fileURLWithPath: CommandLine.arguments[1])
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        for side in [16, 32, 128, 256, 512] {
            for factor in [1,2] {
                let n = side * factor
                let rep = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:n,pixelsHigh:n,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
                let c = NSGraphicsContext(bitmapImageRep:rep)!.cgContext
                c.translateBy(x:0,y:CGFloat(n))
                c.scaleBy(x:CGFloat(n)/512,y:-CGFloat(n)/512)
                func rgb(_ h:Int)->CGColor { CGColor(red:CGFloat(h>>16)/255, green:CGFloat((h>>8)&255)/255, blue:CGFloat(h&255)/255, alpha:1) }
                func paint(_ path: CGPath, _ shades:[Int],_ a:CGPoint,_ b:CGPoint) {
                    c.saveGState();c.addPath(path);c.clip()
                    let g = CGGradient(colorsSpace:CGColorSpaceCreateDeviceRGB(),colors:shades.map(rgb) as CFArray,locations:nil)!
                    c.drawLinearGradient(g,start:a,end:b,options:[.drawsBeforeStartLocation,.drawsAfterEndLocation]);c.restoreGState()
                }
                let base = RoundedRectangle(cornerRadius:100,style:.continuous).path(in:CGRect(x:45,y:45,width:422,height:422)).cgPath
                c.setShadow(offset:CGSize(width:0,height:-6),blur:12,color:CGColor(gray:0,alpha:0.32))
                c.setFillColor(rgb(0x101438));c.addPath(base);c.fillPath()
                c.setShadow(offset:.zero,blur:0,color:nil)
                paint(base,[0x416EDF,0x162862,0x080E35,0x251468,0x7241E2],CGPoint(x:80,y:40),CGPoint(x:436,y:469))
                c.addPath(base);c.setStrokeColor(CGColor(gray:1,alpha:0.36));c.setLineWidth(3);c.strokePath()
                let scale:CGFloat = 13
                let drop = DropShape().path(in:CGRect(x:76,y:67,width:28*scale,height:28*scale)).cgPath
                paint(drop,[0x51EFFF,0x008AFF,0x223BE7,0x4C1BEE,0xAF27FE],CGPoint(x:115,y:105),CGPoint(x:330,y:396))
                c.setShadow(offset:.zero,blur:13,color:rgb(0x579DFF))
                c.addPath(drop);c.setStrokeColor(rgb(0xEEFAFF));c.setLineWidth(n<=32 ? 12:6);c.setLineJoin(.round);c.strokePath()
                let star = StarfallSpark().path(in:CGRect(x:232,y:216,width:130,height:170)).cgPath
                c.setShadow(offset:.zero,blur:16,color:rgb(0xEBA9FF))
                c.addPath(star);c.setFillColor(rgb(0xFFFFFF));c.fillPath()
                let name = "icon_\(side)x\(side)" + (factor==2 ? "@2x":"") + ".png"
                try rep.representation(using:.png,properties:[:])!.write(to:dir.appendingPathComponent(name))
            }
        }
    }
}
