import Foundation
import NaturalLanguage

/// Local text hints, never a decision to file a card. No assets are requested or downloaded.
actor LocalSuggestions {
    static let shared = LocalSuggestions()
    private let translate: @Sendable (String) async -> String?

    init(translate: @escaping @Sendable (String) async -> String? = CategoryTranslation.otherLanguage) {
        self.translate = translate
    }

    private struct Topic {
        let id: String
        let hint: String
        let stems: [String]
    }

    private static let topics: [Topic] = [
        .init(
            id: "pairing", hint: "Wyszukiwanie urządzeń, parowanie i ponowne łączenie przez Bluetooth.",
            stems: ["parowan", "pairing", "bluetooth", "ble", "laczno", "polaczen"]),
        .init(
            id: "onboarding",
            hint: "Pierwsze uruchomienie, wprowadzenie do produktu i kolejne kroki konfiguracji.",
            stems: ["onboarding", "wdrozen", "wprowadzen"]),
        .init(
            id: "hardware", hint: "Urządzenia fizyczne, obudowy, przyciski i pokrętła oraz ich obsługa.",
            stems: [
                "hardware", "urzadzen", "device", "obudow", "enclosure", "przycisk", "button", "pokret", "knob",
                "sluchawk", "headphone",
            ]),
        .init(
            id: "mobile", hint: "Aplikacje mobilne, ekrany telefonu i wzorce interakcji na iOS i Androidzie.",
            stems: ["mobile", "mobiln", "ios", "android", "iphone", "smartfon"]),
        .init(
            id: "web", hint: "Aplikacje w przeglądarce, panele, edytory i narzędzia webowe.",
            stems: ["dashboard", "panel", "edytor", "editor", "webapp"]),
        .init(
            id: "website", hint: "Strony internetowe, witryny, landing pages i portfolio.",
            stems: ["website", "stron", "witryn", "landing", "portfolio"]),
        .init(
            id: "type", hint: "Kroje pisma, liternictwo, skład tekstu i hierarchia typograficzna.",
            stems: ["typograf", "typograph", "font", "pism", "kroj", "litern", "lettering", "typeface"]),
        .init(
            id: "layout", hint: "Układ treści, siatki, odstępy, kompozycja i hierarchia elementów.",
            stems: ["layout", "uklad", "siatk", "grid", "odstep", "spacing", "kompozyc", "composition"]),
        .init(
            id: "motion", hint: "Animacje, przejścia, mikrointerakcje i ruch w interfejsach.",
            stems: ["motion", "animac", "animat", "przejsc", "transition", "mikrointerakc", "microinteract"]),
        .init(
            id: "photo", hint: "Fotografie, kadrowanie, światło i techniki fotograficzne.",
            stems: ["fotograf", "photograph", "photography", "kadrow", "kadr", "portrait", "portret"]),
        .init(
            id: "architecture", hint: "Architektura budynków, wnętrza, fasady i detale przestrzeni.",
            stems: ["architektur", "architectur", "budyn", "building", "wnetrz", "interior", "fasad", "facade"]),
    ]

    // Generic metadata cannot identify a subject. In particular a photo is not evidence of photography.
    private static let ignored: Set<String> = [
        "i", "a", "w", "we", "z", "ze", "na", "do", "od", "o", "po", "przez", "oraz", "dla", "to", "the", "and",
        "of", "for", "in", "with",
        "pierwsze", "pierwszy", "first", "nowy", "nowa", "new", "karta", "karty", "card", "opis", "opisu",
        "description",
        "zdjecie", "zdjecia", "photo", "image", "obraz", "obiekt", "object", "ekran", "screen", "design", "ui",
        "ux", "inspiracje", "inspiration",
        "detale", "detail", "details", "konfiguracja", "configuration", "produkt", "produktu", "product",
        "aplikacja", "aplikacji", "app", "apps",
    ]

    private var embedding: NLContextualEmbedding?
    private var checkedEmbedding = false
    private var vectors: [String: [Double]] = [:]
    private static let appNames: Set<String> = ["aplikacje", "aplikacja", "applications", "apps"]
    private static let appsHint = "Aplikacje mobilne i webowe, ich ekrany i funkcje."

    func description(for name: String) async -> String? {
        guard !Task.isCancelled else { return nil }
        let text = Self.bounded(name, length: 96)
        let precise = DesignPhrase.meanings(Self.tokens(text))
        if !precise.isEmpty {
            guard precise.count == 1, let index = precise.first,
                Self.qualifiers(in: text, phrases: precise).isEmpty
            else { return nil }
            return DesignPhrase.all[index].description
        }
        if Self.appNames.contains(Self.tokens(text).joined(separator: " ")) {
            return Self.appsHint
        }
        let signals = Self.signals(text)
        // "Urządzenia" is context for pairing, not a second candidate about all hardware.
        let candidates = Self.topics.filter {
            signals.contains($0.id) && !($0.id == "hardware" && signals.contains("pairing"))
        }
        guard let first = candidates.first else { return nil }
        var best = first
        // Contextual vectors are not calibrated sentence similarities. Use them only to order
        // already grounded catalog entries, never to invent a topic for an unknown name.
        if candidates.count > 1, let query = vector(text) {
            var bestScore = -Double.infinity
            for candidate in candidates {
                if let target = vector(candidate.hint) {
                    let score = zip(query, target).reduce(0) { $0 + $1.0 * $1.1 }
                    if score > bestScore {
                        best = candidate
                        bestScore = score
                    }
                }
            }
        }
        if let standard = Category.defaults.first(where: { $0.id == best.id }), !standard.hint.isEmpty {
            return standard.hint
        }
        return best.hint
    }

    private struct Profile {
        let id: String
        let phrases: Set<Int>
        let topics: Set<String>
        let terms: Set<String>

        init(id: String, text: String, topics: Set<String>) {
            self.id = id
            self.phrases = DesignPhrase.meanings(LocalSuggestions.tokens(text))
            self.topics = topics
            self.terms = LocalSuggestions.qualifiers(in: text, phrases: phrases)
        }
    }

    private static func canonical(_ term: String) -> String {
        if term.hasPrefix("drewn") || term == "wooden" { return "wood" }
        if term.hasPrefix("bateri") || term == "batteries" { return "battery" }
        if term.hasPrefix("przegladar") { return "browser" }
        if term.hasPrefix("alumini") || term == "aluminum" { return "aluminium" }
        if term.hasPrefix("pogod") { return "weather" }
        return term
    }

    private static func qualifiers(in text: String, phrases: Set<Int>) -> Set<String> {
        let terms = words(text)
        guard !phrases.isEmpty else { return Set(terms.map(canonical)) }
        // The curated examples describe the concept. Free-form modifiers still constrain it.
        if phrases.contains(where: { DesignPhrase.all[$0].description == text }) { return [] }
        return Set(
            terms.filter { word in
                if word == "bluetooth" || word.hasPrefix("telefon") || word == "phone" { return false }
                if word == "brak" || word.hasPrefix("wynik") || word == "results" { return false }
                return !phrases.contains { DesignPhrase.all[$0].covers(word) }
            }.map(canonical))
    }

    func matches(_ texts: [String: String], categories: [Category]) async -> [String: Set<String>] {
        var profiles: [Profile] = []
        for category in categories where category.enabled {
            guard !Task.isCancelled else { return [:] }
            let hint = Self.bounded(category.hint, length: 512)
            let name = Self.bounded(category.name, length: 96)
            let source = hint.isEmpty ? name : hint
            let topics = Self.profileSignals(name: name, hint: hint)
            let profile = Profile(id: category.id, text: source, topics: topics)
            profiles.append(profile)
            // Translate once per unresolved category, not once per card. Keep the two word sets
            // separate so a partial match in each language cannot accidentally make a full match.
            let unresolved = profile.phrases.isEmpty ? topics.isEmpty : !profile.terms.isEmpty
            if unresolved, let variant = await translate(source),
                !variant.isEmpty, variant.caseInsensitiveCompare(source) != .orderedSame
            {
                let alternate = Self.bounded(variant, length: 512)
                profiles.append(
                    Profile(id: category.id, text: alternate, topics: Self.groundedSignals(alternate)))
            }
        }
        var result: [String: Set<String>] = [:]
        for id in texts.keys.sorted() {
            guard !Task.isCancelled else { break }
            let text = Self.bounded(texts[id] ?? "", length: 1_024)
            let signals = Self.signals(text)
            let phrases = DesignPhrase.meanings(Self.tokens(text))
            let words = Set(Self.words(text).map(Self.canonical))
            var found: Set<String> = []
            for profile in profiles {
                let lexical = profile.terms.allSatisfy { term in words.contains { Self.related(term, $0) } }
                if !profile.phrases.isEmpty {
                    if profile.phrases.isSubset(of: phrases) && lexical { found.insert(profile.id) }
                } else if !profile.topics.isDisjoint(with: signals) || (!profile.terms.isEmpty && lexical) {
                    found.insert(profile.id)
                }
            }
            result[id] = found
        }
        return result
    }

    private static func bounded(_ text: String, length: Int) -> String { String(text.prefix(length)) }

    private static func tokens(_ text: String) -> [String] {
        text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "pl_PL"))
            .replacingOccurrences(of: "ł", with: "l")
            .split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init)
    }

    private static func words(_ text: String) -> Set<String> {
        Set(tokens(text).filter { $0.count >= 4 && !ignored.contains($0) && $0.contains(where: \.isLetter) })
    }

    private static func profileSignals(name: String, hint: String) -> Set<String> {
        if hint == appsHint || (hint.isEmpty && appNames.contains(tokens(name).joined(separator: " "))) {
            return ["mobile", "web"]
        }
        if hint.isEmpty { return groundedSignals(name) }
        // A description can narrow a broad name. Never union its topic with the name's topic.
        if let standard = Category.defaults.first(where: { $0.hint == hint }) {
            return [standard.id]
        }
        if let topic = topics.first(where: { $0.hint == hint }) { return [topic.id] }
        return groundedSignals(hint)
    }

    private static func groundedSignals(_ text: String) -> Set<String> {
        let terms = words(text)
        // Qualifiers unknown to the catalog (e.g. "głośności" or "książek") require lexical
        // evidence instead of broadening the category to every hardware/typography reference.
        guard terms.allSatisfy({ !signals($0).isEmpty }) else { return [] }
        return specialized(signals(text))
    }

    private static func specialized(_ signals: Set<String>) -> Set<String> {
        signals.contains("pairing") ? ["pairing"] : signals
    }

    private static func signals(_ text: String) -> Set<String> {
        let tokens = tokens(text)
        var result = Set(
            topics.filter { topic in
                tokens.contains { token in
                    topic.stems.contains { stem in
                        stem.count <= 3 ? token == stem : token.hasPrefix(stem)
                    }
                }
            }.map(\.id))
        if tokens.contains("web")
            && tokens.contains(where: {
                ["app", "apps", "application", "applications", "aplikacja", "aplikacje", "aplikacji"].contains(
                    $0)
            })
        {
            result.insert("web")
        }
        if tokens.contains(where: { $0.hasPrefix("aplikac") || $0 == "app" || $0 == "apps" })
            && !result.contains("web")
        {
            // An unqualified "aplikacje" can be either web or mobile; do not guess.
            if tokens.contains(where: { $0.hasPrefix("telefon") || $0 == "phone" }) { result.insert("mobile") }
        }
        if tokens.contains("on") && tokens.contains("boarding") { result.insert("onboarding") }
        if tokens.contains(where: { ["pair", "connect", "reconnect"].contains($0) })
            && tokens.contains(where: {
                $0.hasPrefix("device") || $0.hasPrefix("headphone") || $0.hasPrefix("earbud")
            })
        {
            result.insert("pairing")
        }
        // "Device pairing" describes an action. Look for an actual physical detail before
        // proposing Hardware as well, even when the headline mentions the paired device.
        if result.contains("pairing")
            && !tokens.contains(where: { token in
                ["hardware", "obudow", "enclosure", "przycisk", "button", "pokret", "knob"].contains {
                    token.hasPrefix($0)
                }
            })
        {
            result.remove("hardware")
        }
        return result
    }

    private static func related(_ left: String, _ right: String) -> Bool {
        if left == right { return true }
        // Limited inflection tolerance: require a long shared stem and near-equal word lengths.
        let shared = zip(left, right).prefix(while: { $0 == $1 }).count
        return shared >= 5 && shared * 4 >= max(left.count, right.count) * 3
            && abs(left.count - right.count) <= 3
    }

    private func vector(_ text: String) -> [Double]? {
        if let cached = vectors[text] { return cached }
        if !checkedEmbedding {
            checkedEmbedding = true
            if let model = NLContextualEmbedding(language: .polish), model.hasAvailableAssets {
                do {
                    try model.load()
                    embedding = model
                } catch { embedding = nil }
            }
        }
        guard let embedding, let result = try? embedding.embeddingResult(for: text, language: .polish) else {
            return nil
        }
        var sum = [Double](repeating: 0, count: embedding.dimension)
        result.enumerateTokenVectors(in: text.startIndex..<text.endIndex) { values, _ in
            for index in values.indices { sum[index] += values[index] }
            return true
        }
        let norm = sqrt(sum.reduce(0) { $0 + $1 * $1 })
        guard norm > 0 else { return nil }
        let normalized = sum.map { $0 / norm }
        // Bounded in-memory catalog/name cache. No card text is embedded or retained.
        if vectors.count >= 64 { vectors.removeAll(keepingCapacity: true) }
        vectors[text] = normalized
        return normalized
    }
}
