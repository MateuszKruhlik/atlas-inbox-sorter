import SwiftUI

extension Category {
    var color: Color {
        switch id {
        case "hardware": return .orange
        case "mobile": return .teal
        case "web": return .indigo
        case "website": return .blue
        case "type": return .pink
        case "layout": return .purple
        case "motion": return .red
        default: return .secondary
        }
    }
}

struct BackBar<Actions: View>: View {
    let title: String
    var backTitle = "Wstecz"
    let back: () -> Void
    @ViewBuilder var actions: () -> Actions
    var body: some View {
        HStack {
            Button(action: back) { Image(systemName: "chevron.left").fontWeight(.semibold) }
                .buttonStyle(.glass).buttonBorderShape(.circle).controlSize(.large)
                .accessibilityLabel(backTitle).help(backTitle)
                .keyboardShortcut("[", modifiers: .command)
            Text(title).font(.system(size: 13, weight: .medium)).foregroundStyle(.secondary).lineLimit(1)
            Spacer()
            actions()
        }.padding(.horizontal, 28).padding(.bottom, 10)
    }
}

struct Categories: View {
    @Binding var categories: [Category]
    let batchCount: Int?
    var library = false
    let back: () -> Void
    let proceed: ([String: Set<String>]) -> Void
    @State private var editing: Category?
    @State private var explanation = false
    @State private var applying = false
    private var any: Bool { categories.contains(where: \.enabled) }

