import Foundation
import NaturalLanguage
import Translation

/// Keep two-word design concepts intact. "Volume knob" must not mean every hardware reference.
/// A group is a choice of words. All groups are required. Only * marks a word prefix.
struct DesignPhrase: Sendable {
    let description: String
    let groups: [[String]]

    init(_ description: String, _ groups: [String]...) {
        self.description = description
        self.groups = groups
    }

    private static func includes(_ pattern: String, _ token: String) -> Bool {
        pattern.last == "*" ? token.hasPrefix(pattern.dropLast()) : token == pattern
    }

    func covers(_ token: String) -> Bool {
        groups.contains { choices in choices.contains { Self.includes($0, token) } }
    }

    private func matches(_ tokens: [String]) -> Bool {
        groups.allSatisfy { choices in
            choices.contains { word in tokens.contains { Self.includes(word, $0) } }
        }
    }

    static func meanings(_ tokens: [String]) -> Set<Int> {
        var terms = tokens
        if zip(tokens, tokens.dropFirst()).contains(where: {
            ($0 == "no" && $1 == "results") || ($0 == "brak" && $1.hasPrefix("wynik"))
        }) {
            terms.append("noresults")
        }
        return Set(all.indices.filter { all[$0].matches(terms) })
    }

    static let all: [DesignPhrase] = [
        .init(
            "Pokrętła głośności, ich wykończenie i oznaczenia skali.",
            ["glosnos*", "volume"], ["pokret*", "galka", "galki", "knob*", "dial", "dials"]),
        .init(
            "Parowanie słuchawek z telefonem i ponowne łączenie przez Bluetooth.",
            ["sluchaw*", "headphon*", "earbud*", "headset*"],
            ["parow*", "paruj*", "polacz*", "laczen*", "laczno*", "pair", "pairing", "connect*", "reconnect*"]),
        .init(
            "Liczniki kroków, dzienne cele i postępy w chodzeniu.",
            ["krok", "kroki", "krokow", "step", "steps", "krokomierz*", "pedometer*"],
            ["licznik*", "liczen*", "sledze*", "counter*", "track*", "count", "krokomierz*", "pedometer*"]),
        .init(
            "Edytory dźwięku, przycinanie nagrań i układ ścieżek audio.",
            ["dzwiek*", "nagran*", "audio", "sound"], ["edyt*", "edycj*", "editor*", "editing", "edit"]),
        .init(
            "Animacje ładowania, wskaźniki postępu i przejścia podczas oczekiwania.",
            ["ladowan*", "loading", "loader*"], ["animac*", "animat*", "motion", "spinner*", "wskaznik*"]),
        .init(
            "Pierwsze uruchomienie aplikacji mobilnej i wprowadzenie do jej funkcji.",
            ["mobile", "mobiln*", "ios", "android*", "telefon*"], ["onboarding", "uruchomien*", "wprowadzen*"]),
        .init(
            "Puste stany list, brak wyników wyszukiwania i pierwszy zapis.",
            ["pust*", "empty", "noresults"], ["stan", "stany", "stanow", "state*", "noresults"]),
        .init(
            "Palety kolorów, wzorniki barw i zestawienia odcieni.",
            ["kolor*", "barw*", "color*", "colour*"], ["palet*", "wzornik*", "swatch*", "probk*", "palette*"]),
        .init(
            "Fotografia produktowa, oświetlenie przedmiotu i kadry detali.",
            ["produkt*", "product*"], ["fotograf*", "zdjec*", "photograph*", "photo", "photos"]),
        .init(
            "Sterowanie inteligentnym domem, automatyzacje i sceny.",
            ["inteligent*", "smart"], ["dom", "domem", "domu", "home"]),
        .init(
            "Stan baterii, czas pracy i wskaźniki poziomu naładowania.",
            ["bateri*", "battery", "batteries"],
            ["stan", "status", "poziom*", "level*", "wskaznik*", "indicator*"]),
        .init("Projekty opakowań, etykiety, pudełka i sposób otwierania.", ["opakowan*", "packaging"]),
        .init(
            "Zestawy ikon, ich konstrukcja, proporcje i warianty.", ["ikon*", "icon", "icons", "iconography"]),
        .init(
            "Ekrany subskrypcji, porównania planów i okresy próbne.",
            ["paywall*", "subskrypcj*", "subscription*"]),
        .init("Znaki graficzne, logotypy i ich warianty.", ["logo", "logos", "logotyp*"]),
        .init("Plakaty, ich kompozycja, liternictwo i układ serii.", ["plakat*", "poster", "posters"]),
    ]
}

enum CategoryTranslation {
    /// This path never prepares a session or asks the system to install language assets.
    /// Only the category text is eligible, never a library item or an image.
    static func otherLanguage(_ original: String) async -> String? {
        guard !Task.isCancelled else { return nil }
        let source: String
        if original.lowercased().contains(where: { "ąćęłńóśźż".contains($0) }) {
            source = "pl"
        } else {
            switch NLLanguageRecognizer.dominantLanguage(for: original) {
            case .polish: source = "pl"
            case .english: source = "en"
            default: return nil
            }
        }
        let from = Locale.Language(identifier: source)
        let to = Locale.Language(identifier: source == "pl" ? "en" : "pl")
        guard await LanguageAvailability().status(from: from, to: to) == .installed, !Task.isCancelled else {
            return nil
        }
        let session = TranslationSession(installedSource: from, target: to)
        return try? await session.translate(original).targetText
    }
}
