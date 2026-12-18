import SwiftUI
import SwiftData
import CourseKit

// Final exams (0.7.3, docs/design-0.7.md §7): the strip on top of the timetable, the list, the editor, and the row
// shared by the list and Today. Exams glow in Siri's flowing colours (`FlowingGlow.swift`) so they stand out from
// classes; they bring no notifications.

/// What the exam editor sheet is showing.
enum ExamEditorTarget: Identifiable {
    case new(day: LocalDate)
    case edit(Exam)

    var id: String {
        switch self {
        case .new(let day): "new-exam-\(day)"
        case .edit(let exam): exam.id.uuidString
        }
    }
}

extension Exam {
    var color: Color { CoursePalette.color(colorIndex) }

    /// "Tue, Dec 29"
    var dateText: String {
        day.date().formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())
    }

    /// Room and seat, whichever are filled in: "A101 · Seat 27".
    var details: String {
        var parts: [String] = []
        if !room.isEmpty { parts.append(room) }
        if !seat.isEmpty { parts.append(String(localized: "Seat \(seat)")) }
        return parts.joined(separator: " · ")
    }
}

extension ExamDistance {
    /// "In 5 days", "Tomorrow", "Today", "Now", "Done".
    var text: String {
        switch self {
        case .inDays(let days): String(localized: "In \(days) days")
        case .tomorrow: String(localized: "Tomorrow")
        case .today: String(localized: "Today")
        case .now: String(localized: "In progress")
        case .finished: String(localized: "Done")
        }
    }
}

extension ExamIssue {
    var message: String {
        switch self {
        case .missingName: String(localized: "Enter the exam's name.")
        case .endsBeforeStart: String(localized: "The exam must end after it starts.")
        }
    }
}

