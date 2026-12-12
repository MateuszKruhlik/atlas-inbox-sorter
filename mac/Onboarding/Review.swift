import AVKit
import SwiftUI

struct Review: View {
    @Binding var example: Example
    let scope: Example.Destination
    let back: () -> Void
    let editCategories: () -> Void
    let finish: () -> Void
    @Binding var selection: String?
    @State private var sources = false
    @State private var editor = false
    @State private var filterID = ""
    private var archive: Bool { scope == .filed }
    private var batch: [Sample] {
        let all = example.batch(scope)
        if !archive || filterID.isEmpty { return all }
        return all.filter { item in example.picks(item).contains(where: { $0.id == filterID }) }
    }
    private var plan: Receipt { example.plan(scope) }
    private var actionCount: Int { plan.filed + plan.review }
    private var uncertain: Int {
        batch.filter { !example.excluded.contains($0.id) && example.picks($0).isEmpty }.reduce(0) {
            $0 + $1.count
        }
    }
    private var title: String {
        switch scope {
        case .filed: return "Przykład  /  Uporządkowane"
        case .review: return "Przykład  /  Do przejrzenia"
        case .inbox:
            let total = example.count(.inbox)
            let shown = batch.reduce(0) { $0 + $1.count }
            return shown == total
                ? "Przykład  /  Inbox · \(cards(total))" : "Przykład  /  \(shown) z \(total) kart w Inboxie"
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            BackBar(title: title, back: back) {
                if archive {
                    Picker("Pokaż kategorię", selection: $filterID) {
                        Text("Wszystkie kategorie").tag("")
                        ForEach(example.categories) { category in
                            if example.items(in: .filed).contains(where: {
                                example.picks($0).contains(category)
                            }) {
                                Text(category.name).tag(category.id)
                            }
                        }
                    }.labelsHidden().pickerStyle(.menu).frame(width: 174)
                        .onChange(of: filterID) { _, _ in
                            if !batch.contains(where: { $0.id == selection }) { selection = batch.first?.id }
                        }
                }
                Button(action: editCategories) { Label("Kategorie", systemImage: "slider.horizontal.3") }
                    .buttonStyle(.glass).controlSize(.large)
            }
            HStack(alignment: .top, spacing: 22) {
                List(batch, selection: $selection) { item in
                    HStack(spacing: 10) {
                        Study(id: item.id, thumbnail: true).frame(width: 57, height: 38)
                            .clipShape(RoundedRectangle(cornerRadius: 7))
                            .overlay(RoundedRectangle(cornerRadius: 7).stroke(.primary.opacity(0.09)))
                        VStack(alignment: .leading, spacing: 3) {
                            Text(item.title).font(.system(size: 13, weight: .medium)).lineLimit(1)
                                .help(item.title)
                            Text(subtitle(item)).font(.system(size: 11.5)).foregroundStyle(.secondary)
                                .lineLimit(
                                    1)
                        }
                        Spacer(minLength: 0)
                        if !archive && !example.ready(item) {
                            let skipped = example.excluded.contains(item.id)
                            Image(systemName: skipped ? "minus.circle" : "questionmark.circle")
                                .accessibilityLabel(skipped ? "Pominięta" : "Wybierz kategorię")
                        }
                    }.frame(height: 50).contentShape(Rectangle()).tag(item.id)
                }.listStyle(.sidebar).scrollContentBackground(.hidden)
                    .frame(width: 276).background(.quaternary.opacity(0.65), in: .rect(cornerRadius: 20))
                    .accessibilityLabel("Materiały w przykładzie")
                if let item = batch.first(where: { $0.id == selection }) ?? batch.first {
                    details(item).id(item.id)
                }
            }.padding(.horizontal, 26).frame(maxHeight: .infinity)
            if archive {
                HStack {
                    Text("Poprawki zapisują się tylko w przykładzie.").foregroundStyle(.secondary)
                    Spacer()
                    Button("Wróć do wyniku", action: back).controlSize(.large).buttonStyle(.glass)
                }.padding(.horizontal, 32).padding(.vertical, 19)
            } else {
                footer
            }
        }
        .onAppear {
            #if PROOF
                if let id = Proof.selectedStudy { selection = id }
                if archive && Proof.showMotion {
                    filterID = "motion"
                    precondition(batch.map(\.id) == ["stamps"] && batch.first?.count == 3)
                }
            #endif
            if !batch.contains(where: { $0.id == selection }) { selection = batch.first?.id }
        }
        .sheet(isPresented: $sources) { Sources() }
    }

