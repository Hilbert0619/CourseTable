import Foundation

/// A to-do on an exam's day that names another room than the exam has (0.8.1): e.g. the exam says 西4104 but the
/// to-do "高数考试 西6102" says otherwise. Today and Final Exams show it in yellow, so the user checks the official
/// notice. Only to-dos that are about that exam count: ones naming the exam or its course, or saying "exam" / 考试.
public struct ExamRoomMismatch: Hashable, Identifiable, Sendable {
    public var examID: UUID
    public var todoID: UUID
    public var todoTitle: String
    /// The room as the to-do writes it, e.g. "西6102".
    public var todoRoom: String
    /// The exam's own room.
    public var examRoom: String

    public var id: String { "\(examID)-\(todoID)" }
}

public enum ExamRooms {
    /// A room mentioned in text: as written (with a short building prefix) and its number, which is what's compared
    /// (西4104 and 西区4104 are the same room; 西4104 and 西6102 are not).
    public struct Mention: Hashable, Sendable {
        public var text: String
        public var number: String
    }

    /// Words that make a to-do about an exam, besides the exam's own name.
    static let examWords = ["exam", "final", "midterm", "quiz", "考试", "考场", "期末", "期中", "测验"]

    /// Characters after a number that make it something else: a year, a time, a count, a page.
    private static let notRoomAfter: Set<Character> = [
        "年", "月", "日", "号", "点", "时", "分", "秒", "个", "元", "块", "次", "页", "题", "字", "人", "名", "级", "届",
        "期", "周", "天", "%", ":", "：", "/", ".", "．",
    ]

    /// Rooms in `text`: a run of 3–5 digits (half or full width, "2-101" style allowed) right after a letter or a Han
    /// character (optionally a "-" or a space between), e.g. 西4104, A305, 教2-101, B-203, "Room 204".
    public static func mentions(in text: String) -> [Mention] {
        let chars = Array(text)
        var found: [Mention] = []
        var i = 0
        while i < chars.count {
            guard digit(chars[i]) != nil else {
                i += 1
                continue
            }
            // The number, with inner hyphens ("2-101").
            var j = i
            var number = ""
            while j < chars.count {
                if let d = digit(chars[j]) {
                    number.append(d)
                    j += 1
                } else if isDash(chars[j]), j + 1 < chars.count, digit(chars[j + 1]) != nil, !number.isEmpty {
                    number.append("-")
                    j += 1
                } else {
                    break
                }
            }
            let digitCount = number.filter(\.isNumber).count
            // What comes before: a letter or Han character, maybe after one "-" or space.
            var k = i - 1
            if k >= 0, isDash(chars[k]) || chars[k] == " " { k -= 1 }
            let hasPrefix = k >= 0 && (isLatinLetter(chars[k]) || isHan(chars[k]))
            let followedOK = j >= chars.count || !notRoomAfter.contains(chars[j])
            if hasPrefix, followedOK, (3...5).contains(digitCount), !number.hasSuffix("-") {
                // For display: the word before it (up to 8 letters, or 3 Han characters).
                var start = k
                let han = isHan(chars[k])
                while start > 0, k - start < (han ? 2 : 7), han ? isHan(chars[start - 1]) : isLatinLetter(chars[start - 1]) {
                    start -= 1
                }
                let shown = String(chars[start..<j]).trimmingCharacters(in: .whitespaces)
                found.append(Mention(text: shown, number: number))
            }
            i = j
        }
        return found
    }

    /// To-dos not done on an exam's day, about that exam, naming rooms of which none is the exam's.
    /// - Parameters:
    ///   - notes: each to-do's notes (searched too).
    ///   - courses: for the course name of exams picked from a course.
    public static func mismatches(exams: [Exam], todos: [Todo], notes: [UUID: String] = [:],
                                  courses: [Course] = []) -> [ExamRoomMismatch] {
        var result: [ExamRoomMismatch] = []
        for exam in Exam.ordered(exams) {
            let examNumbers = Set(mentions(in: exam.room).map(\.number) + [bareNumber(exam.room)].compactMap { $0 })
            guard !examNumbers.isEmpty else { continue }
            let courseName = exam.courseID.flatMap { id in courses.first { $0.id == id }?.name }
            for todo in todos where todo.day == exam.day && !todo.isDone {
                let text = todo.title + "\n" + (notes[todo.id] ?? "")
                guard isAbout(exam, courseName: courseName, text: text) else { continue }
                let rooms = mentions(in: text)
                guard !rooms.isEmpty, !rooms.contains(where: { examNumbers.contains($0.number) }) else { continue }
                result.append(ExamRoomMismatch(examID: exam.id, todoID: todo.id, todoTitle: todo.title,
                                               todoRoom: rooms[0].text, examRoom: exam.room))
            }
        }
        return result
    }

    static func isAbout(_ exam: Exam, courseName: String?, text: String) -> Bool {
        let lowered = text.lowercased()
        let names = [exam.name, courseName ?? ""].map { $0.trimmingCharacters(in: .whitespaces).lowercased() }.filter { !$0.isEmpty }
        return names.contains { lowered.contains($0) } || examWords.contains { lowered.contains($0) }
    }

    /// A room written as only a number ("4104").
    private static func bareNumber(_ room: String) -> String? {
        let digits = room.compactMap(digit)
        guard (3...5).contains(digits.count), room.allSatisfy({ digit($0) != nil || isDash($0) || $0 == " " }) else { return nil }
        return room.compactMap { digit($0) ?? (isDash($0) ? "-" : nil) }.reduce(into: "") { $0.append($1) }
    }

    private static func digit(_ c: Character) -> Character? {
        guard let scalar = c.unicodeScalars.first, c.unicodeScalars.count == 1 else { return nil }
        switch scalar.value {
        case 0x30...0x39: return c
        case 0xFF10...0xFF19: return Character(UnicodeScalar(scalar.value - 0xFF10 + 0x30)!)
        default: return nil
        }
    }

    private static func isDash(_ c: Character) -> Bool { c == "-" || c == "－" || c == "–" }

    private static func isLatinLetter(_ c: Character) -> Bool {
        guard let scalar = c.unicodeScalars.first, c.unicodeScalars.count == 1 else { return false }
        return (0x41...0x5A).contains(scalar.value) || (0x61...0x7A).contains(scalar.value)
            || (0xFF21...0xFF3A).contains(scalar.value) || (0xFF41...0xFF5A).contains(scalar.value)
    }

    private static func isHan(_ c: Character) -> Bool {
        guard let scalar = c.unicodeScalars.first, c.unicodeScalars.count == 1 else { return false }
        return (0x4E00...0x9FFF).contains(scalar.value) || (0x3400...0x4DBF).contains(scalar.value)
    }
}

// MARK: - Overdue to-dos (0.8.1)

extension Todo {
    /// Not done and due before `today`: Today's Overdue group.
    public static func overdue(_ todos: [Todo], today: LocalDate) -> [Todo] {
        todos.filter { !$0.isDone && $0.day < today }.sorted { ($0.day, $0.title) < ($1.day, $1.title) }
    }
}

extension Timetable {
    /// `todo` moved to `day` ("Move to Today"): a timed one keeps its time; an after-class one keeps its class if that
    /// class meets on `day`, or becomes "any time".
    public func moved(_ todo: Todo, to day: LocalDate) -> Todo {
        var moved = todo
        moved.day = day
        if case .afterClass(let courseID) = todo.timing, !sessions(on: day).contains(where: { $0.course.id == courseID }) {
            moved.timing = .anytime
        }
        return moved
    }
}
