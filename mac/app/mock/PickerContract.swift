#if FIXTURE_PICKER
import Foundation

// Linked only into the fixture harness. No network transport or credential fields exist.
struct FixtureTurn: Codable, Equatable {
    enum Role: String, Codable { case user, assistant }
    let role: Role
    let content: String
}

struct FixtureMessages: Codable, Equatable {
    let model: String
    let system: String
    let messages: [FixtureTurn]
    let max_tokens: Int
}

struct FixtureAnswer: Decodable {
    struct Block: Decodable { let type: String; let text: String? }
    let type: String
    let content: [Block]
}

enum FixturePickerError: Error, Equatable { case localSelected, malformed, limit, transport }

struct FixturePicker {
    enum Choice: Equatable { case local, claudeMock }
    static let notice = "A real Claude mode would send the included chat and recalled memory to Anthropic and bill the API account. This mock sends nothing."
    private(set) var choice: Choice = .local

    // The fixture UI or test must opt in. Cancel never changes the current selection.
    mutating func choose(_ choice: Choice, confirmed: Bool) {
        if choice == .local || confirmed { self.choice = choice }
    }

    func ask(system: String, turns: [FixtureTurn], exchange: (Data) throws -> Data) throws -> String {
        guard choice == .claudeMock else { throw FixturePickerError.localSelected }
        guard turns.first?.role == .user, turns.last?.role == .user else { throw FixturePickerError.malformed }
        guard turns.count <= 24, system.utf8.count <= 8_192,
              turns.allSatisfy({ !$0.content.isEmpty && $0.content.utf8.count <= 2_048 }) else { throw FixturePickerError.limit }
        let request = FixtureMessages(model: "fixture-claude", system: system, messages: turns, max_tokens: 400)
        let payload = try JSONEncoder().encode(request)
        let reply: Data
        do { reply = try exchange(payload) } catch { throw FixturePickerError.transport }
        guard reply.count <= 32_768 else { throw FixturePickerError.limit }
        guard let answer = try? JSONDecoder().decode(FixtureAnswer.self, from: reply), answer.type == "message",
              !answer.content.isEmpty, answer.content.allSatisfy({ $0.type == "text" && $0.text != nil }) else {
            throw FixturePickerError.malformed
        }
        let text = answer.content.compactMap(\.text).joined(separator: "\n")
        guard !text.isEmpty else { throw FixturePickerError.malformed }
        guard text.utf8.count <= 2_048 else { throw FixturePickerError.limit }
        return text
    }
}
#endif
