import AppKit
import SwiftUI

@main
@MainActor
final class OnboardingApp: NSObject, NSApplicationDelegate {
    private var window: NSWindow!
    static func main() {
        let app = NSApplication.shared
        let delegate = OnboardingApp()
        app.delegate = delegate
        app.setActivationPolicy(.regular)
        withExtendedLifetime(delegate) { app.run() }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let menu = NSMenu()
        let main = NSMenuItem()
        menu.addItem(main)
        let submenu = NSMenu()
        main.submenu = submenu
        submenu.addItem(
            withTitle: "Zamknij podgląd", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        let edit = NSMenuItem(title: "Edycja", action: nil, keyEquivalent: "")
        menu.addItem(edit)
        let actions = NSMenu(title: "Edycja")
        edit.submenu = actions
        for (name, action, key) in [
            ("Cofnij", "undo:", "z"), ("Wytnij", "cut:", "x"), ("Kopiuj", "copy:", "c"),
            ("Wklej", "paste:", "v"), ("Zaznacz wszystko", "selectAll:", "a"),
        ] {
            actions.addItem(withTitle: name, action: NSSelectorFromString(action), keyEquivalent: key)
        }
        let win = NSMenuItem(title: "Okno", action: nil, keyEquivalent: "")
        menu.addItem(win)
        let windows = NSMenu(title: "Okno")
        win.submenu = windows
        windows.addItem(withTitle: "Zamknij", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        windows.addItem(
            withTitle: "Minimalizuj", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        NSApp.windowsMenu = windows
        NSApp.mainMenu = menu

        window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 864, height: 660),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered, defer: false)
        window.title = "Ogarnij Atlas · Podgląd"
        window.isReleasedWhenClosed = false
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.contentMinSize = NSSize(width: 758, height: 580)
        let host = NSHostingView(rootView: Onboarding())
        host.sizingOptions = []
        window.contentView = host
        window.center()
        #if PROOF
            if CommandLine.arguments.contains("--playback") {
                Proof.playback(window: window)
                return
            }
        #endif
        window.makeKeyAndOrderFront(nil)
        #if PROOF
            if CommandLine.arguments.count == 2, CommandLine.arguments[1].hasPrefix("/") {
                Proof.run(window: window)
            } else {
                NSApp.activate()
            }
        #else
            NSApp.activate()
        #endif
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

struct Onboarding: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    @State var screen: Screen = .start
    @State var example = Example()
    @State private var configureFrom: Example.Destination?
    @State private var confirmReset = false
    @State private var restored = false
    @State private var draft: [Category] = []
    @State private var editingLibraryCategories = false
    @State private var selection: String?
    private let storageKey = "trial.v3"
    private var trial: Trial {
        Trial(
            screen: screen == .connection ? .start : screen, example: example, configureFrom: configureFrom,
            selection: selection, draft: screen == .setup ? draft : example.categories)
    }

    init(screen: Screen = .start, example: Example = Example()) {
        _screen = State(initialValue: screen)
        _example = State(initialValue: example)
        _draft = State(initialValue: example.categories)
    }

    var body: some View {
        ZStack {
            Color(nsColor: .windowBackgroundColor).ignoresSafeArea()
            if screen == .start || screen == .result {
                Rectangle().fill(
                    RadialGradient(
                        colors: [.orange.opacity(colorScheme == .dark ? 0.13 : 0.10), .clear],
                        center: UnitPoint(x: 0.5, y: 0.4), startRadius: 12, endRadius: 430)
                )
                .ignoresSafeArea()
            }
            content.frame(maxWidth: .infinity, maxHeight: .infinity)
                .transition(.opacity)
        }.frame(minWidth: 746, minHeight: 535)
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.18), value: screen)
            .alert("Zacząć przykład od nowa?", isPresented: $confirmReset) {
                Button("Anuluj", role: .cancel) {}
                Button("Zacznij od nowa", role: .destructive) {
                    example = Example(categories: example.categories, proposals: example.proposals)
                    configureFrom = nil
                    selection = nil
                    draft = example.categories
                    screen = .start
                }
            } message: {
                Text(
                    "Wszystkie 12 kart wróci do przykładowego Inboxu. Zachowamy Twoje kategorie i opisy. Atlas pozostanie bez zmian."
                )
            }
            .onAppear {
                #if PROOF
                    guard CommandLine.arguments.count != 2 || !CommandLine.arguments[1].hasPrefix("/") else {
                        return
                    }
                #endif
                guard !restored else { return }
                restored = true
                let preferences = UserDefaults.standard
                if let data = preferences.data(forKey: storageKey) ?? preferences.data(forKey: "trial.v2"),
                    let saved = try? Trial.restore(data), saved.resumable
                {
                    example = saved.example
                    screen = saved.screen
                    configureFrom = saved.configureFrom
                    selection = saved.selection
                    draft = saved.draft
                }
            }
            .onChange(of: trial) { _, snapshot in
                guard restored else { return }
                // An empty start screen also records a reset. Never import an old v2 trial a second time.
                if snapshot.resumable || snapshot.screen == .start,
                    let data = try? JSONEncoder().encode(snapshot)
                {
                    UserDefaults.standard.set(data, forKey: storageKey)
                }
            }
            .sheet(isPresented: $editingLibraryCategories) {
                Categories(categories: $draft, batchCount: nil, library: true) {
                    editingLibraryCategories = false
                } proceed: { proposals in
                    example.categories = draft
                    example.proposals = proposals
                    editingLibraryCategories = false
                }
                .padding(.top, 20).frame(width: 732, height: 568)
            }
    }

