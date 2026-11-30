import Foundation
import Testing
@testable import CourseKit

/// Final exams (0.7.3): ordering, the countdown, the week they fall in, and their place on the period grid.
@Suite struct ExamTests {
    let day = LocalDate(year: 2026, month: 12, day: 28)

    func exam(_ name: String = "Calculus", on day: LocalDate? = nil, _ start: String = "09:00", _ end: String = "11:00") -> Exam {
        Exam(name: name, day: day ?? self.day, start: TimeOfDay(start)!, end: TimeOfDay(end)!)
    }

    func at(_ day: LocalDate, _ time: String) -> Moment { Moment(day: day, time: TimeOfDay(time)!) }

    func close(_ a: Double, _ b: Double) -> Bool { abs(a - b) < 1e-9 }

    @Test func statusFollowsItsTimes() {
        let calculus = exam()
        #expect(calculus.status(at: at(day, "08:59")) == .upcoming)
        #expect(calculus.status(at: at(day, "09:00")) == .inProgress)
        #expect(calculus.status(at: at(day, "10:59")) == .inProgress)
        #expect(calculus.status(at: at(day, "11:00")) == .finished)
        #expect(calculus.timeRange == "09:00–11:00")
    }

    @Test func distanceInDaysThenTodayNowAndFinished() {
        let calculus = exam()
        #expect(calculus.distance(at: at(day.adding(days: -5), "20:00")) == .inDays(5))
        #expect(calculus.distance(at: at(day.adding(days: -1), "23:59")) == .tomorrow)
        #expect(calculus.distance(at: at(day, "07:00")) == .today)
        #expect(calculus.distance(at: at(day, "10:00")) == .now)
        #expect(calculus.distance(at: at(day, "11:00")) == .finished)
        #expect(calculus.distance(at: at(day.adding(days: 3), "08:00")) == .finished)
    }

    @Test func upcomingEarliestFirstFinishedLatestFirst() {
        let physics = exam("Physics", on: day.adding(days: 2))
        let english = exam("English", on: day, "14:00", "16:00")
        let calculus = exam()
        let history = exam("History", on: day.adding(days: -3))
        let all = [physics, english, calculus, history]
        let now = at(day, "12:00")
        #expect(Exam.upcoming(all, at: now).map(\.name) == ["English", "Physics"])
        #expect(Exam.finished(all, at: now).map(\.name) == ["Calculus", "History"])
        #expect(Exam.on(day, in: all).map(\.name) == ["Calculus", "English"])
        // Same start: by name.
        let algebra = exam("Algebra")
        #expect(Exam.ordered([calculus, algebra]).map(\.name) == ["Algebra", "Calculus"])
    }

    @Test func examsOfATeachingWeek() {
        let semester = Semester(startingOn: LocalDate(year: 2026, month: 9, day: 7), totalWeeks: 18)
        // 2026-12-28 is a Monday: week 17.
        #expect(semester.week(containing: day) == 17)
        let sunday = exam("Physics", on: day.adding(days: 6))
        let nextMonday = exam("English", on: day.adding(days: 7))
        let all = [nextMonday, sunday, exam()]
        #expect(Exam.inWeek(17, of: semester, in: all).map(\.name) == ["Calculus", "Physics"])
        #expect(Exam.inWeek(18, of: semester, in: all).map(\.name) == ["English"])
        #expect(exam().displayWeek(in: semester) == 17)
        #expect(exam(on: LocalDate(year: 2027, month: 3, day: 1)).displayWeek(in: semester) == 18)
        #expect(exam(on: LocalDate(year: 2026, month: 8, day: 1)).displayWeek(in: semester) == 1)
    }

    @Test func gridSpanFollowsTheBellSchedule() {
        let periods = PeriodSchedule.standard
        // 09:00 is 5 min into period 2 (08:55–09:40), 11:00 5 min into period 4 (10:55–11:40).
        let span = exam().gridSpan(in: periods)!
        #expect(close(span.lowerBound, 1 + 5.0 / 45))
        #expect(close(span.upperBound, 3 + 5.0 / 45))
        // Whole periods 1–2.
        let morning = exam(on: day, "08:00", "09:40").gridSpan(in: periods)!
        #expect(morning == 0...2)
    }

    @Test func gridSpanOutsideTheDayAndShortExams() {
        let periods = PeriodSchedule.standard
        // Before the first period: at the top, one row tall.
        #expect(exam(on: day, "07:00", "07:30").gridSpan(in: periods) == 0...1)
        // Over lunch (after period 4, before 5): one row from the line between them.
        #expect(exam(on: day, "12:30", "13:00").gridSpan(in: periods) == 4...5)
        // Late: kept inside the grid.
        #expect(exam(on: day, "22:00", "23:30").gridSpan(in: periods) == 11...12)
        // Starts before the first period, ends with period 2.
        let early = exam(on: day, "07:30", "09:40").gridSpan(in: periods)!
        #expect(early.lowerBound == 0)
        #expect(early.upperBound == 2)
        #expect(exam().gridSpan(in: PeriodSchedule(periods: [])) == nil)
        #expect(exam(on: day, "12:30", "13:00").gridSpan(in: periods, minimumRows: 0.5) == 4...4.5)
    }

    @Test func issues() {
        #expect(exam().issues.isEmpty)
        #expect(exam("  ").issues == [.missingName])
        #expect(exam(on: day, "11:00", "11:00").issues == [.endsBeforeStart])
    }

    @Test func draftTakesTheCourseAndStaysInTheDay() {
        let course = Course(name: "Linear Algebra", room: "B204", weekday: .monday, startPeriod: 3, weeks: CourseWeeks(first: 1, last: 16), colorIndex: 4)
        let draft = Exam.draft(for: course, day: day)
        #expect(draft.name == "Linear Algebra")
        #expect(draft.courseID == course.id)
        #expect(draft.colorIndex == 4)
        #expect(draft.room == "B204")
        #expect(draft.timeRange == "09:00–11:00")
        let late = Exam.draft(for: nil, day: day, start: TimeOfDay(hour: 23, minute: 0))
        #expect(late.name.isEmpty)
        #expect(late.end == TimeOfDay(hour: 23, minute: 59))
    }

    @Test func codableRoundTripAndOlderData() throws {
        let full = Exam(name: "Physics", courseID: UUID(), colorIndex: 3, day: day, start: TimeOfDay("14:00")!,
                        end: TimeOfDay("16:00")!, room: "Gym", seat: "42", note: "Calculator allowed")
        let data = try JSONEncoder().encode(full)
        #expect(try JSONDecoder().decode(Exam.self, from: data) == full)
        let minimal = #"{"id":"\#(UUID().uuidString)","name":"Art","day":"2026-12-28","start":"09:00","end":"10:00"}"#
        let decoded = try JSONDecoder().decode(Exam.self, from: Data(minimal.utf8))
        #expect(decoded.name == "Art")
        #expect(decoded.room.isEmpty && decoded.seat.isEmpty && decoded.note.isEmpty)
        #expect(decoded.courseID == nil && decoded.colorIndex == 0)
    }
}