/// On top of the timetable while exams lie ahead: the next one and how far off it is, glowing. Opens the list.
struct ExamStrip: View {
    let next: Exam
    let count: Int
    let now: Moment
    let glass: Bool
    let action: () -> Void

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        Button(action: action) {
            HStack(spacing: 8) {
                FlowingTag(Text("Final Exams"))
                Text(verbatim: next.name)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                Text(verbatim: when)
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .layoutPriority(1)
                Spacer(minLength: 4)
                if count > 1 {
                    Text(verbatim: "+\(count - 1)")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            .foregroundStyle(.primary)
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .modifier(StripSurface(glass: glass, shape: shape))
            .flowingGlow(shape, lineWidth: 1.5, halo: 4)
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .accessibilityIdentifier("examStrip")
    }

    /// "Tomorrow 09:00", "In 3 days", "Today 14:30", "In progress".
    private var when: String {
        let distance = next.distance(at: now)
        switch distance {
        case .tomorrow, .today: return "\(distance.text) \(next.start)"
        default: return distance.text
        }
    }
}

private struct StripSurface<S: InsettableShape>: ViewModifier {
    let glass: Bool
    let shape: S

    @ViewBuilder
    func body(content: Content) -> some View {
        if glass {
            content.glassCard(cornerRadius: 12)
        } else {
            content.background(.regularMaterial, in: shape)
        }
    }
}

/// An exam in a list: its stripe, the flowing "Final Exam" label and how far off it is, the name, when, where and
/// the note.
struct ExamRow: View {
    let exam: Exam
    let now: Moment
    var showsDate = true
    /// To-dos of that day naming another room (0.8.1): shown in yellow, to check the official notice.
    var roomWarnings: [ExamRoomMismatch] = []

    var body: some View {
        let distance = exam.distance(at: now)
        let finished = distance == .finished
        HStack(spacing: 12) {
            RoundedRectangle(cornerRadius: 3)
                .fill(exam.color)
                .frame(width: 6)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    if finished {
                        Text("Final Exam")
                            .font(.caption2.weight(.heavy))
                            .textCase(.uppercase)
                            .foregroundStyle(.secondary)
                    } else {
                        FlowingTag(Text("Final Exam"))
                    }
                    Text(verbatim: distance.text)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(distance == .now ? exam.color : Color.secondary)
                }
                Text(verbatim: exam.name)
                    .font(.headline)
                Text(verbatim: showsDate ? "\(exam.dateText) · \(exam.timeRange)" : exam.timeRange)
                    .font(.subheadline.monospacedDigit())
                if !exam.details.isEmpty {
                    Text(verbatim: exam.details)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                if !exam.note.isEmpty {
                    Text(verbatim: exam.note)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(3)
                }
                if !finished {
                    ForEach(roomWarnings) { warning in
                        ExamRoomWarning(warning: warning)
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 2)
        .opacity(finished ? 0.55 : 1)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("exam-\(exam.name)")
    }
}

/// "To-do “考场改到西6102？” says 西6102, not 西4104. Check the official notice." (0.8.1)
struct ExamRoomWarning: View {
    let warning: ExamRoomMismatch

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.yellow)
            Text("To-do “\(warning.todoTitle)” says \(warning.todoRoom), not \(warning.examRoom). Check the official notice.")
                .fixedSize(horizontal: false, vertical: true)
        }
        .font(.caption.weight(.medium))
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(Color.yellow.opacity(0.2), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .padding(.top, 2)
        .accessibilityIdentifier("examRoomWarning")
    }
}

/// Timetable → Final Exams: the exams ahead (glowing) and those done; add, edit, delete, or jump to an exam's week.
struct ExamListView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(PlannerModel.self) private var planner
    @Query(sort: \ExamRecord.createdAt) private var records: [ExamRecord]

    let timetable: Timetable
    /// Shows that teaching week in the timetable.
    var showWeek: ((Int) -> Void)?
    @State private var editing: ExamEditorTarget?

    var body: some View {
        let exams = records.map(\.exam)
        NavigationStack {
            TimelineView(.everyMinute) { timeline in
                let now = Moment(timeline.date)
                let upcoming = Exam.upcoming(exams, at: now)
                let finished = Exam.finished(exams, at: now)
                let warnings = ExamRooms.mismatches(exams: upcoming, todos: planner.todos, notes: planner.todoNotes,
                                                    courses: timetable.courses)
                List {
                    if exams.isEmpty {
                        Section {
                            VStack(spacing: 10) {
                                Image(systemName: "graduationcap")
                                    .font(.largeTitle)
                                    .foregroundStyle(.secondary)
                                Text("No exams yet")
                                    .font(.headline)
                                Text("Add your final exams: they glow on the timetable in their week and on Today.")
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                                    .multilineTextAlignment(.center)
                                Button("New Exam") { editing = .new(day: LocalDate(.now)) }
                                    .buttonStyle(.borderedProminent)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 16)
                        }
                    }
                    if !upcoming.isEmpty {
                        Section("Upcoming") {
                            ForEach(upcoming) { exam in
                                row(exam, now: now, warnings: warnings.filter { $0.examID == exam.id })
                                    .flowingRowCard()
                            }
                        }
                    }
                    if !finished.isEmpty {
                        Section("Finished") {
                            ForEach(finished) { exam in
                                row(exam, now: now)
                            }
                        }
                    }
                }
            }
            .paperBackground()
            .navigationTitle("Final Exams")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                        .accessibilityIdentifier("examsDone")
                }
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        editing = .new(day: LocalDate(.now))
                    } label: {
                        Label("New Exam", systemImage: "plus")
                    }
                    .accessibilityIdentifier("addExam")
                }
            }
            .sheet(item: $editing) { target in
                ExamEditorView(timetable: timetable, target: target)
            }
        }
    }

    private func row(_ exam: Exam, now: Moment, warnings: [ExamRoomMismatch] = []) -> some View {
        ExamRow(exam: exam, now: now, roomWarnings: warnings)
            .onTapGesture { editing = .edit(exam) }
            .swipeActions {
                Button("Delete", role: .destructive) { delete(exam.id) }
            }
            .contextMenu {
                if let showWeek {
                    Button {
                        showWeek(exam.displayWeek(in: timetable.semester))
                        dismiss()
                    } label: {
                        Label("Show in Timetable", systemImage: "calendar")
                    }
                }
                Button(role: .destructive) {
                    delete(exam.id)
                } label: {
                    Label("Delete", systemImage: "trash")
                }
            }
    }

    private func delete(_ id: UUID) {
        for record in records where record.id == id {
            context.delete(record)
        }
        try? context.save()
    }
}

