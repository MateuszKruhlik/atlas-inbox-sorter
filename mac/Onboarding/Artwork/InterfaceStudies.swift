import SwiftUI

// Original, self-contained product studies. Render at 720 × 480 points.
// Fixed sRGB colours deliberately keep the artwork independent of Appearance.
private enum InterfaceInk {
    static let lime = Color(red: 0.83, green: 0.98, blue: 0.29)
    static let graphite = Color(red: 0.13, green: 0.15, blue: 0.13)
    static let bone = Color(red: 0.94, green: 0.94, blue: 0.87)
    static let quiet = Color(red: 0.59, green: 0.63, blue: 0.56)
    static let panel = Color(red: 0.095, green: 0.105, blue: 0.14)
    static let night = Color(red: 0.065, green: 0.072, blue: 0.10)
    static let line = Color(red: 0.21, green: 0.23, blue: 0.29)
    static let lavender = Color(red: 0.72, green: 0.65, blue: 1.0)
    static let pale = Color(red: 0.90, green: 0.91, blue: 0.96)
    static let muted = Color(red: 0.52, green: 0.56, blue: 0.66)
    static let peach = Color(red: 1.0, green: 0.66, blue: 0.48)
}

private struct StudyLabel: View {
    let text: String
    let size: CGFloat
    let color: Color
    var weight: Font.Weight = .medium
    var tracking: CGFloat = 0
    var mono = false

    var body: some View {
        Text(text)
            .font(.system(size: size, weight: weight, design: mono ? .monospaced : .default))
            .tracking(tracking)
            .foregroundStyle(color)
            .fixedSize()
    }
}

struct ActivityStudy: View {
    var body: some View {
        ZStack(alignment: .topLeading) {
            InterfaceInk.bone
            runningLines
                .frame(width: 720, height: 480)
            brand
                .offset(x: 37, y: 33)
            VStack(alignment: .leading, spacing: -7) {
                Text("Make")
                Text("room")
                Text("to move.")
            }
            .font(.system(size: 60, weight: .heavy).width(.condensed))
            .tracking(-2.8)
            .foregroundStyle(InterfaceInk.graphite)
            .offset(x: 34, y: 135)
            VStack(alignment: .leading, spacing: 8) {
                StudyLabel(text: "GOOD DAYS START ON FOOT.", size: 9, color: InterfaceInk.graphite,
                           weight: .bold, tracking: 1.1)
                StudyLabel(text: "Your daily rhythm,\none step at a time.", size: 14,
                           color: InterfaceInk.graphite)
            }
            .offset(x: 38, y: 374)
            activityPhone
                .scaleEffect(0.88, anchor: .topLeading)
                .rotationEffect(.degrees(-7), anchor: .topLeading)
                .offset(x: 320, y: 12)
        }
        .frame(width: 720, height: 480, alignment: .topLeading)
        .clipped()
        .environment(\.colorScheme, .light)
        .accessibilityHidden(true)
    }

    private var brand: some View {
        HStack(spacing: 9) {
            ZStack {
                Circle().stroke(InterfaceInk.graphite, lineWidth: 1.6).frame(width: 31, height: 31)
                Image(systemName: "arrow.up.right").font(.system(size: 17, weight: .heavy))
            }
            Text("morrow").font(.system(size: 25, weight: .bold)).tracking(-1.3)
        }
        .foregroundStyle(InterfaceInk.graphite)
    }

    private var runningLines: some View {
        Canvas { context, _ in
            for i in 0..<8 {
                let inset = CGFloat(i) * 13
                let r = CGRect(x: 207 + inset, y: 87 + inset, width: 648 - inset * 2, height: 648 - inset * 2)
                context.stroke(Path(ellipseIn: r), with: .color(InterfaceInk.graphite.opacity(0.10)), lineWidth: 1)
            }
            var rule = Path()
            rule.move(to: CGPoint(x: 38, y: 352))
            rule.addLine(to: CGPoint(x: 220, y: 352))
            context.stroke(rule, with: .color(InterfaceInk.graphite.opacity(0.35)), lineWidth: 0.7)
        }
    }

