import Foundation

func cards(_ n: Int, accusative: Bool = false) -> String {
    if n == 1 { return accusative ? "1 kartę" : "1 karta" }
    return "\(n) " + ((2...4).contains(n % 10) && !(12...14).contains(n % 100) ? "karty" : "kart")
}

struct Category: Codable, Identifiable, Hashable, Sendable {
    let id: String
    var name: String
    var symbol: String
    var enabled = true
    var custom = false
    var hint = ""

    static let defaults: [Category] = [
        .init(
            id: "hardware", name: "Hardware", symbol: "hifispeaker",
            hint: "Urządzenia, obudowy, pokrętła i fizyczne przyciski."),
        .init(
            id: "mobile", name: "Mobile apps", symbol: "iphone",
            hint: "Ekrany aplikacji na telefony i tablety."),
        .init(
            id: "web", name: "Web apps", symbol: "macwindow",
            hint: "Panele, edytory i narzędzia w przeglądarce."),
        .init(
            id: "website", name: "Websites", symbol: "safari",
            hint: "Strony produktowe, portfolio i sklepy internetowe."),
        .init(
            id: "type", name: "Typography", symbol: "textformat",
            hint: "Kroje pisma, liternictwo i zestawienia fontów."),
        .init(
            id: "layout", name: "Layout", symbol: "rectangle.split.2x2",
            hint: "Siatki, odstępy i hierarchia treści."),
        .init(
            id: "motion", name: "Motion", symbol: "play.rectangle",
            hint: "Animacje, przejścia i mikrointerakcje."),
    ]

    static func nameIssue(_ name: String, among categories: [Category], except id: String?) -> String? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return "Wpisz nazwę kategorii." }
        if trimmed.count > 32 { return "Skróć nazwę do 32 znaków." }
        func key(_ value: String) -> String {
            value.split(whereSeparator: \.isWhitespace).joined(separator: " ").lowercased()
        }
        let proposed = key(trimmed)
        if proposed == "do przejrzenia" {
            return "„Do przejrzenia” to status karty. Wybierz inną nazwę."
        }
        if categories.contains(where: { $0.id != id && key($0.name) == proposed }) {
            return "Taka kategoria już istnieje. Wpisz inną nazwę."
        }
        return nil
    }

    static func canName(_ name: String, among categories: [Category], except id: String?) -> Bool {
        nameIssue(name, among: categories, except: id) == nil
    }
}

struct Sample: Identifiable {
    let id: String
    let title: String
    let caption: String
    let reason: String
    let suggestions: Set<String>
    var addsFile: Bool = false
    var count: Int { id == "stamps" ? 3 : 1 }

    static let all: [Sample] = [
        .init(
            id: "stamps", title: "Album ze znaczkami", caption: "3 źródła · 1 film",
            reason: "Film jest już w bibliotece. Zachowamy trzy linki i ich opisy.", suggestions: ["motion"]),
        .init(
            id: "type", title: "Studio Forma", caption: "Strona studia",
            reason:
                "To portfolio studia architektury. Jeśli interesuje Cię krój pisma, możesz dodać drugą kategorię.",
            suggestions: ["website"]),
        .init(
            id: "dial", title: "Pokrętło głośności", caption: "Nowy plik z linku",
            reason: "Z linku pobralibyśmy jedno zdjęcie pokrętła. Oryginalny wpis zostaje.",
            suggestions: ["hardware"], addsFile: true),
        .init(
            id: "phone", title: "Licznik kroków", caption: "Ekran aplikacji",
            reason: "W widoku aplikacji mobilnej widać hierarchię wyniku i celu.",
            suggestions: ["mobile", "layout"]),
        .init(
            id: "grid", title: "Archiwum plakatów", caption: "Nowy plik z linku",
            reason: "Brakuje jednego z trzech plakatów. Dwa zapisane wcześniej zostają bez zmian.",
            suggestions: ["layout"], addsFile: true),
        .init(
            id: "wave", title: "Edytor dźwięku", caption: "Panel w przeglądarce",
            reason: "Narzędzia do edycji nagrania wskazują na aplikację webową.", suggestions: ["web"]),
        .init(
            id: "cover", title: "Pierwsze połączenie", caption: "Tylko okładka",
            reason:
                "Opis dotyczy parowania telefonu ze słuchawkami przez Bluetooth. Z filmu mamy tylko okładkę.",
            suggestions: []),
        .init(
            id: "object", title: "Obiekt 07", caption: "Zdjęcie bez opisu",
            reason: "Brakuje kontekstu. Wybierz kategorię albo odłóż zdjęcie do przejrzenia.", suggestions: []),
        .init(
            id: "letters", title: "Krój Editorial", caption: "Próbka pisma",
            reason: "Plakat przedstawia kontrast między dwiema odmianami pisma.", suggestions: ["type"]),
        .init(
            id: "layout", title: "Katalog kolorów", caption: "Układ strony",
            reason: "Próbki tworzą regularną siatkę na stronie.", suggestions: ["website", "layout"]),
    ]
}

