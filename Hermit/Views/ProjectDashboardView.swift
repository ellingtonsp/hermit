import Charts
import SwiftUI

/// The rounded panel each part of a project's page sits on.
struct ProjectPanel<Content: View>: View {
    var spacing: CGFloat = 16
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: spacing) { content }
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.background, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(Theme.hairline))
            .shadow(color: .black.opacity(0.06), radius: 12, y: 4)
    }
}

/// A project at a glance: a large line, then what fits it. Tapping a part, a leg or a figure shows what it rests on.
struct ProjectDashboardCard<Chips: View>: View {
    let board: ProjectDashboard
    let due: ProjectList.Project.Due?
    let tint: Color
    /// Sets the day it's due, when that's the owner's to set.
    var date: (() -> Void)?
    /// Says a part is done or isn't, or that something shown is wrong.
    let correct: (_ text: String, _ how: String) -> Void
    /// Puts today's number on the trend; nil takes the last one back.
    let log: (Double?) -> Void
    @ViewBuilder let chips: ([SubjectPage.Brief.Evidence]) -> Chips
    /// The row whose evidence is showing.
    @State private var open: String?
    @State private var logging = false
    @State private var number = ""

    var body: some View {
        ProjectPanel {
            header
            switch board.kind {
            case "checklist": checklist
            case "trend": trend
            case "itinerary": itinerary
            default: figures
            }
            if let budget = board.budget { budgetView(budget) }
        }
        .animation(.snappy, value: open)
        .animation(.snappy, value: board)
        .alert(ProjectDashboard.capitalized(board.label ?? "Today's number"), isPresented: $logging) {
            TextField(board.unit?.isEmpty == false ? "Number, in \(board.unit!)" : "Number", text: $number)
                .keyboardType(.decimalPad)
            Button("Cancel", role: .cancel) {}
            Button("Save") { if let value = Self.value(number) { log(value) } }
        } message: {
            Text("Today's number.")
        }
    }

    /// A number as typed anywhere: "131,5" where a comma is the decimal, "1,200" where it isn't.
    static func value(_ text: String, locale: Locale = .current) -> Double? {
        let text = text.trimmingCharacters(in: .whitespaces)
        return try? Double(text, format: .number.locale(locale), lenient: true)
    }

    // MARK: Header

