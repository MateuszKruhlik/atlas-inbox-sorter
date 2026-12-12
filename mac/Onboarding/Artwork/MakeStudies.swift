import AppKit
import SwiftUI

/// The examples are compiled once from original sources. No rendering, model or network at launch.
@main @MainActor
struct MakeStudies {
    static func main() throws {
        _ = NSApplication.shared
        let photos = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        let out = URL(fileURLWithPath: CommandLine.arguments[2], isDirectory: true)

        func photograph(_ name: String) throws -> Image {
            let url = photos.appendingPathComponent(name + ".png")
            guard let source = NSImage(contentsOf: url) else { throw CocoaError(.fileReadCorruptFile) }
            return Image(nsImage: source).resizable().interpolation(.high)
        }

        func emit(_ name: String, _ artwork: some View) throws {
            let view = artwork.frame(width: 720, height: 480).clipped().environment(\.colorScheme, .light)
            let renderer = ImageRenderer(content: view)
            renderer.isOpaque = true
            for (scale, suffix) in [(2.0, ""), (0.5, "-small")] {
                renderer.scale = scale
                guard let image = renderer.cgImage, image.width == Int(720 * scale),
                    image.height == Int(480 * scale)
                else { throw CocoaError(.coderValueNotFound) }
                let bitmap = NSBitmapImageRep(cgImage: image)
                guard let jpeg = bitmap.representation(using: .jpeg, properties: [.compressionFactor: 0.94])
                else { throw CocoaError(.fileWriteUnknown) }
                try jpeg.write(to: out.appendingPathComponent("study-\(name)\(suffix).jpg"), options: .atomic)
            }
        }
        try emit("type", StudioStudy(photo: photograph("type")))
        try emit("dial", photograph("dial"))
        try emit("object", photograph("object"))
        try emit("cover", PairingStudy(photo: photograph("cover")))
        try emit("letters", SpecimenStudy())
        try emit("layout", PaletteStudy())
        try emit("grid", PosterStudy())
        try emit("phone", ActivityStudy())
        try emit("wave", AudioStudy())
        print("Created 9 studies · 1440 × 960 · 9 thumbnails · 360 × 240")
    }
}
