import Foundation

@main
struct SuggestionChecks {
    static func main() async {
        await checkPolishCategoryText()
        let engine = LocalSuggestions.shared
        let descriptions = [
            "Parowanie urządzeń", "Bluetooth pairing", "onboarding", "Typografia", "hardware", "strony",
            "Mobile apps", "Web apps", "motion", "layout", "Fotografie", "Architektura",
        ]
        for name in descriptions {
            let hint = await engine.description(for: name)
            precondition(hint != nil, "Missing description: \(name)")
        }
        for category in Category.defaults {
            let hint = await engine.description(for: category.name)
            precondition(hint == category.hint)
        }
        for name in ["Obiekt 07", " "] {
            let hint = await engine.description(for: name)
            precondition(hint == nil)
        }
        let appHint = await engine.description(for: "Aplikacje")
        precondition(appHint != nil)
        let suggestedPairHint = await engine.description(for: "Parowanie urządzeń")
        precondition(suggestedPairHint?.contains("Bluetooth") == true)
        let pairing = Category(
            id: "pair", name: "Konfiguracja", symbol: "tag", custom: true,
            hint: "Pierwsze parowanie urządzeń przez Bluetooth")
        let details = Category(
            id: "details", name: "Detale", symbol: "tag", custom: true, hint: "Pokrętła głośności")
        let disabled = Category(id: "off", name: "Bluetooth", symbol: "tag", enabled: false)
        let suggestedPair = Category(
            id: "suggestedPair", name: "Parowanie urządzeń", symbol: "tag", custom: true,
            hint: suggestedPairHint ?? "")
        let barePair = Category(id: "barePair", name: "Parowanie urządzeń", symbol: "tag", custom: true)
        let narrowHardware = Category(
            id: "narrowHardware", name: "Hardware", symbol: "tag", custom: true, hint: "Pokrętła głośności")
        let bareKnob = Category(id: "bareKnob", name: "Pokrętła głośności", symbol: "tag", custom: true)
        let categories =
            Category.defaults + [pairing, details, disabled, suggestedPair, barePair, narrowHardware, bareKnob]
        let texts = [
            "pair": "Pierwsze połączenie. Parowanie telefonu ze słuchawkami przez Bluetooth.",
            "dial": "Pokrętło głośności. Hardware, zdjęcie aluminiowego pokrętła głośności.",
            "case": "Obudowa urządzenia. Hardware, przyciski i bateria.",
            "unknown": "Obiekt 07. Zdjęcie bez opisu.",
            "type": "Typografia i siatka. Krój pisma w układzie strony.",
            "english": "Bluetooth pairing with headphones",
            "generic": "Pierwsze kroki. Nowa karta produktu i ekran aplikacji.",
            "web": "Web app dashboard editor",
            "photo": "Fotografia architektury. Fasada budynku.",
        ]
        let matches = await engine.matches(texts, categories: categories)
        precondition(matches["pair"]?.contains("hardware") == false)
        let allApps = Category(id: "apps", name: "Aplikacje", symbol: "tag", hint: appHint ?? "")
        let broad = await engine.matches(
            ["mobile": "Aplikacja mobilna", "web": "Web app"], categories: [allApps])
        precondition(broad["mobile"] == ["apps"] && broad["web"] == ["apps"])
        precondition(matches["pair", default: []].contains("pair"))
        precondition(matches["dial", default: []].contains("details"))
        precondition(matches["dial", default: []].contains("narrowHardware"))
        precondition(matches["dial", default: []].contains("bareKnob"))
        precondition(matches["dial", default: []].isDisjoint(with: ["pair", "suggestedPair", "barePair"]))
        precondition(
            matches["case", default: []].isDisjoint(with: [
                "narrowHardware", "details", "pair", "suggestedPair", "barePair", "bareKnob",
            ]))
        precondition(matches["pair", default: []].isSuperset(of: ["suggestedPair", "barePair"]))
        precondition(matches["unknown"] == [])
        precondition(matches["generic"] == [])
        precondition(matches["type", default: []].isSuperset(of: ["type", "layout", "website"]))
        precondition(matches["english", default: []].contains("pair"))
        precondition(matches["web", default: []].contains("web"))
        precondition(!matches.values.contains { $0.contains("off") })
        let photos = [
            Category(id: "photo", name: "Fotografie", symbol: "tag"),
            Category(id: "arch", name: "Architektura", symbol: "tag"),
        ]
        let photoMatches = await engine.matches(texts, categories: photos)
        precondition(photoMatches["photo"] == ["photo", "arch"])
        precondition(photoMatches["unknown"] == [])
        let renamed = [Category(id: "hardware", name: "Ceramika", symbol: "tag")]
        let renameMatches = await engine.matches(["a": "Ceramika", "b": "Hardware"], categories: renamed)
        precondition(renameMatches["a"] == ["hardware"] && renameMatches["b"] == [])
        let many = (0..<70).map { Category(id: "category\($0)", name: "Typografia", symbol: "tag") }
        let manyMatches = await engine.matches(["a": "Typografia"], categories: many)
        precondition(manyMatches["a"]?.count == 70)
        let bareWeb = await engine.matches(
            ["a": "Web app dashboard"], categories: [Category(id: "bareWeb", name: "Web apps", symbol: "tag")])
        precondition(bareWeb["a"] == ["bareWeb"])
        let repeated = await engine.matches(texts, categories: categories)
        precondition(repeated == matches)
        // Exercises the optional local model only for a grounded ambiguity.
        for name in [
            "Typografia i layout", "Animowane kroje pisma", "Animacje w układzie strony", "Fotografia budynków",
        ] {
            let ambiguous = await engine.description(for: name)
            precondition(ambiguous != nil)
            print("Catalog selection [\(name)]: \(ambiguous ?? "none")")
        }
        print(
            "OK • local descriptions, Polish/English cues, inflections, custom hints, multiple matches, disabled/renamed categories, abstention"
        )
    }