    private func subtitle(_ item: Sample) -> String {
        if !archive && example.excluded.contains(item.id) { return "Pominięto" }
        if example.picks(item).isEmpty {
            return example.deferUncertain && scope == .inbox ? "Do przejrzenia" : "Wybierz kategorię"
        }
        return item.caption
    }
    private func details(_ item: Sample) -> some View {
        GeometryReader { geo in
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text(item.title).font(.system(size: 21, weight: .bold)).tracking(-0.4)
                            .accessibilityAddTraits(.isHeader)
                        Spacer(minLength: 4)
                        if !archive {
                            let skipped = example.excluded.contains(item.id)
                            Button(skipped ? "Przywróć" : "Pomiń") {
                                if skipped {
                                    example.excluded.remove(item.id)
                                } else {
                                    example.excluded.insert(item.id)
                                }
                            }.controlSize(.regular).buttonStyle(.glass)
                        }
                    }
                    Group {
                        if item.id == "stamps" { StampFilm() } else { Study(id: item.id) }
                    }.aspectRatio(1.5, contentMode: .fit)
                        .clipShape(RoundedRectangle(cornerRadius: 14))
                        .frame(maxWidth: .infinity, maxHeight: min(440, max(188, geo.size.height - 158)))
                    HStack(spacing: 7) {
                        if example.picks(item).isEmpty {
                            Label("Bez kategorii", systemImage: "questionmark.circle").foregroundStyle(
                                .secondary)
                        } else {
                            ScrollView(.horizontal) {
                                HStack(spacing: 6) {
                                    ForEach(example.picks(item)) { cat in
                                        HStack(spacing: 6) {
                                            Image(systemName: cat.symbol).foregroundStyle(cat.color)
                                                .accessibilityHidden(true)
                                            Text(cat.name).fontWeight(.medium)
                                        }.padding(.horizontal, 10).frame(height: 29)
                                            .background(.quaternary, in: .capsule)
                                    }
                                }
                            }.scrollBounceBehavior(.basedOnSize)
                        }
                        Spacer(minLength: 0)
                        Button(example.picks(item).isEmpty ? "Wybierz" : "Zmień") { editor.toggle() }
                            .buttonStyle(.glass).accessibilityLabel("Zmień kategorie materiału")
                            .popover(isPresented: $editor) { choices(item) }
                    }.frame(height: 32)
                    Text(reason(item)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    if item.id == "stamps" {
                        Button {
                            sources = true
                        } label: {
                            Label("Pokaż 3 źródła i opisy", systemImage: "link")
                        }
                        .buttonStyle(.link)
                    }
                }.padding(.vertical, 6).padding(.trailing, 6).frame(maxWidth: .infinity, alignment: .leading)
            }.scrollBounceBehavior(.basedOnSize)
        }
    }

    private func reason(_ item: Sample) -> String {
        if archive {
            if item.id == "stamps" {
                return "W przykładzie jest jeden film. Wszystkie trzy posty mają swoje opisy."
            }
            return item.addsFile
                ? "Dołączono przykładowy plik. Zachowano link i opis."
                : "Zachowano materiał z wybranymi kategoriami."
        }
        if example.excluded.contains(item.id) {
            return "Pominięte przy tej próbie. Materiał pozostanie na miejscu."
        }
        if item.id == "stamps" && !example.picks(item).isEmpty { return item.reason }
        if example.selected[item.id] != nil {
            return example.picks(item).isEmpty
                ? "Wybierz kategorię lub zostaw na później." : "Użyjemy wybranych przez Ciebie kategorii."
        }
        if example.picks(item).isEmpty && !item.suggestions.isEmpty {
            return "Nie ma dopasowania wśród wybranych kategorii. Możesz przypisać kartę ręcznie."
        }
        if example.picks(item).contains(where: { !Category.defaults.contains($0) }) {
            return "Dopasowano do tekstu karty. \(item.reason)"
        }
        return item.reason
    }

    private func choices(_ item: Sample) -> some View {
        let options = example.categories.filter { $0.enabled || (archive && example.picks(item).contains($0)) }
        return VStack(alignment: .leading, spacing: 12) {
            Text("Kategorie materiału").font(.headline)
            if archive {
                Text("Zostaw co najmniej jedną kategorię.").font(.caption).foregroundStyle(.secondary)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(options) { cat in
                        Toggle(
                            isOn: Binding(
                                get: { example.picks(item).contains(cat) },
                                set: { enabled in
                                    if !enabled && filterID == cat.id { filterID = "" }
                                    example.toggle(cat, on: item)
                                })
                        ) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(cat.name)
                                if !cat.hint.isEmpty {
                                    Text(cat.hint).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                                        .help(cat.hint)
                                }
                            }
                        }.toggleStyle(.checkbox).disabled(archive && example.picks(item) == [cat])
                    }
                }.padding(3).frame(maxWidth: .infinity, alignment: .leading)
            }.frame(
                height: min(CGFloat(options.count * 30 + options.filter { !$0.hint.isEmpty }.count * 26), 300))
            HStack {
                Button("Edytuj zestaw") {
                    editor = false
                    editCategories()
                }.buttonStyle(.link)
                Spacer()
                Button("Gotowe") { editor = false }.keyboardShortcut(.defaultAction)
            }
        }.frame(width: 235).padding(18)
    }

    private var footer: some View {
        VStack(spacing: 8) {
            HStack {
                VStack(alignment: .leading, spacing: 5) {
                    if uncertain > 0 && scope == .inbox {
                        Toggle(
                            "Odłóż \(cards(uncertain, accusative: true)) do przejrzenia",
                            isOn: $example.deferUncertain
                        )
                        .toggleStyle(.checkbox)
                    }
                    let remaining = example.count(scope) - actionCount
                    Text(
                        "Nowe pliki (\(plan.files))  ·  \(scope == .inbox ? "Inbox" : "Do przejrzenia") po próbie (\(remaining))"
                    )
                    .foregroundStyle(.secondary).monospacedDigit()
                }
                Spacer()
                Button(
                    actionCount == 0
                        ? "Brak kart do zapisania" : "Uporządkuj \(cards(actionCount, accusative: true))",
                    action: finish
                )
                .buttonStyle(.glassProminent).controlSize(.extraLarge).tint(.blue)
                .disabled(actionCount == 0)
                .help("Zmieni się tylko przykład na tym Macu")
            }
        }.padding(.horizontal, 34).padding(.vertical, 20)
    }
}