    private var activityPhone: some View {
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 49)
                .fill(Color(red: 0.055, green: 0.065, blue: 0.055))
                .overlay(RoundedRectangle(cornerRadius: 49).strokeBorder(Color(white: 0.40), lineWidth: 1.4))
                .shadow(color: .black.opacity(0.19), radius: 19, x: -9, y: 20)
            phoneScreen
                .frame(width: 348, height: 690)
                .clipShape(RoundedRectangle(cornerRadius: 40))
                .offset(x: 9, y: 9)
            Capsule().fill(Color(white: 0.025)).frame(width: 106, height: 25).offset(x: 130, y: 16)
            Capsule().fill(Color(white: 0.28)).frame(width: 3, height: 45).offset(x: -2, y: 139)
        }
        .frame(width: 366, height: 708)
    }

    private var phoneScreen: some View {
        ZStack(alignment: .topLeading) {
            InterfaceInk.graphite
            HStack {
                StudyLabel(text: "9:41", size: 12, color: InterfaceInk.bone, weight: .semibold)
                Spacer()
                Image(systemName: "cellularbars").font(.system(size: 12, weight: .bold))
                Image(systemName: "wifi").font(.system(size: 12, weight: .bold))
                Image(systemName: "battery.100percent").font(.system(size: 17))
            }
            .foregroundStyle(InterfaceInk.bone)
            .frame(width: 291)
            .offset(x: 29, y: 18)
            HStack(alignment: .center) {
                Text("morrow").font(.system(size: 24, weight: .bold)).tracking(-1.2)
                Spacer()
                Image(systemName: "arrow.up.right").font(.system(size: 20, weight: .medium))
            }
            .foregroundStyle(InterfaceInk.bone)
            .frame(width: 292)
            .offset(x: 28, y: 69)
            HStack(spacing: 8) {
                Circle().fill(InterfaceInk.lime).frame(width: 5, height: 5)
                StudyLabel(text: "FRIDAY, OCT 16", size: 10, color: InterfaceInk.quiet,
                           weight: .semibold, tracking: 1.4)
                Spacer()
                StudyLabel(text: "TODAY", size: 9, color: InterfaceInk.graphite, weight: .bold, tracking: 0.7)
                    .padding(.horizontal, 9).padding(.vertical, 5)
                    .background(InterfaceInk.lime, in: Capsule())
            }
            .frame(width: 292)
            .offset(x: 28, y: 125)
            HStack(alignment: .firstTextBaseline, spacing: 7) {
                Text("7 624")
                    .font(.system(size: 91, weight: .heavy).width(.condensed))
                    .tracking(-5).monospacedDigit()
                Text("steps").font(.system(size: 16, weight: .medium))
                    .foregroundStyle(InterfaceInk.quiet)
            }
            .foregroundStyle(InterfaceInk.lime)
            .offset(x: 23, y: 151)
            HStack {
                StudyLabel(text: "76% of your daily goal", size: 12, color: InterfaceInk.bone)
                Spacer()
                StudyLabel(text: "10 000", size: 12, color: InterfaceInk.quiet, mono: true)
            }
            .frame(width: 292)
            .offset(x: 28, y: 260)
            progress
                .frame(width: 292, height: 22)
                .offset(x: 28, y: 287)
            HStack(spacing: 5) {
                Image(systemName: "arrow.up.right").font(.system(size: 11, weight: .bold))
                StudyLabel(text: "18%", size: 11, color: InterfaceInk.lime, weight: .bold, mono: true)
                StudyLabel(text: "ahead of your usual Friday", size: 11, color: InterfaceInk.quiet)
            }
            .foregroundStyle(InterfaceInk.lime)
            .offset(x: 28, y: 323)
            Rectangle().fill(InterfaceInk.bone.opacity(0.15)).frame(width: 292, height: 0.7).offset(x: 28, y: 360)
            HStack {
                StudyLabel(text: "FIND YOUR RHYTHM", size: 10, color: InterfaceInk.bone,
                           weight: .semibold, tracking: 1.1)
                Spacer()
                StudyLabel(text: "STEPS / HOUR", size: 8, color: InterfaceInk.quiet, tracking: 0.6)
            }
            .frame(width: 292)
            .offset(x: 28, y: 383)
            hourlyChart.frame(width: 292, height: 114).offset(x: 28, y: 412)
            HStack {
                StudyLabel(text: "06", size: 9, color: InterfaceInk.quiet, mono: true)
                Spacer()
                StudyLabel(text: "12", size: 9, color: InterfaceInk.quiet, mono: true)
                Spacer()
                StudyLabel(text: "18", size: 9, color: InterfaceInk.quiet, mono: true)
                Spacer()
                StudyLabel(text: "24", size: 9, color: InterfaceInk.quiet, mono: true)
            }
            .frame(width: 292).offset(x: 28, y: 537)
            HStack(spacing: 0) {
                phoneMetric("5.8", unit: "KM WALKED")
                Rectangle().fill(InterfaceInk.bone.opacity(0.15)).frame(width: 0.7, height: 45)
                phoneMetric("74", unit: "ACTIVE MIN")
            }
            .frame(width: 292).offset(x: 28, y: 584)
        }
    }

    private var progress: some View {
        HStack(spacing: 3) {
            ForEach(0..<40, id: \.self) { i in
                RoundedRectangle(cornerRadius: 1)
                    .fill(i < 30 ? InterfaceInk.lime : InterfaceInk.bone.opacity(0.12))
            }
        }
    }

    private var hourlyChart: some View {
        Canvas { context, size in
            for y in [CGFloat(0), 0.5, 1] {
                var line = Path()
                line.move(to: CGPoint(x: 0, y: y * size.height))
                line.addLine(to: CGPoint(x: size.width, y: y * size.height))
                context.stroke(line, with: .color(InterfaceInk.bone.opacity(0.10)),
                               style: StrokeStyle(lineWidth: 0.7, dash: [2, 4]))
            }
            let values: [CGFloat] = [3, 5, 7, 18, 38, 90, 71, 37, 22, 16, 20, 43, 62, 47, 28, 12, 9, 6, 4, 3, 3, 3, 3, 3]
            let w = size.width / CGFloat(values.count)
            for i in values.indices {
                let height = values[i] / 100 * size.height
                let bar = CGRect(x: CGFloat(i) * w, y: size.height - height, width: w - 3.5, height: height)
                context.fill(Path(roundedRect: bar, cornerRadius: 1.5),
                             with: .color(i < 15 ? InterfaceInk.lime : InterfaceInk.bone.opacity(0.17)))
            }
        }
    }

    private func phoneMetric(_ value: String, unit: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(value).font(.system(size: 32, weight: .semibold).width(.condensed))
                .tracking(-0.7).monospacedDigit().foregroundStyle(InterfaceInk.bone)
            StudyLabel(text: unit, size: 8, color: InterfaceInk.quiet, tracking: 0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.leading, unit == "ACTIVE MIN" ? 22 : 0)
    }
}

