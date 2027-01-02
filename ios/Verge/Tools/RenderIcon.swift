// From ios/Verge on macOS:
// swiftc Sources/DesignSystem/VergeMark.swift Tools/RenderIcon.swift -o "$TMPDIR/render-verge"
// "$TMPDIR/render-verge" Resources/Assets.xcassets/AppIcon.appiconset/AppIcon-1024.png
import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

@main
struct RenderIcon {
    static func main() throws {
        let edge = 1024
        let side = CGFloat(edge)
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        let cg = CGContext(data: nil, width: edge, height: edge, bitsPerComponent: 8, bytesPerRow: 0,
                           space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        cg.translateBy(x: 0, y: side)
        cg.scaleBy(x: 1, y: -1)
        let paper = CGGradient(colorsSpace: space, colors: [
            CGColor(red: 1, green: 0.992, blue: 0.959, alpha: 1),
            CGColor(red: 0.987, green: 0.958, blue: 0.913, alpha: 1),
            CGColor(red: 0.924, green: 0.867, blue: 0.787, alpha: 1)
        ] as CFArray, locations: nil)!
        let light = CGPoint(x: side * 0.34, y: side * 0.19)
        cg.drawRadialGradient(paper, startCenter: light, startRadius: 0, endCenter: light, endRadius: side,
                              options: .drawsAfterEndLocation)
        cg.translateBy(x: side * 0.11, y: side * 0.11)
        cg.setShadow(offset: CGSize(width: 0, height: -14), blur: 28,
                     color: CGColor(red: 0.24, green: 0.12, blue: 0.05, alpha: 0.15))
        cg.beginTransparencyLayer(auxiliaryInfo: nil)
        VergeSymbol.draw(in: cg, size: side * 0.78)
        cg.endTransparencyLayer()
        let url = URL(fileURLWithPath: CommandLine.arguments[1])
        let file = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(file, cg.makeImage()!, nil)
        guard CGImageDestinationFinalize(file) else { throw CocoaError(.fileWriteUnknown) }
    }
}