struct Receipt: Codable, Equatable {
    let filed: Int
    let review: Int
    let files: Int
    let hadStamps: Bool
}

enum Screen: Equatable, Codable {
    case start, setup
    case review(Example.Destination)
    case result, connection
}

// Local sample state only. The live connection and its data must never be restored.
struct Trial: Codable, Equatable {
    let screen: Screen
    let example: Example
    let configureFrom: Example.Destination?
    let selection: String?
    let draft: [Category]
    var version: Int? = 3

    // v2 shipped empty built-in hints. A deliberately cleared hint in v3 must stay empty.
    static func restore(_ data: Data) throws -> Trial {
        let trial = try JSONDecoder().decode(Trial.self, from: data)
        guard trial.version == nil else { return trial }
        func upgraded(_ categories: [Category]) -> [Category] {
            categories.map { original in
                var category = original
                if category.hint.isEmpty,
                    let preset = Category.defaults.first(where: { $0.id == original.id })
                {
                    category.hint = preset.hint
                }
                return category
            }
        }
        var example = trial.example
        example.categories = upgraded(example.categories)
        return Trial(
            screen: trial.screen, example: example, configureFrom: trial.configureFrom,
            selection: trial.selection, draft: upgraded(trial.draft))
    }

    var resumable: Bool {
        switch screen {
        case .connection: return false
        case .start:
            return example.last != nil || example.categories != Category.defaults || !example.selected.isEmpty
        case .setup: return true
        case .review(let scope): return !example.batch(scope).isEmpty
        case .result: return example.last != nil
        }
    }
}

struct Example: Codable, Equatable {
    enum Destination: String, Codable { case inbox, filed, review }
    var categories = Category.defaults
    var proposals: [String: Set<String>]?
    var selected: [String: Set<String>] = [:]
    var destinations: [String: Destination] = [:]
    var excluded: Set<String> = []
    var deferUncertain = false
    var last: Receipt?
    var enabled: [Category] { categories.filter(\.enabled) }

    func items(in destination: Destination) -> [Sample] {
        Sample.all.filter { destinations[$0.id, default: .inbox] == destination }
    }
    func count(_ destination: Destination) -> Int {
        items(in: destination).reduce(0) { $0 + $1.count }
    }
    func batch(_ scope: Destination) -> [Sample] {
        guard scope == .inbox else { return items(in: scope) }
        var total = 0
        return Array(
            items(in: scope).prefix { item in
                total += item.count
                return total <= 10
            })
    }
    func picks(_ item: Sample) -> [Category] {
        let forArchive = destinations[item.id] == .filed
        let ids = selected[item.id] ?? proposals?[item.id] ?? item.suggestions
        return categories.filter { ($0.enabled || forArchive) && ids.contains($0.id) }
    }
    mutating func toggle(_ category: Category, on item: Sample) {
        // Keep hidden manual choices while the user is still editing the batch.
        // Filing below commits only the visible, enabled selection shown in the preview.
        var current = selected[item.id] ?? Set(picks(item).map(\.id))
        if !current.insert(category.id).inserted {
            guard destinations[item.id] != .filed || current.count > 1 else { return }
            current.remove(category.id)
        }
        selected[item.id] = current
        excluded.remove(item.id)
    }
    func ready(_ item: Sample) -> Bool {
        !excluded.contains(item.id) && !picks(item).isEmpty
    }
    func plan(_ scope: Destination) -> Receipt {
        let pending = batch(scope).filter { !excluded.contains($0.id) && scope != .filed }
        let ready = pending.filter(self.ready)
        return Receipt(
            filed: ready.reduce(0) { $0 + $1.count },
            review: scope == .inbox && deferUncertain
                ? pending.filter { !self.ready($0) }.reduce(0) { $0 + $1.count } : 0,
            files: ready.filter(\.addsFile).count,
            hadStamps: ready.contains { $0.id == "stamps" })
    }
    mutating func apply(_ scope: Destination) {
        let receipt = plan(scope)
        guard receipt.filed + receipt.review > 0 else { return }
        for item in batch(scope) where !excluded.contains(item.id) {
            if ready(item) {
                selected[item.id] = Set(picks(item).map(\.id))
                destinations[item.id] = .filed
            } else if scope == .inbox && deferUncertain {
                destinations[item.id] = .review
            }
        }
        last = receipt
        excluded = []
        deferUncertain = false
    }
}
