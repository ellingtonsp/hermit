import SwiftUI

/// How fresh a project's page is, with one tap to bring it up to date, and each step while that happens.
struct UpdateLine: View {
    let update: SubjectPage.Update
    /// When what's on the page was last checked, the oldest part first.
    let checked: Date?
    let start: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if update.running {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text(update.words).foregroundStyle(Theme.secondary).lineLimit(2)
                }
                .frame(minHeight: scaledHeight(32))
                .accessibilityElement(children: .combine)
            } else {
                Button {
                    Haptics.tap()
                    start()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "arrow.clockwise").font(.system(size: scaled(12), weight: .semibold))
                        Text("Update").fontWeight(.semibold)
                        if let checked {
                            Text(checked.formatted(.relative(presentation: .named))).foregroundStyle(Theme.secondary)
                        }
                    }
                    .lineLimit(1)
                    .padding(.horizontal, 12).frame(height: scaledHeight(32))
                    .background(Theme.fill, in: Capsule())
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Update this page")
                .accessibilityValue(checked.map { "Last checked \($0.formatted(.relative(presentation: .named)))" } ?? "")
                if let problem = update.problem {
                    Label(problem, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                        .font(.system(size: scaled(13))).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .font(.system(size: scaled(13), weight: .medium))
        .animation(.snappy, value: update)
    }
}

/// How a change to one field of the record is going.
struct RecordChangeLine: View {
    let change: SubjectPage.Record.Change
    let source: String

    var body: some View {
        Group {
            if change.state == "working" {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("Changing \(source)…").foregroundStyle(Theme.secondary)
                }
            } else {
                Label(change.problem ?? "That change didn't go through.", systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
            }
        }
        .font(.system(size: scaled(13), weight: .medium))
        .accessibilityElement(children: .combine)
    }
}

