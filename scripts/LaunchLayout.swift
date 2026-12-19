import SwiftUI

@main struct ExportLaunchLayout {
    @MainActor static func main() throws {
        let folder = URL(fileURLWithPath:CommandLine.arguments[1])
        for scale in [2,3] {
            let badge = UIImage(contentsOfFile:folder.appendingPathComponent("BadgeRuby.imageset/Ruby-\(scale).png").path)!
            let view = VStack(spacing:20) {
                ZStack {
                    Circle().stroke(Color.gray.opacity(0.20),lineWidth:1)
                    Circle().inset(by:10).stroke(Color.gray.opacity(0.12),lineWidth:1)
                    Image(uiImage:badge).resizable().scaledToFill().frame(width:96,height:96)
                        .clipShape(RoundedRectangle(cornerRadius:21.6,style:.continuous))
                        .shadow(color:.black.opacity(0.11),radius:7.2,y:3.8)
                }.frame(width:166,height:166)
                Color.clear.frame(height:84)
            }.frame(width:196,height:282)
            let renderer = ImageRenderer(content:view)
            renderer.scale = CGFloat(scale)
            let file = folder.appendingPathComponent("LaunchSymbol.imageset/Frame-\(scale).png")
            try renderer.uiImage!.pngData()!.write(to:file)
        }
    }
}