    private func startDemo() {
        if example.last != nil {
            screen = .result
        } else {
            configureFrom = nil
            draft = example.categories
            screen = .setup
        }
    }
    private func saveExample(_ scope: Example.Destination) {
        example.apply(scope)
        selection = nil
        screen = .result
    }

    @ViewBuilder private var content: some View {
        switch screen {
        case .start:
            Welcome(resuming: example.last != nil, start: startDemo, connect: { screen = .connection })
        case .setup:
            Categories(
                categories: $draft,
                batchCount: configureFrom == nil
                    ? example.batch(.inbox).reduce(0) { $0 + $1.count } : nil
            ) {
                draft = example.categories
                screen = configureFrom.map(Screen.review) ?? .start
            } proceed: { proposals in
                example.categories = draft
                example.proposals = proposals
                screen = .review(configureFrom ?? .inbox)
            }
        case .review(let scope):
            Review(
                example: $example, scope: scope,
                back: {
                    if example.last != nil {
                        screen = .result
                    } else {
                        configureFrom = nil
                        draft = example.categories
                        screen = .setup
                    }
                },
                editCategories: {
                    configureFrom = scope
                    draft = example.categories
                    screen = .setup
                },
                finish: {
                    saveExample(scope)
                }, selection: $selection)
        case .result:
            ResultView(
                example: example, back: { screen = .start },
                open: {
                    selection = nil
                    screen = .review($0)
                }, reset: { confirmReset = true })
        case .connection:
            LibraryPage(categories: example.categories, back: { screen = .start }, demo: startDemo) {
                draft = example.categories
                editingLibraryCategories = true
            }
        }
    }
}