struct AudioStudy: View {
    var body: some View {
        ZStack(alignment: .topLeading) {
            InterfaceInk.night
            browserChrome
            projectBar.offset(y: 32)
            toolBar.offset(y: 92)
            timeline.offset(x: 158, y: 144)
            trackHeader("01", name: "Shoreline", detail: "Stereo · 48 kHz", active: true)
                .offset(x: 0, y: 177)
            trackHeader("02", name: "Room tone", detail: "Mono · 48 kHz", active: false)
                .offset(x: 0, y: 341)
            audioLanes
            playhead
            transport.offset(y: 421)
        }
        .frame(width: 720, height: 480, alignment: .topLeading)
        .clipped()
        .environment(\.colorScheme, .dark)
        .accessibilityHidden(true)
    }

    private var browserChrome: some View {
        ZStack(alignment: .topLeading) {
            Color(red: 0.13, green: 0.14, blue: 0.18)
            HStack(spacing: 5) {
                ForEach(0..<3, id: \.self) { i in
                    Circle().fill(Color(white: 0.48 - Double(i) * 0.07)).frame(width: 6, height: 6)
                }
            }.offset(x: 15, y: 13)
            HStack(spacing: 6) {
                Image(systemName: "waveform").font(.system(size: 10, weight: .semibold))
                StudyLabel(text: "North coast · reel", size: 9, color: InterfaceInk.pale)
                Spacer()
                Image(systemName: "xmark").font(.system(size: 7))
            }
            .foregroundStyle(InterfaceInk.muted).padding(.horizontal, 10)
            .frame(width: 156, height: 24)
            .background(InterfaceInk.night, in: UnevenRoundedRectangle(topLeadingRadius: 6, topTrailingRadius: 6))
            .offset(x: 62, y: 8)
            HStack(spacing: 6) {
                Image(systemName: "lock.fill").font(.system(size: 7))
                StudyLabel(text: "studio.reel.audio / project / north-coast", size: 8,
                           color: InterfaceInk.muted, mono: true)
            }.foregroundStyle(InterfaceInk.muted).offset(x: 303, y: 14)
            Image(systemName: "plus").font(.system(size: 9)).foregroundStyle(InterfaceInk.muted).offset(x: 232, y: 15)
        }.frame(width: 720, height: 32)
    }

