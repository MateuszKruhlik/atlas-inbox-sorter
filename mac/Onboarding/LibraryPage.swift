import SwiftUI

struct LibraryPage: View {
    let categories: [Category]
    let back: () -> Void
    let demo: () -> Void
    let editCategories: () -> Void
    @State private var summary: LibrarySummary?
    @State private var issue: String?
    @State private var refresh = UUID()
    @State private var loading = false
    var body: some View {
        VStack(spacing: 0) {
            BackBar(title: "Twój Atlas  /  Tylko odczyt", backTitle: "Wróć do początku", back: back) {
                Button(action: editCategories) { Label("Kategorie", systemImage: "slider.horizontal.3") }
                    .buttonStyle(.glass).controlSize(.large)
                if !loading {
                    Button {
                        refresh = UUID()
                    } label: {
                        Label("Odśwież", systemImage: "arrow.clockwise")
                    }
                    .buttonStyle(.glass).controlSize(.large)
                }
            }
            if loading {
                Spacer()
                ProgressView("Łączenie z Atlasem…")
                Spacer()
            } else if let summary {
                VStack(alignment: .leading, spacing: 10) {
                    Text(summary.name).font(.system(size: 28, weight: .bold)).lineLimit(1)
                    if summary.total > 0 {
                        Text("Inbox · \(cards(summary.total))").font(.title3.bold())
                        if summary.total > 10 {
                            Text("Pokazujemy pierwsze 10 kart.").foregroundStyle(.secondary)
                        }
                        InboxPreview(items: summary.items, categories: categories)
                    } else {
                        ContentUnavailableView(
                            "Inbox jest pusty", systemImage: "tray",
                            description: Text("Zapisz w Atlasie zdjęcie, film albo link i odśwież podgląd."))
                    }
                    if !summary.folders.isEmpty {
                        Text("Widoki w Atlasie · \(summary.folders.joined(separator: "  ·  "))")
                            .foregroundStyle(.secondary).lineLimit(2)
                    }
                }.padding(.horizontal, 44).padding(.top, 14)
            } else if let issue {
                Spacer()
                Image(systemName: "link.badge.plus").font(.system(size: 46)).foregroundStyle(.secondary)
                Text("Sprawdź połączenie z Atlasem").font(.title.bold()).padding(.top, 17)
                Text(issue).font(.system(size: 15)).foregroundStyle(.secondary).lineSpacing(3)
                    .multilineTextAlignment(.center).frame(maxWidth: 420).padding(.top, 7)
                Text("W ustawieniach Atlasu sprawdź, czy serwer MCP jest włączony.")
                    .foregroundStyle(.secondary).padding(.top, 6)
                Button("Spróbuj ponownie") { refresh = UUID() }.buttonStyle(.glassProminent)
                    .tint(.blue).controlSize(.large).padding(.top, 20)
                Spacer()
            }
            HStack {
                Label("Podgląd nie zmienia kart w Atlasie.", systemImage: "lock")
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Otwórz przykład", action: demo).buttonStyle(.glass).controlSize(.large)
            }.padding(.horizontal, 40).padding(.vertical, 22)
        }
        .task(id: refresh) {
            loading = true
            summary = nil
            issue = nil
            do {
                #if PROOF
                    if let sample = Proof.library {
                        summary = sample
                        loading = false
                        return
                    }
                #endif
                let info = try await AtlasRead.fetch()
                guard !Task.isCancelled else { return }
                summary = info
            } catch {
                guard !Task.isCancelled else { return }
                issue = error.localizedDescription
            }
            loading = false
        }
    }
}

private struct InboxPreview: View {
    let items: [InboxSummary]
    let categories: [Category]
    @State private var showSuggestions = false
    @State private var proposals: [String: Set<String>]?

    var body: some View {
        HStack {
            Text("Dopasowanie na tym Macu na podstawie tytułów i tagów.")
                .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Spacer()
            if showSuggestions && proposals == nil { ProgressView().controlSize(.small) }
            Button(showSuggestions ? "Ukryj propozycje" : "Pokaż propozycje") {
                showSuggestions.toggle()
            }.buttonStyle(.glass)
        }
        List(Array(items.enumerated()), id: \.offset) { index, item in
            HStack(spacing: 10) {
                Image(systemName: icon(item.kind)).frame(width: 26).foregroundStyle(.secondary)
                VStack(alignment: .leading, spacing: 3) {
                    Text(item.title).lineLimit(1).help(item.title)
                    if !item.tags.isEmpty {
                        let tags = item.tags.joined(separator: " · ")
                        Text(tags).font(.caption).foregroundStyle(.secondary).lineLimit(1).help(tags)
                    }
                }
                Spacer()
                if showSuggestions, let proposals {
                    let names = categories.filter { proposals[String(index)]?.contains($0.id) == true }
                        .map(\.name).joined(separator: " · ")
                    if names.isEmpty {
                        Text("Brak propozycji").foregroundStyle(.secondary)
                    } else {
                        Text(names).fontWeight(.medium).lineLimit(2).help(names)
                            .multilineTextAlignment(.trailing).frame(maxWidth: 250, alignment: .trailing)
                            .accessibilityLabel("Proponowane kategorie, \(names)")
                    }
                }
            }.frame(minHeight: 40)
        }.clipShape(RoundedRectangle(cornerRadius: 16))
            .onAppear {
                #if PROOF
                    if Proof.library != nil { showSuggestions = true }
                #endif
            }
            .task(id: showSuggestions ? categories : nil) {
                proposals = nil
                guard showSuggestions else { return }
                let texts = Dictionary(
                    uniqueKeysWithValues: items.enumerated().map { index, item in
                        (String(index), ([item.title] + item.tags).joined(separator: " "))
                    })
                let matches = await LocalSuggestions.shared.matches(texts, categories: categories)
                if !Task.isCancelled { proposals = matches }
            }
    }

    private func icon(_ kind: String) -> String {
        switch kind.lowercased() {
        case "link": return "link"
        case "video": return "film"
        case "image": return "photo"
        default: return "doc"
        }
    }
}