private struct Welcome: View {
    let resuming: Bool
    let start: () -> Void
    let connect: () -> Void
    @State private var opened = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        VStack(spacing: 0) {
            Spacer()
            PortfolioArt(opened: opened)
                .onAppear {
                    if reduceMotion {
                        opened = true
                    } else {
                        withAnimation(.spring(duration: 0.72, bounce: 0.14).delay(0.10)) { opened = true }
                    }
                }
            Text("Ogarnij Atlas").font(.system(size: 39, weight: .bold)).tracking(-1.1).padding(.top, 14)
                .accessibilityAddTraits(.isHeader)
            Text(
                "Zbierz zdjęcia i filmy z zapisanych linków.\nBez duplikatów, ze wszystkimi źródłami i opisami."
            )
            .font(.system(size: 16)).multilineTextAlignment(.center).lineSpacing(3)
            .foregroundStyle(.secondary).padding(.top, 10)
            HStack(spacing: 12) {
                Button(action: connect) {
                    Label("Połącz z Atlasem", systemImage: "link").padding(.horizontal, 4)
                }
                .buttonStyle(.glass)
                Button(action: start) {
                    Label(resuming ? "Wróć do przykładu" : "Wypróbuj na 12 kartach", systemImage: "play.fill")
                        .padding(.horizontal, 5)
                }.buttonStyle(.glassProminent).tint(.blue).keyboardShortcut(.defaultAction)
            }.controlSize(.extraLarge).padding(.top, 31)
            Label("Połączenie z Atlasem umożliwia tylko podgląd Inboxu.", systemImage: "lock")
                .font(.system(size: 12)).foregroundStyle(.secondary).padding(.top, 18)
            Spacer()
            Spacer().frame(maxHeight: 24)
        }
    }
}

private struct ResultView: View {
    let example: Example
    let back: () -> Void
    let open: (Example.Destination) -> Void
    let reset: () -> Void

    var body: some View {
        let pending = example.count(.inbox)
        let review = example.count(.review)
        let filed = example.count(.filed)
        VStack(spacing: 0) {
            BackBar(title: "Wynik przykładu", backTitle: "Wróć do początku", back: back) {
                Button("Zacznij od nowa", action: reset).buttonStyle(.glass).controlSize(.large)
            }
            Spacer(minLength: 0)
            PortfolioArt(opened: false, completed: true).scaleEffect(0.72).frame(height: 182).offset(y: -14)
            Text(
                pending == 0
                    ? "Inbox jest pusty"
                    : "W Inboxie \(pending == 1 ? "została" : pending < 5 ? "zostały" : "zostało") \(cards(pending))"
            )
            .font(.system(size: 30, weight: .bold)).tracking(-0.65)
            if pending == 0 && review > 0 {
                Text(
                    "Do przejrzenia \(review == 1 ? "została" : review < 5 ? "zostały" : "zostało") \(cards(review))."
                )
                .font(.headline).padding(.top, 7)
            }
            if let last = example.last {
                Text(summary(last)).font(.system(size: 15)).foregroundStyle(.secondary)
                    .multilineTextAlignment(.center).lineSpacing(4).padding(.top, 8)
            }
            HStack(spacing: 12) {
                if filed > 0 {
                    Button("Uporządkowane (\(filed))") { open(.filed) }.buttonStyle(.glass)
                }
                if review > 0 && pending == 0 {
                    Button("Przejrzyj \(cards(review, accusative: true))") { open(.review) }
                        .buttonStyle(.glassProminent).tint(.blue)
                } else if review > 0 {
                    Button("Do przejrzenia (\(review))") { open(.review) }.buttonStyle(.glass)
                }
                if pending > 0 {
                    Button("Sprawdź Inbox (\(pending))") { open(.inbox) }.buttonStyle(.glassProminent).tint(
                        .blue)
                } else if review == 0 {
                    Button("Gotowe", action: back).buttonStyle(.glassProminent).tint(.blue)
                }
            }.controlSize(.large).padding(.top, 28)
            Label("Zapisano tylko postęp przykładu na tym Macu.", systemImage: "internaldrive")
                .font(.callout).foregroundStyle(.secondary).padding(.top, 17)
            Spacer()
            Spacer().frame(maxHeight: 34)
        }
    }

    private func summary(_ receipt: Receipt) -> String {
        var lines = receipt.filed > 0 ? ["Uporządkowano \(cards(receipt.filed, accusative: true))."] : []
        if receipt.review > 0 && example.count(.inbox) != 0 {
            lines.append("Odłożono \(cards(receipt.review, accusative: true)) do przejrzenia.")
        }
        if receipt.files > 0 {
            lines.append(receipt.files == 1 ? "Dodano 1 plik." : "Dodano \(receipt.files) pliki.")
        }
        if receipt.hadStamps { lines.append("\nJeden film ze znaczkami, trzy linki i wszystkie opisy.") }
        return lines.joined(separator: " ")
    }
}