    var body: some View {
        VStack(spacing: 0) {
            BackBar(
                title: library ? "Twój Atlas  /  Tylko odczyt" : "Przykład",
                backTitle: "Wróć bez zapisywania zmian", back: back
            ) {
                Button {
                    editing = Category(id: UUID().uuidString, name: "", symbol: "tag", custom: true)
                } label: {
                    Label("Dodaj kategorię", systemImage: "plus")
                }.buttonStyle(.glass).controlSize(.large).keyboardShortcut("n")
            }
            VStack(alignment: .leading, spacing: 5) {
                Text("Kategorie").font(.system(size: 30, weight: .bold)).tracking(-0.6)
                    .accessibilityAddTraits(.isHeader)
                Text("Wybierz te, których używasz. Jedna karta może pasować do kilku kategorii.")
                    .font(.system(size: 15)).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }.frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 44).padding(.top, 6).padding(.bottom, 18)
            ScrollViewReader { reader in
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach($categories) { $category in
                            row($category).id(category.id)
                            if category.id != categories.last?.id { Divider().padding(.leading, 48) }
                        }
                    }.frame(maxWidth: .infinity).background(.background, in: .rect(cornerRadius: 16))
                        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(.primary.opacity(0.09)))
                        .padding(.horizontal, 40)
                }.scrollBounceBehavior(.basedOnSize)
                    .onChange(of: categories.count) { preceding, count in
                        if count > preceding, let last = categories.last {
                            reader.scrollTo(last.id, anchor: .bottom)
                        }
                    }
            }
            HStack(spacing: 12) {
                if !any {
                    Label("Wybierz przynajmniej jedną kategorię.", systemImage: "exclamationmark.circle")
                        .foregroundStyle(.secondary)
                } else {
                    Button {
                        explanation.toggle()
                    } label: {
                        Label("Jak działa dopasowanie?", systemImage: "info.circle")
                    }
                    .buttonStyle(.link)
                    .popover(isPresented: $explanation) {
                        VStack(alignment: .leading, spacing: 9) {
                            Label("Tylko na tym Macu", systemImage: "desktopcomputer").font(.headline)
                            Text(
                                "Możesz pisać po polsku lub angielsku. Jeśli dodasz opis, użyjemy go zamiast nazwy. Zachowamy Twój tekst."
                            )
                            Text(
                                "Znamy wybrane pary pojęć, np. „pokrętło głośności” i „volume knob”. Przy innych opisach możemy skorzystać z języków tłumaczenia zainstalowanych na Macu."
                            )
                            Text(
                                library
                                    ? "W Atlasie porównujemy wyłącznie tytuły i tagi. Te propozycje nie zmieniają biblioteki."
                                    : "Przykład ma gotowe przypisania. Własne i zmienione kategorie dopasowujemy do tekstów kart. Twoje ręczne wybory zostają."
                            )
                            Text(
                                "Wyłączenie kategorii pomija ją przy porządkowaniu. Wcześniej uporządkowane karty zachowują swoje kategorie."
                            )
                        }.fixedSize(horizontal: false, vertical: true).padding(18).frame(width: 310)
                    }
                }
                Spacer()
                if applying { ProgressView().controlSize(.small).accessibilityLabel("Dopasowuję kategorie") }
                Button(batchCount.map { "Sprawdź \(cards($0, accusative: true))" } ?? "Zapisz kategorie") {
                    applying = true
                }
                .buttonStyle(.glassProminent).tint(.blue).controlSize(.extraLarge)
                .keyboardShortcut(.defaultAction).disabled(!any)
            }.padding(.horizontal, 40).padding(.vertical, 19)
        }
        .disabled(applying)
        .task(id: applying) {
            guard applying else { return }
            let picks = await Sample.proposals(for: categories)
            guard !Task.isCancelled else { return }
            proceed(picks)
        }
        .sheet(item: $editing) { category in
            CategoryEditor(initial: category, categories: $categories)
        }
        #if PROOF
            .onAppear { if let demo = Proof.editorDraft { editing = demo } }
        #endif
    }

    private func row(_ binding: Binding<Category>) -> some View {
        let category = binding.wrappedValue
        return HStack(spacing: 12) {
            Toggle(category.name, isOn: binding.enabled).labelsHidden()
                .toggleStyle(.checkbox).tint(.copper)
                .help(category.enabled ? "Wyłącz \(category.name)" : "Włącz \(category.name)")
            Button {
                editing = category
            } label: {
                HStack(spacing: 11) {
                    Image(systemName: category.symbol).font(.system(size: 16, weight: .medium))
                        .foregroundStyle(category.enabled ? category.color : .secondary)
                        .frame(width: 23).accessibilityHidden(true)
                    Text(category.name).font(.system(size: 14, weight: .semibold)).lineLimit(2)
                        .frame(width: 145, alignment: .leading)
                        .foregroundStyle(category.enabled ? .primary : .secondary)
                    Text(category.hint.isEmpty ? "Dodaj opis" : category.hint).font(.system(size: 13))
                        .lineLimit(2).foregroundStyle(.secondary).frame(
                            maxWidth: .infinity, alignment: .leading)
                    Image(systemName: "pencil").font(.system(size: 14))
                        .foregroundStyle(.secondary).frame(width: 24, height: 28)
                }.frame(minHeight: 47).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Edytuj \(category.name)")
            .accessibilityValue(category.hint)
            .help([category.name, category.hint].filter { !$0.isEmpty }.joined(separator: "\n"))
        }.padding(.horizontal, 16)
    }
}
private struct CategoryEditor: View {
    @Environment(\.dismiss) private var dismiss
    @Binding var categories: [Category]
    @State private var draft: Category
    @State private var request: String?
    @State private var suggestion: DescriptionSuggestion?
    @State private var matches: [String]?
    @FocusState private var focused: Bool
    init(initial: Category, categories: Binding<[Category]>) {
        _draft = State(initialValue: initial)
        _categories = categories
    }
    private var isNew: Bool { !categories.contains { $0.id == draft.id } }
    private var issue: String? { Category.nameIssue(draft.name, among: categories, except: draft.id) }
    private var hint: String { draft.hint.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var valid: Bool { issue == nil && hint.count <= 200 }
    private var saveTitle: String {
        if isNew && hint.isEmpty && suggestion?.text != nil { return "Dodaj bez opisu" }
        return isNew ? "Dodaj" : "Zapisz"
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(isNew ? "Dodaj kategorię" : "Edytuj kategorię").font(.title.bold())
                .accessibilityAddTraits(.isHeader)
            VStack(alignment: .leading, spacing: 7) {
                Text("Nazwa").font(.headline)
                TextField("Np. Parowanie urządzeń", text: $draft.name)
                    .textFieldStyle(.roundedBorder).controlSize(.large).focused($focused)
                    .accessibilityLabel("Nazwa kategorii")
                if let issue, !draft.name.isEmpty {
                    Label(issue, systemImage: "exclamationmark.circle").foregroundStyle(.red)
                }
            }
            VStack(alignment: .leading, spacing: 7) {
                HStack {
                    Text("Opis").font(.headline)
                    Text("(opcjonalnie)").foregroundStyle(.secondary)
                    Spacer()
                    if request != nil { ProgressView().controlSize(.small) }
                    Button {
                        suggestion = nil
                        request = draft.name
                    } label: {
                        Label("Podpowiedz opis", systemImage: "wand.and.stars")
                    }
                    .buttonStyle(.link).disabled(issue != nil || request != nil)
                    .help(
                        "Podpowiedź powstaje tylko z nazwy. Zachowasz własny opis, dopóki sam go nie zastąpisz."
                    )
                }
                TextField(
                        "Możesz pisać po polsku, np. „Pierwsze połączenie telefonu ze słuchawkami”.",
                    text: $draft.hint, axis: .vertical
                )
                .textFieldStyle(.roundedBorder).controlSize(.large).lineLimit(3...4)
                .accessibilityLabel("Opis kategorii")
                if hint.count > 200 {
                    Label("Skróć opis do 200 znaków.", systemImage: "exclamationmark.circle")
                        .foregroundStyle(.red)
                }
            }
            if let suggestion {
                proposal(suggestion)
            } else {
                Label {
                    if issue != nil || hint.count > 200 {
                        Text("Możesz zacząć od samej nazwy. Opis doprecyzuje, czego szukasz.")
                    } else if !draft.enabled {
                        Text("Włącz kategorię na liście, by otrzymywać podpowiedzi.")
                    } else if let matches, let title = matches.first {
                        Text(
                            "Pasuje do karty „\(title)”"
                                + (matches.count > 1 ? " i innych kart z przykładu." : " z przykładu."))
                    } else if matches == nil {
                        Text("Sprawdzam przykładowe karty…")
                    } else {
                        Text("Brak dopasowań w przykładzie. Kategorię możesz też wybrać ręcznie.")
                    }
                } icon: {
                    Image(systemName: "info.circle")
                }
                .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                .frame(minHeight: 34, alignment: .topLeading)
            }
            HStack {
                Spacer()
                Button("Anuluj") { dismiss() }.keyboardShortcut(.cancelAction).buttonStyle(.glass)
                Button(saveTitle) {
                    draft.name = draft.name.trimmingCharacters(in: .whitespacesAndNewlines)
                    draft.hint = hint
                    if let i = categories.firstIndex(where: { $0.id == draft.id }) {
                        categories[i] = draft
                    } else {
                        categories.append(draft)
                    }
                    dismiss()
                }.buttonStyle(.glassProminent).tint(.blue).keyboardShortcut(.defaultAction).disabled(!valid)
            }.controlSize(.large)
        }.padding(26).frame(width: 472).onAppear { focused = true }
            #if PROOF
                .onAppear { if Proof.askForHint { request = draft.name } }
            #endif
            .onChange(of: draft) { _, _ in
                request = nil
                suggestion = nil
                matches = nil
            }
            .task(id: request) {
                guard let name = request else { return }
                let proposed = await DescriptionSuggestion.make(for: name)
                guard !Task.isCancelled, request == name, draft.name == name else { return }
                suggestion = proposed
                request = nil
            }
            .task(id: draft) {
                guard valid, draft.enabled else {
                    matches = []
                    return
                }
                let current = draft
                do { try await Task.sleep(for: .milliseconds(200)) } catch { return }
                let proposals = await Sample.proposals(for: [current])
                guard !Task.isCancelled, current == draft else { return }
                matches = Sample.all.filter { proposals[$0.id]?.contains(current.id) == true }.map(\.title)
            }
    }