    private var projectBar: some View {
        ZStack(alignment: .topLeading) {
            InterfaceInk.night
            HStack(spacing: 6) {
                Image(systemName: "waveform.path").font(.system(size: 18, weight: .medium))
                Text("reel").font(.system(size: 24, weight: .semibold)).tracking(-1.1)
            }.foregroundStyle(InterfaceInk.pale).offset(x: 19, y: 15)
            Rectangle().fill(InterfaceInk.line).frame(width: 1, height: 23).offset(x: 104, y: 19)
            VStack(alignment: .leading, spacing: 5) {
                StudyLabel(text: "North coast", size: 14, color: InterfaceInk.pale, weight: .semibold)
                StudyLabel(text: "FIELD RECORDINGS  /  SESSION 04", size: 8, color: InterfaceInk.muted, tracking: 1)
            }.offset(x: 123, y: 14)
            HStack(spacing: 5) {
                Image(systemName: "checkmark.circle").font(.system(size: 10))
                StudyLabel(text: "All changes saved", size: 9, color: InterfaceInk.muted)
            }.foregroundStyle(InterfaceInk.muted).offset(x: 464, y: 24)
            HStack(spacing: 7) {
                StudyLabel(text: "Export", size: 10, color: InterfaceInk.night, weight: .semibold)
                Image(systemName: "arrow.up.right").font(.system(size: 10, weight: .semibold))
            }.foregroundStyle(InterfaceInk.night)
                .frame(width: 78, height: 29)
                .background(InterfaceInk.lavender, in: RoundedRectangle(cornerRadius: 5))
                .offset(x: 624, y: 16)
            Rectangle().fill(InterfaceInk.line).frame(height: 1).offset(y: 59)
        }.frame(width: 720, height: 60)
    }

