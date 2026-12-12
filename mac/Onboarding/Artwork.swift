import SwiftUI

extension Color {
    static let copper = Color(red: 0.88, green: 0.31, blue: 0.05)
}

// The list uses pre-rendered thumbnails instead of decoding every full-size study.
struct Study: View {
    let id: String
    var thumbnail = false
    var body: some View {
        let name = id == "stamps" ? "stamps" : "study-" + id + (thumbnail ? "-small" : "")
        if let source = Bundle.main.url(forResource: name, withExtension: id == "stamps" ? "png" : "jpg"),
            let image = NSImage(contentsOf: source)
        {
            Image(nsImage: image).resizable().interpolation(.high).scaledToFill().clipped()
                .accessibilityHidden(true)
        } else {
            Image(systemName: "photo").foregroundStyle(.secondary).accessibilityLabel("Brak podglądu")
        }
    }
}

private struct FolderBack: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: 0, y: 20))
        p.addQuadCurve(to: CGPoint(x: 20, y: 0), control: .zero)
        p.addLine(to: CGPoint(x: 78, y: 0))
        p.addCurve(to: CGPoint(x: 121, y: 19), control1: CGPoint(x: 98, y: 0), control2: CGPoint(x: 101, y: 19))
        p.addLine(to: CGPoint(x: r.width - 18, y: 19))
        p.addQuadCurve(to: CGPoint(x: r.width, y: 37), control: CGPoint(x: r.width, y: 19))
        p.addLine(to: CGPoint(x: r.width, y: r.height - 18))
        p.addQuadCurve(to: CGPoint(x: r.width - 18, y: r.height), control: CGPoint(x: r.width, y: r.height))
        p.addLine(to: CGPoint(x: 18, y: r.height))
        p.addQuadCurve(to: CGPoint(x: 0, y: r.height - 18), control: CGPoint(x: 0, y: r.height))
        p.closeSubpath()
        return p
    }
}

struct PortfolioArt: View {
    let opened: Bool
    var completed = false
    private func printCard(_ id: String, angle: Double, x: Double, y: Double) -> some View {
        Study(id: id, thumbnail: true)
            .frame(width: 156, height: 104)
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .padding(5).background(.white, in: .rect(cornerRadius: 13))
            .shadow(color: .black.opacity(0.09), radius: 3, y: 2)
            .shadow(color: .black.opacity(0.14), radius: 14, y: 9)
            .rotationEffect(.degrees(opened ? angle : 0))
            .offset(x: opened ? x : x * 0.15, y: opened ? y : 27)
    }

    var body: some View {
        ZStack {
            Ellipse().fill(Color.copper.opacity(0.25)).blur(radius: 12).frame(width: 231, height: 22).offset(
                y: 112)
            FolderBack()
                .fill(
                    LinearGradient(
                        colors: [Color(red: 1, green: 0.62, blue: 0.12), .copper],
                        startPoint: .topLeading, endPoint: .bottomTrailing)
                )
                .overlay(FolderBack().stroke(.black.opacity(0.08), lineWidth: 0.8))
                .frame(width: 232, height: 159).offset(y: 25)
            printCard("type", angle: -20, x: -99, y: -20)
            printCard("cover", angle: 18, x: 99, y: -19)
            printCard("stamps", angle: -5, x: -1, y: -61)
            ZStack {
                let face = RoundedRectangle(cornerRadius: 19, style: .continuous)
                face.fill(
                    LinearGradient(
                        colors: [
                            Color(red: 1, green: 0.78, blue: 0.24),
                            Color(red: 1, green: 0.58, blue: 0.07),
                            Color(red: 0.98, green: 0.44, blue: 0.025),
                        ],
                        startPoint: .top, endPoint: .bottom)
                )
                .overlay(
                    face.strokeBorder(
                        LinearGradient(
                            colors: [.white.opacity(0.92), .white.opacity(0.02), .orange],
                            startPoint: .top, endPoint: .bottom), lineWidth: 1.6))
                Image(systemName: completed ? "checkmark" : "plus")
                    .font(.system(size: 48, weight: .heavy, design: .rounded))
                    .foregroundStyle(
                        LinearGradient(
                            colors: [.white, .init(red: 1, green: 0.93, blue: 0.78)],
                            startPoint: .top, endPoint: .bottom)
                    )
                    .shadow(color: .copper, radius: 0.5, y: 2)
                    .shadow(color: .copper.opacity(0.6), radius: 4, y: 4)
            }.frame(width: 246, height: 115)
                .rotation3DEffect(.degrees(-13), axis: (x: 1, y: 0, z: 0), perspective: 0.55)
                .shadow(color: .black.opacity(0.13), radius: 7, y: -2)
                .offset(y: 53)
        }.frame(width: 420, height: 260).accessibilityHidden(true)
    }
}
