import Foundation

@main
struct ExampleChecks {
    static func main() throws {
        var example = Example()
        let stamps = Sample.all[0]
        let poster = Sample.all[1]
        precondition(example.count(.inbox) == 12 && example.batch(.inbox).reduce(0) { $0 + $1.count } == 10)
        precondition(example.plan(.inbox) == Receipt(filed: 8, review: 0, files: 2, hadStamps: true))
        var copy = example
        copy.apply(.inbox)
        precondition(copy.count(.inbox) == 4 && copy.count(.filed) == 8)
        copy.apply(.inbox)
        precondition(copy.count(.inbox) == 2 && copy.last?.files == 0)
        let before = copy.last
        copy.apply(.inbox)
        precondition(copy.last == before)
        example.excluded.insert(stamps.id)
        example.deferUncertain = true
        precondition(example.plan(.inbox) == Receipt(filed: 5, review: 2, files: 2, hadStamps: false))
        example.excluded = []
        example.toggle(example.categories[4], on: poster)
        precondition(example.picks(poster).count == 2)
        example.categories[6].name = "Animacje"
        precondition(example.picks(stamps).first?.name == "Animacje")
        precondition(!Category.canName(" animacje ", among: example.categories, except: nil))
        precondition(!Category.canName("   ", among: example.categories, except: nil))
        precondition(!Category.canName("Do  PRZEJRZENIA ", among: [], except: nil))
        precondition(!Category.canName("mobile   APPS", among: example.categories, except: nil))
        precondition(!Category.canName(String(repeating: "i", count: 33), among: [], except: nil))
        precondition(Category.canName(" Mobile apps ", among: example.categories, except: "mobile"))
        example.categories[6].enabled = false
        precondition(example.plan(.inbox).review == 5)
        example.categories[6].enabled = true
        example.apply(.inbox)
        precondition(example.count(.inbox) == 2 && example.count(.review) == 2 && example.count(.filed) == 8)
        let category = Category(id: "test", name: "Parowanie", symbol: "tag", custom: true)
        example.categories.append(category)
        let lastReceipt = example.last
        let oldCount = example.count(.filed)
        example.toggle(example.categories[6], on: stamps)
        precondition(example.picks(stamps).count == 1)
        example.toggle(category, on: stamps)
        precondition(
            example.picks(stamps).count == 2 && example.count(.filed) == oldCount && example.last == lastReceipt
        )
        var unfiled = Example()
        unfiled.categories.append(category)
        unfiled.toggle(category, on: poster)
        let draft = Trial(
            screen: .review(.inbox), example: unfiled, configureFrom: .inbox, selection: poster.id,
            draft: unfiled.categories)
        let saved = try JSONDecoder().decode(Trial.self, from: JSONEncoder().encode(draft))
        precondition(saved == draft && saved.resumable && saved.example.last == nil)
        precondition(
            !Trial(screen: .connection, example: example, configureFrom: nil, selection: nil, draft: [])
                .resumable
        )
        for item in example.items(in: .review) { example.toggle(category, on: item) }
        example.apply(.review)
        example.apply(.inbox)
        precondition(example.count(.filed) == 12 && example.count(.inbox) == 0 && example.count(.review) == 0)
        example.categories[6].enabled = false
        precondition(example.picks(stamps).first?.name == "Animacje")
        let archived = try JSONDecoder().decode(Example.self, from: JSONEncoder().encode(example))
        precondition(archived.count(.filed) == 12 && archived.picks(poster).count == 2)

        var old = Example()
        old.categories[1].enabled = false
        old.categories[6].name = "Animacje"
        for i in old.categories.indices { old.categories[i].hint = "" }
        old.categories.append(
            Category(id: "old", name: "Archiwum", symbol: "tag", custom: true, hint: "Mój opis"))
        old.toggle(old.categories[7], on: poster)
        var legacy = Trial(
            screen: .setup, example: old, configureFrom: .inbox, selection: poster.id,
            draft: old.categories)
        legacy.version = nil
        let migrated = try Trial.restore(JSONEncoder().encode(legacy))
        precondition(migrated.example.categories[6].name == "Animacje")
        precondition(migrated.example.categories[6].hint == Category.defaults[6].hint)
        precondition(!migrated.draft[1].enabled && migrated.draft[7].hint == "Mój opis")
        precondition(migrated.example.selected == old.selected && migrated.selection == poster.id)
        var current = migrated.example
        current.categories[6].hint = ""
        let home = Trial(
            screen: .start, example: current, configureFrom: nil, selection: nil, draft: current.categories)
        let restored = try Trial.restore(JSONEncoder().encode(home))
        precondition(restored == home && restored.resumable && restored.example.categories[6].hint.isEmpty)
        current.categories[7].enabled = false
        current.toggle(current.categories[4], on: poster)
        precondition(!current.picks(poster).contains(current.categories[7]))
        current.categories[7].enabled = true
        precondition(current.picks(poster).map(\.id) == ["website", "type", "old"])
        current.categories[7].enabled = false
        current.apply(.inbox)
        precondition(current.picks(poster).map(\.id) == ["website", "type"])
        print("OK • 12 cards, filing, archive, manual changes, name validation, v2 migration and cleared hints")
    }
}