    private var toolBar: some View {
        ZStack(alignment: .topLeading) {
            InterfaceInk.panel
            HStack(spacing: 13) {
                Image(systemName: "arrow.uturn.backward")
                Image(systemName: "arrow.uturn.forward").opacity(0.35)
                Rectangle().fill(InterfaceInk.line).frame(width: 1, height: 19)
                Image(systemName: "cursorarrow")
                    .foregroundStyle(InterfaceInk.lavender)
                    .frame(width: 27, height: 27)
                    .background(InterfaceInk.lavender.opacity(0.14), in: RoundedRectangle(cornerRadius: 4))
                Image(systemName: "scissors")
                Image(systemName: "arrow.left.and.right.righttriangle.left.righttriangle.right")
                Image(systemName: "waveform.path")
                Rectangle().fill(InterfaceInk.line).frame(width: 1, height: 19)
                StudyLabel(text: "Fade", size: 10, color: InterfaceInk.pale)
                Image(systemName: "chevron.down").font(.system(size: 7))
            }
            .font(.system(size: 12)).foregroundStyle(InterfaceInk.muted)
            .offset(x: 20, y: 12)
            HStack(spacing: 9) {
                StudyLabel(text: "Snap", size: 9, color: InterfaceInk.muted)
                StudyLabel(text: "Off", size: 9, color: InterfaceInk.pale)
                Image(systemName: "chevron.down").font(.system(size: 7))
                Rectangle().fill(InterfaceInk.line).frame(width: 1, height: 18)
                Image(systemName: "minus.magnifyingglass").font(.system(size: 12))
                Capsule().fill(InterfaceInk.line).frame(width: 49, height: 3)
                    .overlay(Circle().fill(InterfaceInk.muted).frame(width: 7, height: 7).offset(x: -6))
                Image(systemName: "plus.magnifyingglass").font(.system(size: 12))
                StudyLabel(text: "Fit", size: 9, color: InterfaceInk.muted)
            }.foregroundStyle(InterfaceInk.muted).offset(x: 481, y: 17)
        }.frame(width: 720, height: 52)
    }

    private var timeline: some View {
        ZStack(alignment: .topLeading) {
            InterfaceInk.night
            ForEach(0..<7, id: \.self) { i in
                let x = CGFloat(i) * 87
                StudyLabel(text: String(format: "%d:%02d", i * 15 / 60, i * 15 % 60), size: 9,
                           color: InterfaceInk.muted, mono: true).offset(x: x + 7, y: 9)
                Rectangle().fill(InterfaceInk.line).frame(width: 1, height: 7).offset(x: x + 7, y: 27)
                ForEach(1..<5, id: \.self) { j in
                    Rectangle().fill(InterfaceInk.line.opacity(0.7)).frame(width: 1, height: 4)
                        .offset(x: x + 7 + CGFloat(j) * 17.4, y: 30)
                }
            }
            Rectangle().fill(InterfaceInk.line).frame(height: 1).offset(y: 33)
        }.frame(width: 562, height: 34).clipped()
    }

    private func trackHeader(_ number: String, name: String, detail: String, active: Bool) -> some View {
        ZStack(alignment: .topLeading) {
            InterfaceInk.panel
            Rectangle().fill(active ? InterfaceInk.lavender : InterfaceInk.muted.opacity(0.35))
                .frame(width: 3)
            StudyLabel(text: number, size: 8, color: InterfaceInk.muted, mono: true).offset(x: 17, y: 16)
            StudyLabel(text: name, size: 11, color: InterfaceInk.pale, weight: .semibold).offset(x: 37, y: 14)
            StudyLabel(text: detail, size: 8, color: InterfaceInk.muted).offset(x: 17, y: 38)
            HStack(spacing: 6) {
                ForEach(["M", "S"], id: \.self) { letter in
                    StudyLabel(text: letter, size: 8, color: InterfaceInk.muted, weight: .bold)
                        .frame(width: 21, height: 18)
                        .overlay(RoundedRectangle(cornerRadius: 3).stroke(InterfaceInk.line, lineWidth: 1))
                }
                Spacer()
                Image(systemName: "ellipsis").font(.system(size: 11)).foregroundStyle(InterfaceInk.muted)
            }.frame(width: 121).offset(x: 17, y: 61)
            if active {
                Capsule().fill(InterfaceInk.line).frame(width: 100, height: 3).offset(x: 18, y: 111)
                Circle().fill(InterfaceInk.pale).frame(width: 7, height: 7).offset(x: 88, y: 109)
                StudyLabel(text: "−2.4 dB", size: 8, color: InterfaceInk.muted, mono: true).offset(x: 17, y: 129)
                StudyLabel(text: "C", size: 8, color: InterfaceInk.muted, mono: true).offset(x: 130, y: 129)
            }
            Rectangle().fill(InterfaceInk.line).frame(width: 1).offset(x: 157)
            Rectangle().fill(InterfaceInk.line).frame(height: 1).frame(maxHeight: .infinity, alignment: .bottom)
        }.frame(width: 158, height: active ? 164 : 80)
    }