/// The project's row in its source of truth, as a bot last read it: its stage, then its other fields. The arrow
/// opens the row. Tapping a field changes it there, through its bot.
struct RecordCard: View {
    let record: SubjectPage.Record
    let tint: Color
    /// The area's stages, to show how far along it is.
    var stages: [String] = []
    /// Fields whose change shows below, where it was asked for, rather than here too.
    var elsewhere: Set<String> = []
    let edit: (SubjectPage.Source.Field) -> Void
    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                AppTile(app: app, url: record.url, size: 20)
                Text(record.source.uppercased()).font(.system(size: scaled(12), weight: .bold)).tracking(0.6)
                    .foregroundStyle(tint)
                HelpButton(topic: Help.record).padding(.vertical, -6)
                Spacer(minLength: 0)
                if let link = record.link {
                    Button { Haptics.tap(); openURL(link) } label: {
                        HStack(spacing: 4) {
                            Text("Open")
                            Image(systemName: "arrow.up.right").font(.system(size: scaled(11), weight: .bold))
                        }
                        .font(.system(size: scaled(13), weight: .semibold)).foregroundStyle(tint)
                        .padding(.leading, 12).padding(.vertical, 6).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Open the row in \(record.source)")
                }
            }
            if record.url != nil {
                let stage = Text(record.stage ?? "No status in the row")
                    .font(.system(size: scaled(22), weight: .semibold))
                    .foregroundStyle(record.stage == nil ? Theme.secondary : Theme.primary)
                if let amount = record.amount {
                    row(amount) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(amount.value).font(.system(size: scaled(36), weight: .bold)).tracking(-0.6)
                                .lineLimit(1).minimumScaleFactor(0.5)
                            Text(amount.label).font(.system(size: scaled(13))).foregroundStyle(Theme.secondary)
                        }
                    }
                }
                VStack(alignment: .leading, spacing: 8) {
                    if let field = record.stageField {
                        row(field) { stage }
                    } else {
                        stage
                    }
                    if let reached = record.reached(in: stages) {
                        HStack(spacing: 4) {
                            ForEach(0..<stages.count, id: \.self) { index in
                                Capsule().fill(index <= reached ? tint : Theme.fill).frame(height: 6)
                            }
                        }
                        .accessibilityElement()
                        .accessibilityLabel("Stage \(reached + 1) of \(stages.count)")
                    }
                }
                ForEach(record.details.filter { $0 != record.amount }, id: \.self) { field in
                    row(field) {
                        HStack(alignment: .firstTextBaseline, spacing: 10) {
                            Text(field.label).font(.system(size: scaled(13))).foregroundStyle(Theme.secondary)
                                .frame(width: 104, alignment: .leading)
                            Text(field.shown).font(.system(size: scaled(14))).lineLimit(4)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            }
            HStack(spacing: 6) {
                if record.reading == true { ProgressView().controlSize(.mini) }
                Text(note).font(.system(size: scaled(12))).foregroundStyle(Theme.tertiary)
            }
        }
        .multilineTextAlignment(.leading)
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.background, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(tint.opacity(0.35)))
        .shadow(color: .black.opacity(0.06), radius: 12, y: 4)
    }

    @ViewBuilder
    private func row(_ field: SubjectPage.Source.Field, @ViewBuilder content: () -> some View) -> some View {
        let change = record.change(field.label)
        VStack(alignment: .leading, spacing: 6) {
            if record.can_change == true, change?.state != "working" {
                Button { Haptics.tap(); edit(field) } label: {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        content()
                        Spacer(minLength: 0)
                        Image(systemName: "pencil").font(.system(size: scaled(12), weight: .semibold)).foregroundStyle(Theme.tertiary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(field.label): \(field.shown)")
                .accessibilityHint("Changes it in \(record.source)")
            } else {
                content()
            }
            if let change, !elsewhere.contains(field.label) { RecordChangeLine(change: change, source: record.source) }
        }
    }

    private var app: String {
        record.url.map { $0.contains("notion") ? "Notion" : $0.contains("linear") ? "Linear" : record.source } ?? record.source
    }

    private var note: String {
        if let checked = record.checked {
            let when = Date(timeIntervalSince1970: checked).formatted(.relative(presentation: .named))
            return record.reading == true ? "Read \(when), reading again" : "Read from the row \(when)"
        }
        if record.missing != nil { return "No row in \(record.source) for this project" }
        return record.reading == true ? "Reading its row in \(record.source)" : "Not read from \(record.source) yet"
    }
}

/// Where newer mail or cards show the row is out of date: the value now, the new one and what shows it. Update
/// makes the change; Edit changes the words first; Not this drops it.
struct BehindCard<Evidence: View>: View {
    let behind: [SubjectPage.Brief.Behind]
    let record: SubjectPage.Record
    let tint: Color
    let prepares: Bool
    let change: ([SubjectPage.Brief.Behind]) -> Void
    let edit: (SubjectPage.Brief.Behind) -> Void
    let drop: (SubjectPage.Brief.Behind) -> Void
    @ViewBuilder let evidence: (SubjectPage.Brief.Behind) -> Evidence

    private var open: [SubjectPage.Brief.Behind] { behind.filter { record.change($0.field)?.state != "working" } }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionLabel(text: "\(record.source) is behind", tint: tint, symbol: "arrow.triangle.2.circlepath", help: Help.behind)
            VStack(alignment: .leading, spacing: 18) {
                ForEach(behind, id: \.self) { item in
                    VStack(alignment: .leading, spacing: 8) {
                        Text(item.field).font(.system(size: scaled(12), weight: .semibold)).foregroundStyle(Theme.tertiary)
                        // Short values read across; sentences read down.
                        ViewThatFits(in: .horizontal) {
                            HStack(alignment: .firstTextBaseline, spacing: 6) {
                                was(item).lineLimit(1)
                                if !item.record.isEmpty {
                                    Image(systemName: "arrow.right").font(.system(size: scaled(11), weight: .bold)).foregroundStyle(tint)
                                }
                                Text(item.now).fontWeight(.semibold).lineLimit(1)
                            }
                            VStack(alignment: .leading, spacing: 5) {
                                was(item).font(.system(size: scaled(13)))
                                Text(item.now).fontWeight(.semibold)
                            }
                            .fixedSize(horizontal: false, vertical: true)
                        }
                        .font(.system(size: scaled(15)))
                        evidence(item)
                        if record.can_change == true { actions(item) }
                    }
                }
                if record.can_change == true, open.count > 1 {
                    Button { Haptics.step(); change(open) } label: { pill("Update all \(open.count)", primary: false) }
                        .buttonStyle(.plain)
                } else if record.can_change != true {
                    Text(prepares ? "Its bot prepares each change as a card to approve. Nothing changes in \(record.source) until you do."
                                  : "Turn on Prepare drafts and updates for this area to get each change as a card to approve.")
                        .font(.system(size: scaled(12))).foregroundStyle(Theme.tertiary)
                }
            }
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(tint.opacity(0.08), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(tint.opacity(0.3)))
        }
    }

    @ViewBuilder private func was(_ item: SubjectPage.Brief.Behind) -> some View {
        if !item.record.isEmpty { Text(item.record).strikethrough().foregroundStyle(Theme.secondary) }
    }

    @ViewBuilder private func actions(_ item: SubjectPage.Brief.Behind) -> some View {
        let going = record.change(item.field)
        if let going { RecordChangeLine(change: going, source: record.source) }
        if going?.state != "working" {
            HStack(spacing: 8) {
                Button { Haptics.step(); change([item]) } label: { pill("Update", primary: true) }
                Button { Haptics.tap(); edit(item) } label: { pill("Edit", primary: false) }
                Spacer(minLength: 0)
                Button("Not this") { Haptics.tap(); drop(item) }
                    .font(.system(size: scaled(14), weight: .medium)).foregroundStyle(Theme.secondary)
            }
            .buttonStyle(.plain)
        }
    }

    private func pill(_ title: String, primary: Bool) -> some View {
        Text(title).font(.system(size: scaled(14), weight: .semibold))
            .foregroundStyle(primary ? Theme.pillText : Theme.primary)
            .padding(.horizontal, 14).frame(height: scaledHeight(32))
            .background(primary ? Theme.pill : Theme.fill, in: Capsule())
            .contentShape(Capsule())
    }
}