    private static func checkPolishCategoryText() async {
        let offline = LocalSuggestions { _ in nil }
        let names = [
            "dial": "Pokrętła głośności",
            "phones": "Pierwsze połączenie telefonu ze słuchawkami",
            "walk": "Liczniki kroków",
            "audio": "Edycja dźwięku w przeglądarce",
            "motion": "Animacje ładowania",
        ]
        let labels = names.map {
            Category(id: $0.key, name: "Kolekcja \($0.key)", symbol: "tag", custom: true, hint: $0.value)
        }
        let titles = [
            "dial": "Volume knob", "phones": "Pair your headphones", "walk": "Step counter",
            "audio": "Browser audio editor", "motion": "Loading animation",
        ]
        let matches = await offline.matches(titles, categories: labels)
        for id in names.keys {
            precondition(matches[id] == [id], "PL to EN mismatch: \(id)")
        }
        let negatives = await offline.matches(
            [
                "slider": "Volume slider", "dial": "Stopwatch dial", "lights": "Pair your lights",
                "phones": "Wireless headphones", "generic": "Mobile app animation",
            ], categories: labels)
        precondition(negatives.values.allSatisfy(\.isEmpty))
        let detailed = [
            "battery": "Ikony baterii", "wood": "Drewniane pokrętła głośności",
            "packages": "Fotografia produktowa opakowań", "empty": "Puste stany",
            "case": "Fotografie drewnianych obudów urządzeń",
        ].map { Category(id: $0.key, name: "Materiały \($0.key)", symbol: "tag", hint: $0.value) }
        let precise = await offline.matches(
            [
                "battery": "Battery icons", "wood": "Wooden volume knob",
                "packages": "Product photography of packaging", "empty": "No results",
                "case": "Fotografie drewnianych obudów urządzeń",
                "weather": "Weather icons", "wrongMaterial": "Aluminium volume knob",
                "partial": "Packaging design, folding carton templates",
                "results": "Results panel with no animation",
                "plastic": "Obudowa urządzenia, tworzywo sztuczne",
            ], categories: detailed)
        for label in detailed { precondition(precise[label.id] == [label.id]) }
        for id in ["weather", "wrongMaterial", "partial", "results", "plastic"] {
            precondition(precise[id] == [])
        }
        let described = await offline.description(for: "Volume knobs")
        precondition(described?.contains("głośności") == true)
        let alias = Category(id: "d", name: "Volume knobs", symbol: "tag", custom: true, hint: described ?? "")
        let reverse = await offline.matches(
            ["a": "Pokrętło głośności", "b": "Obudowa wzmacniacza"], categories: [alias])
        precondition(reverse["a"] == ["d"] && reverse["b"] == [])

        // A translation is scoped to the category and kept out of the stored original.
        let label = Category(id: "book", name: "Druk", symbol: "tag", custom: true, hint: "Oprawa książek")
        let withTranslation = LocalSuggestions { text in
            precondition(text == "Oprawa książek")
            return "Book binding"
        }
        let variants = ["a": "Book binding", "b": "Oprawa książek", "c": "Book cover", "d": "Book oprawa"]
        let translated = await withTranslation.matches(variants, categories: [label])
        precondition(translated["a"] == ["book"] && translated["b"] == ["book"])
        precondition(translated["c"] == [] && translated["d"] == [])
        let unchanged = await offline.matches(variants, categories: [label])
        precondition(unchanged["a"] == [] && unchanged["b"] == ["book"] && label.hint == "Oprawa książek")
        print(
            "OK • Polish descriptions, English titles, narrow negatives and simulated translation availability")
    }
}
