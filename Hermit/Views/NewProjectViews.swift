import SwiftUI

/// A new project from as little or as much as you want to write. One you already have is offered first; otherwise
/// its page opens and fills in as things are found.
struct NewProjectSheet: View {
    let areas: [Area]
    /// Opens a project's page once this has closed.
    let open: (String) -> Void
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var area: String?
    @State private var working = false
    @State private var match: NewProject.Match?
    @State private var problem: String?
    @FocusState private var typing: Bool

    private var words: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    TextField("A few words, or the whole brief", text: $text, axis: .vertical)
                        .lineLimit(4...12).focused($typing)
                        .font(.system(size: scaled(17)))
                        .padding(14)
                        .background(Theme.surfaceRaised, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(Theme.hairline))
                        .disabled(working)
                    if !areas.isEmpty { areaPicker }
                    if working {
                        HStack(spacing: 8) {
                            ProgressView().controlSize(.small)
                            Text("Checking the projects you have…").foregroundStyle(Theme.secondary)
                        }
                        .font(.system(size: scaled(14), weight: .medium))
                    } else if let match {
                        matchCard(match)
                    } else {
                        Text("Hermit looks through your chats, mail, calendar and files for the rest, then asks only what it couldn't find.")
                            .font(.system(size: scaled(14))).foregroundStyle(Theme.secondary)
                    }
                    if let problem {
                        Label(problem, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                            .font(.system(size: scaled(14))).fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(16)
                .frame(maxWidth: 640)
                .frame(maxWidth: .infinity)
                .animation(.snappy, value: match)
            }
            .foregroundStyle(Theme.primary)
            .background(Theme.surface)
            .navigationTitle("New project")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") { add() }.disabled(working || words.isEmpty || match != nil)
                }
            }
        }
        .presentationDetents([.medium, .large])
        .interactiveDismissDisabled(working)
        .onAppear { typing = true }
        .onChange(of: text) { match = nil; problem = nil }
    }

    private var areaPicker: some View {
        HStack {
            Text("Area").foregroundStyle(Theme.secondary)
            Spacer()
            Picker("Area", selection: $area) {
                Text("Choose for me").tag(String?.none)
                ForEach(areas) { Text($0.name).tag(String?.some($0.slug)) }
            }
            .tint(Theme.primary)
            .disabled(working)
        }
        .font(.system(size: scaled(15)))
        .padding(.leading, 4)
    }

    private func matchCard(_ match: NewProject.Match) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("You already have \(match.name)").font(.system(size: scaled(16), weight: .semibold))
            Text(match.place).font(.system(size: scaled(14))).foregroundStyle(Theme.secondary)
            HStack(spacing: 8) {
                Button {
                    Haptics.step()
                    finish(match.name)
                } label: {
                    Text("Open it").foregroundStyle(Theme.pillText).padding(.horizontal, 14).frame(height: scaledHeight(32))
                        .background(Theme.pill, in: Capsule())
                }
                Button { add(anyway: true) } label: {
                    Text("Make a new one").padding(.horizontal, 14).frame(height: scaledHeight(32))
                        .background(Theme.fill, in: Capsule())
                }
            }
            .font(.system(size: scaled(14), weight: .semibold))
            .buttonStyle(.plain)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.surfaceRaised, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(Theme.hairline))
    }

    private func finish(_ name: String) {
        open(name)
        dismiss()
    }

    private func add(anyway: Bool = false) {
        guard let api = store.bridgeAPI, !working, !words.isEmpty else { return }
        Haptics.step()
        typing = false
        working = true
        problem = nil
        Task {
            defer { working = false }
            do {
                let answer = try await api.newProject(words, area: area, anyway: anyway)
                if let made = answer.made { finish(made) } else { match = answer.match }
            } catch {
                problem = AppStore.friendly(error)
            }
        }
    }
}

/// A new project's page being filled: each thing being looked at, ticked as it's done.
struct BuildCard: View {
    let update: SubjectPage.Update
    let tint: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionLabel(text: "Setting this up", tint: tint, symbol: "wand.and.stars").padding(.leading, -6)
            ForEach(update.steps ?? [], id: \.label) { step in
                HStack(spacing: 10) {
                    if step.done {
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(.green).frame(width: 20)
                    } else {
                        ProgressView().controlSize(.small).frame(width: 20)
                    }
                    Text(step.label).foregroundStyle(step.done ? Theme.secondary : Theme.primary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .font(.system(size: scaled(15)))
                .accessibilityElement(children: .combine)
                .accessibilityValue(step.done ? "Done" : "Under way")
            }
            Text("It takes a few minutes. You can leave, and what's found will be here.")
                .font(.system(size: scaled(13))).foregroundStyle(Theme.tertiary)
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.background, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(Theme.hairline))
        .shadow(color: .black.opacity(0.06), radius: 12, y: 4)
        .animation(.snappy, value: update)
    }
}

/// What only you can answer about a project. An answer goes into its next brief.
struct QuestionsCard: View {
    let questions: [String]
    let tint: Color
    let answer: (_ question: String, _ text: String) -> Void
    let skip: (String) -> Void
    @State private var asking: String?
    @State private var text = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionLabel(text: "Only you know", tint: tint, symbol: "questionmark.bubble", help: Help.questions)
            VStack(alignment: .leading, spacing: 16) {
                ForEach(questions, id: \.self) { question in
                    VStack(alignment: .leading, spacing: 8) {
                        Text(question).font(.system(size: scaled(16), weight: .medium)).fixedSize(horizontal: false, vertical: true)
                        HStack {
                            Button {
                                Haptics.tap()
                                text = ""
                                asking = question
                            } label: {
                                Text("Answer").font(.system(size: scaled(14), weight: .semibold)).foregroundStyle(Theme.pillText)
                                    .padding(.horizontal, 14).frame(height: scaledHeight(32)).background(Theme.pill, in: Capsule())
                            }
                            Spacer(minLength: 0)
                            Button("Doesn't matter") { skip(question) }
                                .font(.system(size: scaled(14), weight: .medium)).foregroundStyle(Theme.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(tint.opacity(0.08), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(tint.opacity(0.3)))
        }
        .alert(asking ?? "", isPresented: Binding(get: { asking != nil }, set: { if !$0 { asking = nil } })) {
            TextField("Your answer", text: $text)
            Button("Cancel", role: .cancel) {}
            Button("Save") { [asking] in
                let words = text.trimmingCharacters(in: .whitespacesAndNewlines)
                if let asking, !words.isEmpty { answer(asking, words) }
            }
        }
    }
}

/// The day a project is due, for one whose dates aren't kept in a record.
struct DueEditor: View {
    let due: ProjectList.Project.Due?
    let save: (String?) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var day: Date

    init(due: ProjectList.Project.Due?, save: @escaping (String?) -> Void) {
        self.due = due
        self.save = save
        _day = State(initialValue: due?.day ?? .now)
    }

    var body: some View {
        NavigationStack {
            Form {
                DatePicker("Due", selection: $day, displayedComponents: .date).datePickerStyle(.graphical)
                if due != nil {
                    Button("Remove the date", role: .destructive) { save(nil); dismiss() }
                }
            }
            .navigationTitle("Due")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save(SubjectPage.Source.Field.written(day)); dismiss() }
                }
            }
        }
        .presentationDetents([.large])
    }
}