/// A new value for one field of the record: a day for a date, the area's stages for a stage, words otherwise.
struct RecordFieldEditor: View {
    let field: SubjectPage.Source.Field
    let source: String
    let link: URL?
    /// Offered for the stage.
    let choices: [String]
    let save: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var text: String
    @State private var day: Date
    private let isDay: Bool

    /// `start` is the value to begin from, when it isn't the field's own.
    init(field: SubjectPage.Source.Field, start: String? = nil, source: String, link: URL?, choices: [String],
         save: @escaping (String) -> Void) {
        self.field = field
        self.source = source
        self.link = link
        self.choices = choices
        self.save = save
        let value = start ?? field.value
        _text = State(initialValue: value)
        _day = State(initialValue: SubjectPage.Source.Field(label: field.label, value: value).day ?? .now)
        isDay = field.day != nil
    }

    private var value: String {
        isDay ? SubjectPage.Source.Field.written(day) : text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        NavigationStack {
            Form {
                if field.mayBeCut {
                    Section {
                        Text("This is too long to change here without losing part of it.")
                        if let link { Button("Open the row") { dismiss(); openURL(link) } }
                    }
                } else if isDay {
                    Section {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach([("Today", 0), ("Tomorrow", 1), ("In 3 days", 3), ("In a week", 7), ("In 2 weeks", 14)], id: \.1) { name, days in
                                    Button(name) {
                                        Haptics.tap()
                                        day = Calendar.current.date(byAdding: .day, value: days, to: .now) ?? .now
                                    }
                                    .buttonStyle(.bordered).buttonBorderShape(.capsule)
                                }
                            }
                        }
                        DatePicker(field.label, selection: $day, displayedComponents: .date).datePickerStyle(.graphical)
                    }
                } else {
                    if !choices.isEmpty {
                        Section("Stages") {
                            ForEach(choices, id: \.self) { choice in
                                Button { Haptics.tap(); text = choice } label: {
                                    HStack {
                                        Text(choice).foregroundStyle(Theme.primary)
                                        Spacer()
                                        if choice == text { Image(systemName: "checkmark").foregroundStyle(Theme.secondary) }
                                    }
                                }
                            }
                        }
                    }
                    Section {
                        TextField(field.label, text: $text, axis: .vertical).lineLimit(1...8)
                    }
                }
                Section {} footer: {
                    Text("Changes this field in \(source) through the bot that reads it, then reads the row back. It takes about a minute.")
                }
            }
            .navigationTitle(field.label)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Change") { save(value); dismiss() }
                        .disabled(field.mayBeCut || value.isEmpty || value == field.value || value.count >= SubjectPage.Source.Field.limit)
                }
            }
        }
        .presentationDetents(isDay || !choices.isEmpty ? [.large] : [.medium, .large])
    }
}
