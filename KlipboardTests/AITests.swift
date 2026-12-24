import XCTest
@testable import Klipboard

/// AI actions, automatic titles and search by meaning, with a stand-in for the on-device model.
@MainActor
final class AITests: XCTestCase {
    private let store = ClipboardStore(inMemory: true)
    private let longText = "Amount due: $1,240.00. Please pay Northwind Traders by 30 December, reference NW-2291, thank you."

    private func model(problem: String? = nil, _ answer: @escaping @Sendable (String) async throws -> String) -> TextModel {
        TextModel(problem: { problem }, answer: { _, prompt in try await answer(prompt) })
    }

    private func viewModel(_ textModel: TextModel) -> ClipboardViewModel {
        ClipboardViewModel(store: store, snippets: SnippetStore(fileURL: nil), textModel: textModel)
    }

    // MARK: Actions

    func testActionShowsResultUntilClosed() async {
        let ai = AIActions(model: model { _ in "Fixed" })
        await ai.run(.fixGrammar, on: "Fixd", source: "Fixd")?.value
        XCTAssertEqual(ai.result, "Fixed")
        ai.close()
        XCTAssertNil(ai.result)
    }

    func testActionShowsError() async {
        let ai = AIActions(model: model { _ in throw AIError.tooLong })
        await ai.run(.shorten, on: "text", source: "text")?.value
        XCTAssertEqual(ai.state, .failed(AIError.tooLong.localizedDescription))
        XCTAssertNil(ai.result)
    }

    func testLateAnswerDoesNotReplaceNewerRequest() async throws {
        let ai = AIActions(model: model { $0.contains("slow") ? "late" : "new" })
        let slow = ai.run(.shorten, on: "slow", source: "slow")
        let old = try XCTUnwrap(ai.request)
        await ai.run(.shorten, on: "quick", source: "quick")?.value
        await slow?.value
        ai.finish(old, with: .done("late"))
        XCTAssertEqual(ai.result, "new")
    }

    func testTranslationIsLeftToTheView() {
        let ai = AIActions(model: model { _ in "never" })
        XCTAssertNil(ai.run(.translate(.init(identifier: "hi")), on: "Hello", source: "Hello"))
        XCTAssertEqual(ai.state, .working)
    }

    func testSourceLanguageIsGuessedOnlyWhenLikely() {
        XCTAssertEqual(TranslationLanguages.source(of: "Good morning")?.languageCode, .english)
        XCTAssertEqual(TranslationLanguages.source(of: "Merci beaucoup")?.languageCode, .french)
        XCTAssertNil(TranslationLanguages.source(of: "NW-2291"), "macOS asks the user instead")
    }

    func testOnlyTextCanBeUsed() {
        let image = ClipItem(type: .image)
        XCTAssertNil(PanelEntry.clip(image).text)
        image.imageText = "Gate 12"
        XCTAssertEqual(PanelEntry.clip(image).text, "Gate 12")
        XCTAssertNil(PanelEntry.clip(ClipItem(type: .color, text: "#FF0000")).text)
    }

    // MARK: Titles

    func testLabelParsing() {
        let label = ItemLabel(answer: "**Title:** \"Northwind invoice\"\nWords: Invoice, bill , payment")
        XCTAssertEqual(label, ItemLabel(title: "Northwind invoice", words: ["invoice", "bill", "payment"]))
        XCTAssertEqual(ItemLabel(answer: "Sorry, I can't help"), ItemLabel(title: "", words: []))
    }

    func testLabelerTitlesItemsOnceAndForgets() async {
        let long = ClipItem(type: .text, text: longText)
        let short = ClipItem(type: .text, text: "hello")
        [long, short].forEach(store.insert)
        let labeler = ItemLabeler(store: store, model: model { _ in "Title: Northwind invoice\nWords: bill, payment" }, pause: .zero)

        await labeler.scan()?.value

        XCTAssertEqual(long.displayTitle, "Northwind invoice")
        XCTAssertEqual(long.searchWords, ["bill", "payment"])
        XCTAssertNil(short.autoTitle, "short text says what it is")
        XCTAssertNil(labeler.scan(), "nothing left to title")

        labeler.forget()
        XCTAssertEqual(long.displayTitle, longText)
        XCTAssertNil(long.searchWords)
    }