    private var audioLanes: some View {
        ZStack(alignment: .topLeading) {
            Canvas { context, _ in
                for i in 0..<7 {
                    var path = Path()
                    path.move(to: CGPoint(x: CGFloat(i) * 87 + 7, y: 0))
                    path.addLine(to: CGPoint(x: CGFloat(i) * 87 + 7, y: 244))
                    context.stroke(path, with: .color(InterfaceInk.line.opacity(0.35)), lineWidth: 0.7)
                }
            }.frame(width: 562, height: 244)
            RoundedRectangle(cornerRadius: 5).fill(Color(red: 0.17, green: 0.16, blue: 0.25))
                .frame(width: 538, height: 145).offset(x: 8, y: 9)
            StudyLabel(text: "Shoreline_04.wav", size: 9, color: InterfaceInk.lavender, weight: .medium)
                .offset(x: 19, y: 18)
            waveform(stereo: true).frame(width: 516, height: 109).offset(x: 19, y: 39)
            Rectangle().fill(InterfaceInk.lavender.opacity(0.17)).frame(width: 167, height: 145)
                .offset(x: 156, y: 9)
            Rectangle().strokeBorder(InterfaceInk.lavender.opacity(0.9), lineWidth: 1)
                .frame(width: 167, height: 145).offset(x: 156, y: 9)
            ForEach([CGFloat(156), 323], id: \.self) { x in
                RoundedRectangle(cornerRadius: 1).fill(InterfaceInk.lavender).frame(width: 4, height: 17)
                    .offset(x: x - 1.5, y: 72)
            }
            RoundedRectangle(cornerRadius: 4).fill(Color(red: 0.13, green: 0.17, blue: 0.23))
                .frame(width: 538, height: 61).offset(x: 8, y: 173)
            StudyLabel(text: "Coast_air.wav", size: 8, color: Color(red: 0.55, green: 0.70, blue: 0.84))
                .offset(x: 19, y: 181)
            waveform(stereo: false).frame(width: 516, height: 29).offset(x: 19, y: 200)
        }.frame(width: 562, height: 244).offset(x: 158, y: 177)
    }