    @ViewBuilder private var header: some View {
        if let headline = board.headline(due: due) {
            HStack(alignment: .lastTextBaseline, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(headline.text).font(.system(size: scaled(42), weight: .bold)).tracking(-0.8)
                        .lineLimit(1).minimumScaleFactor(0.5)
                        .foregroundStyle(headline.late ? Theme.danger : Theme.primary)
                        .contentTransition(.numericText())
                    if board.kind == "checklist", let date {
                        Button { Haptics.tap(); date() } label: {
                            HStack(spacing: 5) {
                                Text(due == nil ? "parts done · Add a date" : headline.detail)
                                Image(systemName: "pencil").font(.system(size: scaled(11), weight: .semibold)).foregroundStyle(Theme.tertiary)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityHint("Changes the date")
                    } else {
                        Text(headline.detail)
                    }
                }
                Spacer(minLength: 0)
                if let side {
                    VStack(alignment: .trailing, spacing: 2) {
                        Text(side.text).font(.system(size: scaled(20), weight: .semibold)).foregroundStyle(Theme.primary)
                        Text(side.detail).font(.system(size: scaled(13)))
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            .font(.system(size: scaled(14))).foregroundStyle(Theme.secondary)
        }
    }

    /// The smaller figure across from the large one.
    private var side: (text: String, detail: String)? {
        if board.kind == "checklist", due?.day != nil, let progress = board.progress { return (progress, "parts done") }
        if board.kind == "trend", let goal = board.goal { return (ProjectDashboard.written(goal, unit: board.unit ?? ""), "goal") }
        return nil
    }

    // MARK: Checklist

    private var checklist: some View {
        let parts = board.parts ?? []
        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 4) {
                ForEach(0..<parts.count, id: \.self) { index in
                    Capsule().fill(index < parts.filter(\.isDone).count ? tint : Theme.fill).frame(height: 6)
                }
            }
            .padding(.bottom, 8)
            .accessibilityHidden(true)
            ForEach(board.ordered, id: \.text) { part in
                row(part.text, evidence: part.evidence) {
                    Button {
                        Haptics.step()
                        correct(part.text, part.isDone ? "open" : "done")
                    } label: {
                        Image(systemName: part.isDone ? "checkmark.circle.fill" : "circle")
                            .font(.system(size: scaled(21))).foregroundStyle(part.isDone ? tint : Theme.tertiary)
                            .frame(width: 30, height: scaledHeight(36), alignment: .leading).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(part.isDone ? "Done: \(part.text)" : "Mark \(part.text) done")
                } content: {
                    HStack(spacing: 10) {
                        Text(ProjectDashboard.capitalized(part.text)).font(.system(size: scaled(15), weight: part.isDone ? .regular : .medium))
                            .foregroundStyle(part.isDone ? Theme.secondary : Theme.primary)
                        Spacer(minLength: 0)
                        if let note = part.note ?? (part.state == "you" ? "Needs you" : nil) {
                            Text(note).font(.system(size: scaled(13)))
                                .foregroundStyle(part.state == "you" ? tint : Theme.secondary)
                                .multilineTextAlignment(.trailing)
                        }
                    }
                    .frame(minHeight: scaledHeight(36))
                }
            }
        }
    }

    // MARK: Itinerary

    private var itinerary: some View {
        let legs = board.legs ?? []
        return VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(legs.enumerated()), id: \.offset) { index, leg in
                let booked = leg.state == "booked", last = index == legs.count - 1
                row("\(index)", wrong: leg.text, evidence: leg.evidence) {
                    VStack(spacing: 4) {
                        Image(systemName: leg.symbol).font(.system(size: scaled(14), weight: .semibold))
                            .foregroundStyle(booked ? Color.black.opacity(0.85) : Theme.secondary)
                            .frame(width: 34, height: 34)
                            .background(booked ? tint : .clear, in: Circle())
                            .overlay { if !booked { Circle().strokeBorder(Theme.tertiary, style: .init(lineWidth: 1.5, dash: [4, 3])) } }
                        if !last { Rectangle().fill(Theme.hairline).frame(width: 2).frame(maxHeight: .infinity) }
                    }
                    .accessibilityHidden(true)
                } content: {
                    HStack(alignment: .top, spacing: 8) {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(leg.days).font(.system(size: scaled(13))).foregroundStyle(Theme.secondary)
                            Text(leg.text).font(.system(size: scaled(15), weight: .semibold))
                            if let note = leg.note { Text(note).font(.system(size: scaled(13))).foregroundStyle(Theme.secondary) }
                        }
                        Spacer(minLength: 0)
                        Text(leg.status).font(.system(size: scaled(13), weight: .semibold))
                            .foregroundStyle(booked ? tint : leg.state == "held" ? Theme.primary : Theme.secondary)
                    }
                    .padding(.bottom, last ? 0 : 16)
                }
            }
        }
    }

    // MARK: Figures