    func testLabelerSkipsItemsTheModelRefusesAndWaitsWhenUnavailable() async {
        let item = ClipItem(type: .text, text: longText)
        store.insert(item)
        XCTAssertNil(ItemLabeler(store: store, model: model(problem: "off") { _ in "Title: x" }).scan())
        XCTAssertNil(item.autoTitle)

        let refused = ItemLabeler(store: store, model: model { _ in throw AIError.noAnswer }, pause: .zero)
        await refused.scan()?.value
        XCTAssertEqual(item.autoTitle, "")
        XCTAssertNil(refused.scan(), "not tried again")
        XCTAssertEqual(item.displayTitle, longText)
    }

    func testUserNameWinsOverAutomaticTitle() {
        let item = ClipItem(type: .text, text: longText, customName: "Mine")
        item.autoTitle = "Northwind invoice"
        XCTAssertEqual(item.displayTitle, "Mine")
    }

    // MARK: Search by meaning

    func testTimePhrases() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "UTC"))
        calendar.firstWeekday = 2
        // Thursday 24 December 2026.
        let now = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 12, day: 24, hour: 12)))
        let (range, topic) = MeaningSearch.timeRange(in: "that invoice from Last Week", now: now, calendar: calendar)
        XCTAssertEqual(topic, "that invoice from ")
        XCTAssertEqual(range?.start, calendar.date(from: DateComponents(year: 2026, month: 12, day: 14)))
        XCTAssertEqual(range?.end, calendar.date(from: DateComponents(year: 2026, month: 12, day: 21)))
        XCTAssertNil(MeaningSearch.timeRange(in: "todays", now: now, calendar: calendar).range)
    }

    func testSearchFindsRelatedItemFromLastWeek() async {
        let now = Date()
        let lastWeek = Calendar.current.date(byAdding: .weekOfYear, value: -1, to: now)!
        let old = ClipItem(type: .text, text: longText)
        old.createdAt = lastWeek
        old.searchWords = ["invoice", "bill"]
        let recent = ClipItem(type: .text, text: "Your electricity bill is ready to view online")
        recent.searchWords = ["bill", "power"]
        store.importItems([old, recent])
        let model = viewModel(model { _ in "bill, payment, receipt" })

        model.searchText = "that invoice from last week"
        XCTAssertTrue(model.entries.isEmpty)
        XCTAssertTrue(model.isFindingRelated)
        await model.waitForRelated()

        XCTAssertEqual(model.entries.map(\.id), [old.id])
        XCTAssertTrue(model.showsRelated)
        XCTAssertFalse(model.isFindingRelated)

        model.searchText = "electricity"
        XCTAssertEqual(model.entries.map(\.id), [recent.id], "exact matches are shown right away")
        XCTAssertFalse(model.showsRelated)
    }

    func testSearchWorksWithoutTheModel() async {
        let item = ClipItem(type: .text, text: "Two tickets for the concert on Friday")
        store.insert(item)
        let model = viewModel(model(problem: "off") { _ in "never" })
        model.searchText = "my concert ticket"
        await model.waitForRelated()
        XCTAssertEqual(model.entries.map(\.id), [item.id])
        model.searchText = "dentist appointment"
        await model.waitForRelated()
        XCTAssertTrue(model.entries.isEmpty)
        XCTAssertFalse(model.isFindingRelated)
    }

    func testTimeOnlySearchListsThatPeriod() async {
        let now = Date()
        let documents = [
            MeaningSearch.Document(id: UUID(), createdAt: now, text: "a"),
            MeaningSearch.Document(id: UUID(), createdAt: now.addingTimeInterval(-90 * 86_400), text: "b"),
        ]
        let found = await MeaningSearch.find("what I copied today", in: documents, model: model { _ in "" }, now: now)
        XCTAssertEqual(found, [documents[0].id])
    }
}
