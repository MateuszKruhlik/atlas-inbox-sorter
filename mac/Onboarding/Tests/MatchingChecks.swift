import Foundation

@main
struct MatchingChecks {
    static func main() async throws {
        let baseline = await Sample.proposals(for: Category.defaults)
        precondition(Sample.all.allSatisfy { baseline[$0.id] == $0.suggestions })
        let cover = Sample.all.first { $0.id == "cover" }!
        let dial = Sample.all.first { $0.id == "dial" }!
        let stamps = Sample.all.first { $0.id == "stamps" }!
        var trial = Example()
        var custom = Category(id: "my", name: "Do projektu", symbol: "tag", custom: true)
        trial.categories.append(custom)
        trial.proposals = await Sample.proposals(for: trial.categories)
        precondition(trial.picks(cover).isEmpty)
        custom.hint = "Pierwsze parowanie urządzeń przez Bluetooth"
        trial.categories[7] = custom
        trial.proposals = await Sample.proposals(for: trial.categories)
        precondition(trial.picks(cover) == [custom])
        precondition(trial.picks(dial).map(\.id) == ["hardware"])
        precondition(trial.plan(.inbox).filed == 9)
        trial.toggle(trial.categories[1], on: cover)
        trial.categories[7].hint = "Pokrętła głośności"
        trial.proposals = await Sample.proposals(for: trial.categories)
        precondition(trial.picks(cover).map(\.id) == ["mobile", "my"])
        precondition(trial.picks(dial).map(\.id) == ["hardware", "my"])
        trial.categories[6].hint = "Pokrętła głośności"
        trial.proposals = await Sample.proposals(for: trial.categories)
        precondition(
            trial.picks(stamps).isEmpty && trial.picks(dial).map(\.id) == ["hardware", "motion", "my"])
        trial.categories[6].hint = ""
        trial.proposals = await Sample.proposals(for: trial.categories)
        precondition(trial.picks(stamps).map(\.id) == ["motion"])
        let current = Trial(
            screen: .review(.inbox), example: trial, configureFrom: nil, selection: "cover",
            draft: trial.categories)
        let saved = try Trial.restore(JSONEncoder().encode(current))
        precondition(saved == current && saved.example.picks(cover) == trial.picks(cover))
        trial.apply(.inbox)
        trial.categories[7].enabled = false
        trial.proposals = await Sample.proposals(for: trial.categories)
        precondition(trial.picks(dial).map(\.id) == ["hardware", "my"] && trial.count(.filed) == 9)
        precondition(trial.proposals?["dial"] == ["hardware"])
        let prompt = await DescriptionSuggestion.make(for: "Parowanie urządzeń")
        precondition(prompt.text != nil)
        let empty = await DescriptionSuggestion.make(for: "  ")
        precondition(empty == .unavailable)
        let status = await DescriptionSuggestion.make(for: "Do przejrzenia")
        precondition(status == .unavailable)
        print(
            "OK • text matching changed ready count from 8 to 9, preserved manual and archived choices. Prompt: \(prompt)"
        )
    }
}