    private func waveform(stereo: Bool) -> some View {
        Canvas { context, size in
            let channels = stereo ? 2 : 1
            for channel in 0..<channels {
                let center = size.height / CGFloat(channels) * (CGFloat(channel) + 0.5)
                var baseline = Path()
                baseline.move(to: CGPoint(x: 0, y: center))
                baseline.addLine(to: CGPoint(x: size.width, y: center))
                context.stroke(baseline, with: .color(InterfaceInk.lavender.opacity(0.18)), lineWidth: 0.5)
                for i in 0..<258 {
                    let t = Double(i)
                    let envelope = 0.13 + 0.52 * abs(sin(t * 0.027 + 0.3)) + 0.25 * abs(sin(t * 0.061))
                    let noise = abs(sin(t * 1.93 + Double(channel) * 0.7) * cos(t * 0.73 + 0.8))
                    let gap = (i > 91 && i < 104) || (i > 184 && i < 198) ? 0.15 : 1.0
                    let height = max(1.2, envelope * (0.18 + noise * 0.82) * gap * Double(size.height) / Double(channels) * (stereo ? 0.89 : 0.58))
                    let rect = CGRect(x: CGFloat(i) * 2, y: center - height / 2, width: 1.3, height: height)
                    let selected = stereo && i >= 69 && i <= 152
                    let color = stereo
                        ? (selected ? Color(red: 0.85, green: 0.79, blue: 1) : InterfaceInk.lavender.opacity(0.65))
                        : Color(red: 0.46, green: 0.61, blue: 0.76)
                    context.fill(Path(roundedRect: rect, cornerRadius: 0.6), with: .color(color))
                }
            }
        }
    }

    private var playhead: some View {
        ZStack(alignment: .topLeading) {
            Path { p in
                p.move(to: CGPoint(x: 0, y: 0))
                p.addLine(to: CGPoint(x: 10, y: 0))
                p.addLine(to: CGPoint(x: 10, y: 7))
                p.addLine(to: CGPoint(x: 5, y: 12))
                p.addLine(to: CGPoint(x: 0, y: 7))
                p.closeSubpath()
            }.fill(InterfaceInk.peach).frame(width: 10, height: 12)
            Rectangle().fill(InterfaceInk.peach).frame(width: 1, height: 258).offset(x: 4.5, y: 11)
        }.offset(x: 405, y: 151)
    }

    private var transport: some View {
        ZStack(alignment: .topLeading) {
            Color(red: 0.115, green: 0.125, blue: 0.17)
            Rectangle().fill(InterfaceInk.line).frame(height: 1)
            HStack(spacing: 18) {
                Image(systemName: "backward.end.fill").font(.system(size: 11))
                Image(systemName: "play.fill").font(.system(size: 14))
                    .foregroundStyle(InterfaceInk.night)
                    .frame(width: 34, height: 34)
                    .background(InterfaceInk.lavender, in: Circle())
                Image(systemName: "forward.end.fill").font(.system(size: 11))
                Image(systemName: "repeat").font(.system(size: 12)).foregroundStyle(InterfaceInk.muted)
            }.foregroundStyle(InterfaceInk.pale).offset(x: 19, y: 13)
            VStack(alignment: .leading, spacing: 3) {
                StudyLabel(text: "00:42.180", size: 21, color: InterfaceInk.pale, weight: .medium, mono: true)
                StudyLabel(text: "PLAYHEAD POSITION", size: 7, color: InterfaceInk.muted, tracking: 0.8)
            }.offset(x: 202, y: 11)
            Rectangle().fill(InterfaceInk.line).frame(width: 1, height: 31).offset(x: 358, y: 15)
            VStack(alignment: .leading, spacing: 5) {
                StudyLabel(text: "SELECTION", size: 7, color: InterfaceInk.muted, tracking: 0.8)
                StudyLabel(text: "00:25.600  →  00:54.300", size: 9, color: InterfaceInk.pale, mono: true)
            }.offset(x: 379, y: 16)
            VStack(alignment: .leading, spacing: 5) {
                StudyLabel(text: "DURATION", size: 7, color: InterfaceInk.muted, tracking: 0.8)
                StudyLabel(text: "28.700 s", size: 9, color: InterfaceInk.lavender, mono: true)
            }.offset(x: 560, y: 16)
            HStack(alignment: .bottom, spacing: 2) {
                ForEach(0..<9, id: \.self) { i in
                    Rectangle().fill(i < 6 ? InterfaceInk.lavender : InterfaceInk.line)
                        .frame(width: 3, height: CGFloat(i + 3) * 2)
                }
            }.offset(x: 663, y: 20)
        }.frame(width: 720, height: 59)
    }
}
