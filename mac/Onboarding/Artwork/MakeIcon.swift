import AppKit
import SwiftUI

@main @MainActor
struct MakeIcon {
    static func main() throws {
        _ = NSApplication.shared
        let folder = URL(fileURLWithPath: CommandLine.arguments[1])
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let icon = ZStack {
            RoundedRectangle(cornerRadius: 182, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [.white, .init(red: 1, green: 0.94, blue: 0.83)],
                        startPoint: .top, endPoint: .bottom)
                )
                .frame(width: 824, height: 824)
                .shadow(color: .black.opacity(0.19), radius: 11, y: 12)
            PortfolioArt(opened: false).scaleEffect(2.83).offset(y: -14)
        }.frame(width: 1024, height: 1024)
        let renderer = ImageRenderer(content: icon)
        for size in [16, 32, 128, 256, 512] {
            for factor in [1, 2] {
                renderer.scale = CGFloat(size * factor) / 1024
                guard let image = renderer.cgImage else { throw CocoaError(.fileWriteUnknown) }
                let rep = NSBitmapImageRep(cgImage: image)
                let name = "icon_\(size)x\(size)" + (factor == 2 ? "@2x" : "") + ".png"
                guard let png = rep.representation(using: .png, properties: [:]) else {
                    throw CocoaError(.fileWriteUnknown)
                }
                try png.write(to: folder.appendingPathComponent(name))
            }
        }
    }
}
