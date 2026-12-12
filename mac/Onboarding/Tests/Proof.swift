import AVKit
// Separate proof build. Only illustrative states, never connects to Atlas.
import AppKit
import SwiftUI

@MainActor
enum Proof {
    static var showMotion = false
    static var editorDraft: Category?
    static var askForHint = false
    static var selectedStudy: String?
    static var library: LibrarySummary?
    static func playback(window: NSWindow) {
        Task { @MainActor in
            guard let url = Bundle.main.url(forResource: "stamps", withExtension: "mp4") else { exit(2) }
            let player = AVPlayer(url: url)
            let video = AVPlayerItemVideoOutput(pixelBufferAttributes: nil)
            player.currentItem?.add(video)
            let host = NSHostingView(rootView: MovieView(player: player))
            window.contentView = host
            host.layoutSubtreeIfNeeded()
            window.display()
            player.play()
            var frames = 0
            for _ in 0..<90 {
                try? await Task.sleep(for: .milliseconds(90))
                let time = player.currentTime()
                if video.hasNewPixelBuffer(forItemTime: time),
                    let buffer = video.copyPixelBuffer(forItemTime: time, itemTimeForDisplay: nil),
                    CVPixelBufferGetWidth(buffer) == 960 && CVPixelBufferGetHeight(buffer) == 640
                {
                    frames += 1
                }
                if time.seconds >= 3.95 || player.status == .failed { break }
            }
            print("Decoded samples: \(frames), played: \(player.currentTime().seconds)s")
            guard frames > 5, player.currentTime().seconds >= 3.95 else { exit(3) }
            window.contentView = nil
            NSApp.terminate(nil)
        }
    }

    static func run(window: NSWindow) {
        Task { @MainActor in
            do { try await capture(window: window) } catch {
                print("Cannot verify onboarding: \(error)")
                exit(1)
            }
            NSApp.terminate(nil)
        }
    }

    static func capture(window: NSWindow) async throws {
        guard CommandLine.arguments.count == 2, CommandLine.arguments[1].hasPrefix("/") else {
            throw CocoaError(.fileWriteInvalidFileName)
        }
        let root = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        var done = Example()
        done.deferUncertain = true
        done.apply(.inbox)
        var paired = Example()
        var custom = Category(id: "example-pairing", name: "Parowanie urządzeń", symbol: "tag", custom: true)
        let picked = await LocalSuggestions.shared.description(for: custom.name)
        custom.hint = picked ?? ""
        paired.categories.append(custom)
        paired.proposals = await Sample.proposals(for: paired.categories)
        precondition(paired.picks(Sample.all[6]) == [custom])
        var shots: [(String, Screen, Bool, Bool)] = [
            ("welcome", .start, false, false), ("categories", .setup, false, false),
            ("review", .review(.inbox), false, false), ("result", .result, false, false),
            ("small", .review(.inbox), false, true), ("night", .start, true, false),
            ("night-setup", .setup, true, true), ("night-review", .review(.inbox), true, false),
            ("archived", .review(.filed), false, false), ("undecided", .review(.review), true, true),
            ("motion", .review(.filed), false, false),
            ("proposal", .setup, false, false), ("edit", .setup, false, false),
            ("custom", .setup, false, false), ("matched", .review(.inbox), false, false),
            ("suggestions", .connection, false, false),
        ]
        for id in ["type", "dial", "phone", "grid", "wave", "object"] {
            shots.append((id, .review(.inbox), id == "wave", id == "phone"))
        }
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
        for (name, stage, night, small) in shots {
            showMotion = name == "motion"
            editorDraft = nil
            askForHint = name == "proposal"
            if name == "edit" || askForHint {
                editorDraft = custom
                if askForHint { editorDraft?.hint = "" }
            }
            selectedStudy = name == "matched" ? "cover" : Sample.all.first { $0.id == name }?.id
            library =
                stage == .connection
                ? LibrarySummary(
                    name: "Biblioteka przykładowa", total: 4,
                    items: [
                        .init(title: "Pair your headphones", kind: "image", tags: ["Setup"]),
                        .init(title: "Pokrętło głośności", kind: "image", tags: ["hardware"]),
                        .init(
                            title: "Przejścia w aplikacji mobilnej", kind: "video", tags: ["iOS", "animacja"]),
                        .init(title: "Obiekt 07", kind: "image", tags: []),
                    ], folders: []) : nil
            window.appearance = NSAppearance(named: night ? .darkAqua : .aqua)
            window.setContentSize(small ? NSSize(width: 758, height: 580) : NSSize(width: 864, height: 660))
            let after = stage == .result || stage == .review(.filed) || stage == .review(.review)
            let useCustom = name == "custom" || name == "matched" || stage == .connection
            if stage == .connection {
                paired.categories[7].hint = "Pierwsze połączenie telefonu ze słuchawkami"
            }
            let host = NSHostingView(
                rootView: Onboarding(screen: stage, example: useCustom ? paired : (after ? done : Example())))
            host.sizingOptions = []
            window.contentView = host
            window.display()
            try await Task.sleep(for: .milliseconds(stage == .start || editorDraft != nil ? 1050 : 490))
            let target = window.attachedSheet ?? window
            if editorDraft != nil && target === window { throw CocoaError(.coderValueNotFound) }
            let file = root.appendingPathComponent(name + ".png")
            let shot = Process()
            shot.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
            shot.arguments = ["-x", "-o", "-l", String(target.windowNumber), file.path]
            guard CGPreflightScreenCaptureAccess() else { throw CocoaError(.fileReadNoPermission) }
            try shot.run()
            shot.waitUntilExit()
            guard shot.terminationStatus == 0 else { throw CocoaError(.fileWriteUnknown) }
            print(name, target.isKeyWindow ? "key" : "inactive")
            if target !== window {
                window.endSheet(target)
                try await Task.sleep(for: .milliseconds(350))
            }
        }
    }
}