/// Adds or edits an exam: the course (its name, colour and room are copied) or any name, the date and times, room,
/// seat and a note.
struct ExamEditorView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss

    let timetable: Timetable
    let isNew: Bool
    @State private var draft: Exam
    @State private var confirmingDelete = false

    init(timetable: Timetable, target: ExamEditorTarget) {
        self.timetable = timetable
        switch target {
        case .new(let day):
            isNew = true
            var exam = Exam.draft(for: nil, day: day)
            exam.colorIndex = Course.suggestedColorIndex(avoiding: [])
            _draft = State(initialValue: exam)
        case .edit(let exam):
            isNew = false
            _draft = State(initialValue: exam)
        }
    }

    /// One entry per course name (a course meeting twice a week has two records).
    private var courseChoices: [Course] {
        var seen = Set<String>()
        return timetable.courses
            .filter { seen.insert($0.name).inserted }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    private var issues: [ExamIssue] { draft.issues }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    if !courseChoices.isEmpty {
                        Picker("Course", selection: courseBinding) {
                            Text("Other").tag(UUID?.none)
                            ForEach(courseChoices) { course in
                                Text(verbatim: course.name).tag(UUID?.some(course.id))
                            }
                        }
                        .accessibilityIdentifier("examCourse")
                    }
                    TextField("Exam name", text: $draft.name)
                        .accessibilityIdentifier("examName")
                }

                Section("Time") {
                    DatePicker("Date", selection: dayBinding, displayedComponents: .date)
                    DatePicker("Starts", selection: timeBinding(\.start), displayedComponents: .hourAndMinute)
                    DatePicker("Ends", selection: timeBinding(\.end), displayedComponents: .hourAndMinute)
                }

                Section {
                    LabeledContent("Room") {
                        TextField("Optional", text: $draft.room)
                            .multilineTextAlignment(.trailing)
                    }
                    LabeledContent("Seat") {
                        TextField("Optional", text: $draft.seat)
                            .multilineTextAlignment(.trailing)
                            .accessibilityIdentifier("examSeat")
                    }
                    TextField("Note, e.g. bring a calculator", text: $draft.note, axis: .vertical)
                }

                Section("Color") {
                    ColorPickerRow(selection: $draft.colorIndex)
                }

                if !issues.isEmpty {
                    Section {
                        ForEach(issues, id: \.self) { issue in
                            Label(issue.message, systemImage: "exclamationmark.circle.fill")
                                .foregroundStyle(.red)
                        }
                    }
                }

                if !isNew {
                    Section {
                        Button("Delete Exam", role: .destructive) { confirmingDelete = true }
                    }
                }
            }
            .paperBackground()
            .navigationTitle(isNew ? Text("New Exam") : Text("Edit Exam"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .accessibilityIdentifier("examCancel")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }
                        .disabled(!issues.isEmpty)
                        .accessibilityIdentifier("examSave")
                }
            }
            .confirmationDialog("Delete this exam?", isPresented: $confirmingDelete, titleVisibility: .visible) {
                Button("Delete", role: .destructive) { delete() }
            }
            .onChange(of: draft.start) { old, new in
                // Keeps the length when the start moves.
                let length = draft.end.minutes - old.minutes
                if length > 0 {
                    draft.end = TimeOfDay(minutes: min(new.minutes + length, 24 * 60 - 1))
                }
            }
        }
    }

    /// Picking a course copies its name, colour and room.
    private var courseBinding: Binding<UUID?> {
        Binding(
            get: { draft.courseID.flatMap { id in courseChoices.contains { $0.id == id } ? id : nil } },
            set: { id in
                draft.courseID = id
                guard let course = courseChoices.first(where: { $0.id == id }) else { return }
                draft.name = course.name
                draft.colorIndex = course.colorIndex
                if !course.room.isEmpty { draft.room = course.room }
            }
        )
    }

    private var dayBinding: Binding<Date> {
        Binding(get: { draft.day.date() }, set: { draft.day = LocalDate($0) })
    }

    private func timeBinding(_ keyPath: WritableKeyPath<Exam, TimeOfDay>) -> Binding<Date> {
        Binding(get: { draft.day.date(at: draft[keyPath: keyPath]) }, set: { draft[keyPath: keyPath] = TimeOfDay($0) })
    }

    private func save() {
        var exam = draft
        exam.name = exam.name.trimmingCharacters(in: .whitespacesAndNewlines)
        exam.room = exam.room.trimmingCharacters(in: .whitespacesAndNewlines)
        exam.seat = exam.seat.trimmingCharacters(in: .whitespacesAndNewlines)
        exam.note = exam.note.trimmingCharacters(in: .whitespacesAndNewlines)
        if let record = record(for: exam.id) {
            record.update(from: exam)
        } else {
            context.insert(ExamRecord(exam))
        }
        try? context.save()
        dismiss()
    }

    private func delete() {
        if let record = record(for: draft.id) {
            context.delete(record)
            try? context.save()
        }
        dismiss()
    }

    private func record(for id: UUID) -> ExamRecord? {
        var descriptor = FetchDescriptor<ExamRecord>(predicate: #Predicate<ExamRecord> { record in record.id == id })
        descriptor.fetchLimit = 1
        return try? context.fetch(descriptor).first
    }
}