    private func proposal(_ proposed: DescriptionSuggestion) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                Text(proposed.sourceTitle)
                    .font(.subheadline.bold()).foregroundStyle(.secondary)
                Spacer()
                Button {
                    suggestion = nil
                } label: {
                    Image(systemName: "xmark.circle.fill")
                }
                .buttonStyle(.plain).foregroundStyle(.secondary).accessibilityLabel("Odrzuć propozycję")
            }
            if let text = proposed.text {
                if text == hint {
                    Text("Twój opis jest już zgodny z podpowiedzią.")
                } else {
                    Text(text).fixedSize(horizontal: false, vertical: true)
                    Button(hint.isEmpty ? "Użyj opisu" : "Zastąp opis") {
                        draft.hint = text
                        suggestion = nil
                    }.buttonStyle(.link)
                }
            } else {
                Text("Nie mam trafnej podpowiedzi. Możesz zostawić opis pusty.")
                    .fixedSize(horizontal: false, vertical: true)
            }
        }.padding(12).background(.quaternary.opacity(0.65), in: .rect(cornerRadius: 12))
    }

}

extension DescriptionSuggestion {
    fileprivate var sourceTitle: String {
        switch self {
        case .generated: "Propozycja Apple Intelligence"
        case .catalog: "Podpowiedź z lokalnej listy"
        case .unavailable: "Podpowiedź opisu"
        }
    }
}
