import SwiftUI

// Static design references, each designed at 720 × 480. Exported at build time.
struct StudioStudy: View {
    let photo: Image
    var body: some View {
        ZStack {
            photo
            LinearGradient(
                colors: [.clear, .black.opacity(0.40)], startPoint: .init(x: 0.5, y: 0.78), endPoint: .bottom)
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 28) {
                    Text("Est. 2008")
                    Spacer()
                    Text("Projects  (16)")
                    Text("Practice")
                    HStack(spacing: 4) {
                        Text("Contact")
                        Image(systemName: "arrow.up.right")
                    }
                }
                .font(.system(size: 14, weight: .medium))
                Rectangle().frame(height: 1).padding(.top, 13)
                HStack(alignment: .top, spacing: 20) {
                    Text("Forma").font(.custom("TimesNewRomanPSMT", fixedSize: 175))
                        .tracking(-12).padding(.leading, -4).padding(.top, -24)
                    Spacer(minLength: 0)
                    Text("Architecture\n& interiors\nLisbon, PT")
                        .font(.system(size: 15, weight: .medium)).lineSpacing(1).padding(.top, 20)
                        .multilineTextAlignment(.trailing)
                }
                Spacer()
                HStack(spacing: 12) {
                    Text("Casa do Mar").font(.system(size: 22, weight: .medium)).tracking(-0.45)
                    Text("2025").font(.system(size: 14))
                    Spacer()
                    Text("01   /   16").font(.system(size: 13, weight: .medium, design: .monospaced))
                    Image(systemName: "arrow.right").font(.system(size: 18, weight: .medium))
                }.foregroundStyle(.white)
            }.foregroundStyle(Color(white: 0.09)).padding(.horizontal, 28).padding(.vertical, 23)
        }
    }
}

