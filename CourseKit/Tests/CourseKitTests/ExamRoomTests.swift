import Foundation
import Testing
@testable import CourseKit

/// 0.8.1: rooms named in to-dos that differ from their exam's, and moving overdue to-dos.
@Suite struct ExamRoomTests {
    let day = LocalDate(year: 2027, month: 1, day: 8)

    func exam(_ name: String = "高数", room: String = "西4104", courseID: UUID? = nil) -> Exam {
        Exam(name: name, courseID: courseID, day: day, start: TimeOfDay(hour: 9, minute: 0), end: TimeOfDay(hour: 11, minute: 0), room: room)
    }

    @Test func findsRoomsWithTheirBuilding() {
        #expect(ExamRooms.mentions(in: "高数考试 西6102").map(\.text) == ["西6102"])
        #expect(ExamRooms.mentions(in: "Exam in Room 204, then A305").map(\.text) == ["Room 204", "A305"])
        #expect(ExamRooms.mentions(in: "去教2-101和B-203").map(\.number) == ["2-101", "203"])
        #expect(ExamRooms.mentions(in: "西４１０４").map(\.number) == ["4104"], "full-width digits")
    }

    @Test func numbersThatAreNotRooms() {
        #expect(ExamRooms.mentions(in: "背50个单词").isEmpty, "too short")
        #expect(ExamRooms.mentions(in: "在2027年1月考试").isEmpty, "a year")
        #expect(ExamRooms.mentions(in: "考试 08:30 到 10:30").isEmpty, "times")
        #expect(ExamRooms.mentions(in: "第1234页").isEmpty, "a page")
        #expect(ExamRooms.mentions(in: "call 13800138000").isEmpty, "a phone number is too long")
        #expect(ExamRooms.mentions(in: "4104").isEmpty, "a bare number needs a building")
    }

    @Test func aToDoAboutTheExamWithAnotherRoom() {
        let calculus = exam()
        let todos = [
            Todo(title: "高数考试 西6102", day: day),                       // the case from the owner's data
            Todo(title: "高数考试 西4104 带准考证", day: day),               // same room: fine
            Todo(title: "取快递 菜鸟驿站A102", day: day),                     // not about the exam
            Todo(title: "Bring ID", day: day),                               // no room
            Todo(title: "期末 西6102", day: day.adding(days: 1)),             // another day
            Todo(title: "高数考试 西6102", day: day, isDone: true),          // done
        ]
        let found = ExamRooms.mismatches(exams: [calculus], todos: todos)
        #expect(found.map(\.todoTitle) == ["高数考试 西6102"])
        #expect(found.first?.todoRoom == "西6102")
        #expect(found.first?.examRoom == "西4104")
    }

    @Test func notesAndTheCourseNameCountToo() {
        let courseID = UUID()
        let course = Course(id: courseID, name: "Calculus", weekday: .friday, startPeriod: 1, weeks: CourseWeeks(first: 1, last: 16))
        let final = exam("Final A", room: "4104", courseID: courseID)
        let todo = Todo(title: "Calculus", day: day)
        let byNotes = ExamRooms.mismatches(exams: [final], todos: [todo], notes: [todo.id: "Room changed to W6102"], courses: [course])
        #expect(byNotes.map(\.todoRoom) == ["W6102"], "a bare-number exam room, the course name in the title, the room in the notes")
        #expect(ExamRooms.mismatches(exams: [exam(room: "Hall")], todos: [Todo(title: "高数考试 西6102", day: day)]).isEmpty,
                "an exam room without a number can't be compared")
    }

    @Test func overdueAndMovingToToday() {
        let today = LocalDate(year: 2026, month: 12, day: 18)
        let calculusID = UUID()
        let calculus = Course(id: calculusID, name: "Calculus", weekday: .friday, startPeriod: 1, weeks: CourseWeeks(first: 1, last: 18))
        let timetable = Timetable(semester: Semester(startingOn: LocalDate(year: 2026, month: 9, day: 7)), courses: [calculus])
        let todos = [
            Todo(title: "B old", day: today.adding(days: -40)),
            Todo(title: "A yesterday", day: today.adding(days: -1), timing: .at(TimeOfDay(hour: 9, minute: 0))),
            Todo(title: "done", day: today.adding(days: -3), isDone: true),
            Todo(title: "today", day: today),
            Todo(title: "after Thursday's class", day: today.adding(days: -1), timing: .afterClass(courseID: calculusID)),
        ]
        #expect(Todo.overdue(todos, today: today).map(\.title) == ["B old", "A yesterday", "after Thursday's class"])
        #expect(timetable.moved(todos[1], to: today).timing == .at(TimeOfDay(hour: 9, minute: 0)))
        #expect(timetable.moved(todos[4], to: today).timing == .afterClass(courseID: calculusID), "Calculus meets on Friday the 18th")
        #expect(timetable.moved(todos[4], to: today.adding(days: 1)).timing == .anytime, "not on Saturday")
        #expect(timetable.moved(todos[0], to: today).day == today)
    }
}