private struct Sources: View {
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            Text("Jeden film, trzy źródła").font(.title2.bold())
            Text("Każdy wpis zachowuje osobną notatkę. To fikcyjne źródła do ćwiczenia.").foregroundStyle(
                .secondary)
            ForEach(
                Array(
                    [
                        "Ruch papieru przy otwieraniu albumu.", "Zachować odstęp między kolejnymi znaczkami.",
                        "Sprawdzić miękki cień w końcowej klatce.",
                    ].enumerated()), id: \.offset
            ) { i, note in
                Divider()
                VStack(alignment: .leading, spacing: 4) {
                    Text(["X", "Pinterest", "Instagram"][i]).font(.headline)
                    Text(note)
                    Text("example.org/album/\(i + 1)").font(.caption).foregroundStyle(.secondary).textSelection(
                        .enabled)
                }
            }
            HStack {
                Spacer()
                Button("Gotowe") { dismiss() }.buttonStyle(.glass).keyboardShortcut(.defaultAction)
            }
        }.padding(25).frame(width: 440)
    }
}

private struct StampFilm: View {
    @State private var player: AVPlayer?
    var body: some View {
        ZStack {
            if let player {
                MovieView(player: player)
            } else {
                Study(id: "stamps")
                Button {
                    if let url = Bundle.main.url(forResource: "stamps", withExtension: "mp4") {
                        let p = AVPlayer(url: url)
                        player = p
                        p.play()
                    }
                } label: {
                    Image(systemName: "play.fill").font(.system(size: 21)).padding(8)
                }.buttonStyle(.glass).buttonBorderShape(.circle).controlSize(.extraLarge)
                    .accessibilityLabel("Odtwórz film o znaczkach").help("Odtwórz 4 sekundy")
            }
        }.onDisappear { player?.pause() }
            .onReceive(NotificationCenter.default.publisher(for: AVPlayerItem.didPlayToEndTimeNotification)) {
                event in
                if let finished = event.object as? AVPlayerItem, finished === player?.currentItem {
                    player = nil
                }
            }
    }
}

struct MovieView: NSViewRepresentable {
    let player: AVPlayer

    func makeNSView(context: Context) -> AVPlayerView {
        let view = AVPlayerView()
        view.controlsStyle = .floating
        view.videoGravity = .resizeAspect
        view.player = player
        return view
    }

    func updateNSView(_ view: AVPlayerView, context: Context) {
        if view.player !== player { view.player = player }
    }

    static func dismantleNSView(_ view: AVPlayerView, coordinator: ()) {
        view.player?.pause()
        view.player = nil
    }
}