struct PairingStudy: View {
    let photo: Image
    var body: some View {
        ZStack {
            photo
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 10) {
                    HStack(spacing: 2) {
                        ForEach([10, 19, 25, 16, 8], id: \.self) { height in
                            Capsule().frame(width: 3, height: CGFloat(height))
                        }
                    }
                    Text("Fono").font(.system(size: 25, weight: .semibold)).tracking(-1.3)
                }
                Spacer()
                Text("First\npairing").font(.system(size: 56, weight: .medium)).tracking(-2.8)
                    .lineSpacing(-7).fixedSize()
                HStack(spacing: 8) {
                    Circle().frame(width: 7, height: 7)
                    Text("Bluetooth setup").font(.system(size: 16, weight: .medium))
                }.padding(.top, 18)
                Spacer()
                Text("GUIDE    01 / 04").font(.system(size: 13, weight: .medium, design: .monospaced))
                    .tracking(1.2)
            }.foregroundStyle(.white).padding(34).frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

struct SpecimenStudy: View {
    let paper = Color(red: 1, green: 0.86, blue: 0.72)
    let ink = Color(red: 0.25, green: 0.045, blue: 0.12)
    var body: some View {
        ZStack {
            ink
            HStack(spacing: 0) {
                ForEach([false, true], id: \.self) { italic in
                    ZStack {
                        if italic { paper }
                        VStack {
                            HStack {
                                Text(italic ? "02    Italic" : "01    Roman")
                                Spacer()
                                Text(italic ? "I" : "R")
                            }.font(.system(size: 14, design: .monospaced))
                            Spacer()
                            HStack(alignment: .bottom) {
                                Text(italic ? "Italic" : "Editorial")
                                    .font(.custom(italic ? "Baskerville-Italic" : "Baskerville", fixedSize: 34))
                                    .tracking(-1.3)
                                Spacer()
                                Text("320 pt").font(.system(size: 13, design: .monospaced))
                                    .padding(.bottom, 5)
                            }
                        }.padding(24)
                        ForEach([149, 244, 358], id: \.self) { line in
                            Rectangle().opacity(0.32).frame(height: 1).offset(y: CGFloat(line - 240))
                        }
                        Text("g").font(.custom(italic ? "Baskerville-Italic" : "Baskerville", fixedSize: 320))
                            .fixedSize().offset(y: -62)
                    }.foregroundStyle(italic ? ink : paper)
                        .frame(width: 360, height: 480).clipped()
                }
            }
        }
    }
}

struct PaletteStudy: View {
    private static let swatches = [
        ("Shell", "F0C3B2"), ("Kaki", "EF552F"), ("Fig", "64223A"), ("Plum", "312338"),
        ("Frost", "C4D9EE"), ("Lapis", "2538CB"), ("Moss", "497365"), ("Citron", "DEED72"),
    ]
    private func fill(_ hex: String) -> Color {
        let c = UInt32(hex, radix: 16) ?? 0
        return Color(red: Double(c >> 16) / 255, green: Double(c >> 8 & 255) / 255, blue: Double(c & 255) / 255)
    }
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 9) {
                HStack(spacing: -6) {
                    Circle().frame(width: 20)
                    Circle().strokeBorder(lineWidth: 2).frame(width: 20)
                }.frame(height: 20)
                Text("Chroma").font(.system(size: 22, weight: .semibold)).tracking(-1.2)
                Spacer()
                Text("Library   /   08 colors").font(.system(size: 14))
                Image(systemName: "square.grid.2x2.fill").font(.system(size: 13)).padding(.leading, 14)
            }
            Rectangle().frame(height: 1).padding(.vertical, 14)
            HStack(alignment: .firstTextBaseline) {
                Text("Coastal tones").font(.custom("Georgia", fixedSize: 40)).tracking(-1.8)
                Spacer()
                Text("Collection  04").font(.system(size: 13, design: .monospaced))
            }.padding(.bottom, 23)
            Grid(horizontalSpacing: 12, verticalSpacing: 18) {
                ForEach(0..<2, id: \.self) { row in
                    GridRow {
                        ForEach(0..<4, id: \.self) { col in
                            let (name, code) = Self.swatches[row * 4 + col]
                            VStack(spacing: 8) {
                                RoundedRectangle(cornerRadius: 4).fill(fill(code)).frame(height: 112)
                                HStack {
                                    Text(name).font(.system(size: 14, weight: .medium))
                                    Spacer()
                                    Text("#\(code)").font(.system(size: 12, design: .monospaced))
                                }
                            }.frame(width: 157)
                        }
                    }
                }
            }
            Spacer(minLength: 0)
        }.foregroundStyle(Color(white: 0.11)).padding(28)
            .frame(width: 720, height: 480).background(Color(red: 0.96, green: 0.95, blue: 0.93))
    }
}
struct PosterStudy: View {
    private let ink = Color(white: 0.06)
    private let orange = Color(red: 1.0, green: 0.28, blue: 0.12)
    private let lemon = Color(red: 0.98, green: 0.89, blue: 0.24)
    private let blue = Color(red: 0.07, green: 0.14, blue: 0.76)
    private let frost = Color(red: 0.78, green: 0.88, blue: 1)
    var body: some View {
        ZStack {
            LinearGradient(
                colors: [Color(white: 0.86), Color(white: 0.71)], startPoint: .topLeading,
                endPoint: .bottomTrailing)
            HStack(spacing: 17) {
                forPrint(orange) {
                    VStack(alignment: .leading, spacing: 0) {
                        Text("OFF").offset(y: -15)
                        Text("SET").offset(y: -52)
                    }.font(.system(size: 96, weight: .heavy)).tracking(-8)
                        .fixedSize().offset(x: -3, y: -27)
                    HStack(spacing: 4) {
                        ForEach(0..<9, id: \.self) { _ in
                            Rectangle().frame(width: 14, height: 97).rotationEffect(.degrees(25))
                        }
                    }.frame(width: 180, height: 75).clipped().offset(y: 83)
                    caption("01 / OFFSET", "BASEL")
                }.foregroundStyle(ink)
                forPrint(blue) {
                    ForEach(0..<16, id: \.self) { i in
                        Ellipse().stroke(frost, lineWidth: 3)
                            .frame(width: 92, height: 202)
                            .rotationEffect(.degrees(8 * Double(i)))
                            .offset(x: CGFloat(i - 8) * 5, y: 25)
                    }
                    Text("Orbit").font(.custom("Baskerville-Italic", fixedSize: 84)).tracking(-5).offset(
                        y: -110)
                    caption("02 / ORBIT", "LISBON")
                }.foregroundStyle(frost)
                forPrint(lemon) {
                    ZStack {
                        ForEach(0..<7, id: \.self) { i in
                            Circle().strokeBorder(ink, lineWidth: 8)
                                .frame(width: CGFloat(206 - 26 * i), height: CGFloat(206 - 26 * i))
                                .offset(x: CGFloat(i) * 5)
                        }
                    }.offset(x: -16, y: -51)
                    Text("Phase").font(.system(size: 67, weight: .semibold)).tracking(-5).offset(y: 91)
                    caption("03 / PHASE", "KYOTO")
                }.foregroundStyle(ink)
            }.rotationEffect(.degrees(-3)).offset(x: -3)
        }.frame(width: 720, height: 480).clipped()
    }

    private func caption(_ title: String, _ city: String) -> some View {
        HStack {
            Text(title)
            Spacer()
            Text(city)
        }.frame(width: 181).font(.system(size: 10, weight: .medium, design: .monospaced)).offset(y: 138)
    }

    private func forPrint<Art: View>(_ color: Color, @ViewBuilder _ art: () -> Art) -> some View {
        ZStack {
            color
            art()
            LinearGradient(
                colors: [.white.opacity(0.10), .clear, .black.opacity(0.085)], startPoint: .topLeading,
                endPoint: .bottomTrailing)
        }
        .frame(width: 206, height: 306).clipped().compositingGroup()
        .shadow(color: .black.opacity(0.24), radius: 1.5, x: 1, y: 2)
        .shadow(color: .black.opacity(0.25), radius: 8, x: 6, y: 14)
    }
}