    /// The first is the headline, so the rest go here.
    @ViewBuilder private var figures: some View {
        let rest = Array((board.figures ?? []).dropFirst())
        if !rest.isEmpty {
            Divider().overlay(Theme.hairline)
            LazyVGrid(columns: [GridItem(.flexible(), alignment: .topLeading), GridItem(.flexible(), alignment: .topLeading)],
                      alignment: .leading, spacing: 14) {
                ForEach(rest, id: \.label) { figure in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(ProjectDashboard.capitalized(figure.label)).font(.system(size: scaled(13))).foregroundStyle(Theme.secondary)
                        Text(figure.value).font(.system(size: scaled(16), weight: .semibold))
                    }
                    .accessibilityElement(children: .combine)
                    .contextMenu { wrongButton(figure.label) }
                }
            }
        }
        let evidence = (board.figures ?? []).flatMap(\.evidence).reduce(into: [SubjectPage.Brief.Evidence]()) {
            if !$0.contains($1) { $0.append($1) }
        }
        chips(Array(evidence.prefix(4)))
    }

    // MARK: Trend

    private var trend: some View {
        let points = (board.points ?? []).compactMap { point in ProjectDashboard.day(point.date).map { (day: $0, value: point.value) } }
        let values = points.map(\.value) + (board.goal.map { [$0] } ?? [])
        let low = values.min() ?? 0, high = values.max() ?? 1, room = max((high - low) * 0.12, high == low ? 1 : 0)
        return VStack(alignment: .leading, spacing: 14) {
            Chart {
                if let goal = board.goal {
                    RuleMark(y: .value("Goal", goal)).lineStyle(.init(lineWidth: 1, dash: [3, 5])).foregroundStyle(Theme.secondary)
                }
                ForEach(points, id: \.day) { point in
                    LineMark(x: .value("Day", point.day), y: .value("Value", point.value))
                        .lineStyle(.init(lineWidth: 3, lineCap: .round, lineJoin: .round)).foregroundStyle(tint)
                }
                if let last = points.last {
                    PointMark(x: .value("Day", last.day), y: .value("Value", last.value)).symbolSize(90).foregroundStyle(tint)
                }
            }
            .chartYScale(domain: (low - room)...(high + room))
            .chartYAxis(.hidden)
            .chartXAxis(.hidden)
            .frame(height: 130)
            .accessibilityLabel(spoken(points))
            HStack {
                Text(points.first?.day.formatted(.dateTime.month(.abbreviated).day()) ?? "")
                Spacer()
                Text(points.count > 1 ? points.last!.day.formatted(.dateTime.month(.abbreviated).day()) : "")
            }
            .font(.system(size: scaled(12))).foregroundStyle(Theme.secondary).padding(.top, -8)
            .accessibilityHidden(true)
            HStack(spacing: 14) {
                Button {
                    Haptics.tap()
                    number = ""
                    logging = true
                } label: {
                    Label("Log today", systemImage: "plus").font(.system(size: scaled(14), weight: .semibold))
                        .padding(.horizontal, 14).frame(height: scaledHeight(34)).background(Theme.fill, in: Capsule())
                }
                if board.lastIsLogged {
                    Button("Undo last") { Haptics.tap(); log(nil) }
                        .font(.system(size: scaled(14), weight: .medium)).foregroundStyle(Theme.secondary)
                }
            }
            .buttonStyle(.plain)
            if let week = board.week { weekView(week) }
        }
    }

    private func spoken(_ points: [(day: Date, value: Double)]) -> String {
        guard let first = points.first, let last = points.last else { return "" }
        let unit = board.unit ?? ""
        let day = { (date: Date) in date.formatted(.dateTime.month(.wide).day()) }
        return "\(board.label ?? "Value"), from \(ProjectDashboard.written(first.value, unit: unit)) on \(day(first.day)) to \(ProjectDashboard.written(last.value, unit: unit)) on \(day(last.day))"
    }

    private func weekView(_ week: ProjectDashboard.Week) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Divider().overlay(Theme.hairline)
            HStack {
                Text("This week").fontWeight(.semibold)
                Spacer()
                Text(week.words()).foregroundStyle(Theme.secondary)
            }
            .font(.system(size: scaled(14)))
            HStack {
                ForEach(Array(week.days().enumerated()), id: \.offset) { index, day in
                    if index > 0 { Spacer(minLength: 0) }
                    VStack(spacing: 5) {
                        ZStack {
                            switch day.day {
                            case .done:
                                Circle().fill(tint)
                                Image(systemName: "checkmark").font(.system(size: 12, weight: .bold)).foregroundStyle(.black.opacity(0.85))
                            case .planned: Circle().strokeBorder(tint, lineWidth: 2)
                            case .off: Circle().fill(Theme.fill)
                            }
                        }
                        .frame(width: 26, height: 26)
                        Text(day.name).font(.system(size: scaled(12))).foregroundStyle(Theme.secondary)
                    }
                }
            }
            .accessibilityHidden(true)
        }
    }

    // MARK: Pieces

    private func budgetView(_ budget: ProjectDashboard.Budget) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            Divider().overlay(Theme.hairline)
            HStack {
                Text("\(budget.written(budget.amount)) \(budget.label)").fontWeight(.semibold)
                Spacer()
                Text("of \(budget.written(budget.of))").foregroundStyle(budget.amount > budget.of ? Theme.danger : Theme.secondary)
            }
            .font(.system(size: scaled(14)))
            Capsule().fill(Theme.fill).frame(height: 6)
                .overlay(alignment: .leading) {
                    GeometryReader { space in
                        Capsule().fill(budget.amount > budget.of ? Theme.danger : tint).frame(width: space.size.width * budget.share)
                    }
                }
                .accessibilityHidden(true)
        }
    }

    /// A row whose words open what it rests on. Holding it says it's wrong.
    private func row(_ id: String, wrong: String? = nil, evidence: [SubjectPage.Brief.Evidence],
                     @ViewBuilder leading: () -> some View, @ViewBuilder content: () -> some View) -> some View {
        HStack(alignment: .top, spacing: 12) {
            leading()
            VStack(alignment: .leading, spacing: 6) {
                Button { Haptics.tap(); open = open == id ? nil : id } label: { content().contentShape(Rectangle()) }
                    .buttonStyle(.plain)
                    .accessibilityHint("Shows what it's based on")
                if open == id { chips(evidence).padding(.bottom, 10).transition(.opacity) }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .contextMenu { wrongButton(wrong ?? id) }
    }

    private func wrongButton(_ text: String) -> some View {
        Button("This is wrong", systemImage: "exclamationmark.bubble") { correct(text, "wrong") }
    }
}

/// What's still open: yours with a ring to tap when it's done, then what's with someone else, dashed.
struct StillOpenCard<Chips: View>: View {
    let actions: [SubjectPage.Brief.Item]
    let tint: Color
    let correct: (_ text: String, _ how: String) -> Void
    @ViewBuilder let chips: ([SubjectPage.Brief.Evidence]) -> Chips
    @State private var open: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionLabel(text: "Still open", tint: tint, symbol: "checklist", help: Help.actions)
            ProjectPanel(spacing: 14) {
                ForEach(["you", "them", "bot"], id: \.self) { who in
                    ForEach(actions.filter { ($0.who ?? "you") == who }, id: \.self) { row($0, who) }
                }
            }
        }
        .animation(.snappy, value: open)
    }

    private func row(_ item: SubjectPage.Brief.Item, _ who: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Button { Haptics.step(); correct(item.text, "done") } label: {
                Circle().strokeBorder(who == "you" ? tint : Theme.tertiary, style: .init(lineWidth: 2, dash: who == "you" ? [] : [4, 3]))
                    .frame(width: 21, height: 21)
                    .frame(width: 30, height: 30, alignment: .topLeading).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Mark done: \(item.text)")
            VStack(alignment: .leading, spacing: 6) {
                Button { Haptics.tap(); open = open == item.text ? nil : item.text } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.text).font(.system(size: scaled(15))).fixedSize(horizontal: false, vertical: true)
                        if let detail = detail(item, who) {
                            Text(detail).font(.system(size: scaled(13))).foregroundStyle(Theme.secondary)
                        }
                    }
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint("Shows what it's based on")
                if open == item.text { chips(item.evidence).transition(.opacity) }
            }
        }
        .contextMenu {
            Button("Done", systemImage: "checkmark.circle") { correct(item.text, "done") }
            Button("This is wrong", systemImage: "exclamationmark.bubble") { correct(item.text, "wrong") }
        }
    }

    /// Whose it is when it isn't yours, what it waits on, and what it came from.
    private func detail(_ item: SubjectPage.Brief.Item, _ who: String) -> String? {
        let whose = who == "them" ? "Waiting on them" : who == "bot" ? "With a bot" : nil
        let from = item.evidence.first.map { evidence in
            let kind = switch evidence.kind {
            case "mail": "Mail"
            case "talk": "Chat"
            case "record": "Record"
            case "you": "You said"
            case "note": "Found"
            default: "Card"
            }
            return "\(kind), \(Date(timeIntervalSince1970: evidence.at).formatted(.dateTime.month(.abbreviated).day()))"
        }
        let event = item.waits_on.map { "Waits on: \($0)" }
        let parts = [whose, event, from].compactMap(\.self)
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}
