import EventKit
import SwiftUI

/// Calendar dropdown for the clock pill: month grid + the selected day's events (EventKit).
final class CalendarModel: ObservableObject {
    @Published var month = Calendar.current.dateInterval(of: .month, for: Date())!.start
    @Published var selected = Calendar.current.startOfDay(for: Date())
    @Published var events: [EKEvent] = []
    @Published var access: Bool? = nil
    private let store = EKEventStore()

    func load() {
        if access == true { fetch(); return }
        store.requestFullAccessToEvents { ok, _ in
            DispatchQueue.main.async { self.access = ok; if ok { self.fetch() } }
        }
    }

    func select(_ d: Date) { selected = d; fetch() }
    func shift(_ months: Int) { month = Calendar.current.date(byAdding: .month, value: months, to: month)! }
    func today() { month = Calendar.current.dateInterval(of: .month, for: Date())!.start; select(Calendar.current.startOfDay(for: Date())) }

    private func fetch() {
        let end = Calendar.current.date(byAdding: .day, value: 1, to: selected)!
        let pred = store.predicateForEvents(withStart: selected, end: end, calendars: nil)
        events = store.events(matching: pred).sorted { $0.startDate < $1.startDate }
    }

    /// 6 weeks starting on the Sunday/Monday before the 1st (follows the system first weekday).
    var days: [Date] {
        let cal = Calendar.current
        let wd = cal.component(.weekday, from: month)
        let lead = (wd - cal.firstWeekday + 7) % 7
        let start = cal.date(byAdding: .day, value: -lead, to: month)!
        return (0..<42).map { cal.date(byAdding: .day, value: $0, to: start)! }
    }
}

struct CalendarDropView: View {
    @ObservedObject var model: CalendarModel
    private let cal = Calendar.current

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(model.month, format: .dateTime.month(.wide).year())
                    .font(Lumen.font(17, bold: true)).foregroundStyle(Lumen.text)
                Spacer()
                navButton("chevron.left") { model.shift(-1) }
                Text("TODAY").font(Lumen.hud(11)).foregroundStyle(Lumen.gold)
                    .padding(.horizontal, 8).frame(height: 24)
                    .background(PixelBox(fill: Lumen.panelLight))
                    .onTapGesture { model.today() }
                navButton("chevron.right") { model.shift(1) }
            }
            let symbols = Array(cal.veryShortWeekdaySymbols[(cal.firstWeekday - 1)...] + cal.veryShortWeekdaySymbols[..<(cal.firstWeekday - 1)])
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 2), count: 7), spacing: 4) {
                ForEach(Array(symbols.enumerated()), id: \.offset) { _, s in
                    Text(s.uppercased()).font(Lumen.hud(11)).foregroundStyle(Lumen.textDim.opacity(0.7))
                }
                ForEach(model.days, id: \.self) { d in dayCell(d) }
            }
            Rectangle().fill(Lumen.lavender.opacity(0.25)).frame(height: 2)
            Text(model.selected, format: .dateTime.weekday(.wide).day().month(.wide))
                .font(Lumen.font(13, bold: true)).foregroundStyle(Mocha.subtext)
            if model.access == false {
                Text("Allow Calendar access in System Settings → Privacy & Security → Calendars to see events.")
                    .font(Lumen.font(12)).foregroundStyle(Mocha.peach)
            } else if model.events.isEmpty {
                Text("No events").font(Lumen.font(13)).foregroundStyle(Mocha.overlay0)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(model.events, id: \.eventIdentifier) { e in eventRow(e) }
                    }
                }.frame(maxHeight: 150)
            }
        }
        .padding(14)
        .onAppear { model.load() }
    }

    private func dayCell(_ d: Date) -> some View {
        let inMonth = cal.isDate(d, equalTo: model.month, toGranularity: .month)
        let isToday = cal.isDateInToday(d)
        let isSel = cal.isDate(d, inSameDayAs: model.selected)
        return Text("\(cal.component(.day, from: d))")
            .font(Lumen.hud(12))
            .foregroundStyle(isToday ? Lumen.ink : inMonth ? Lumen.text : Mocha.overlay0)
            .frame(width: 30, height: 26)
            .background(
                ZStack {
                    if isToday { PixelBox(fill: Lumen.gold, shine: Lumen.goldShine, shade: Lumen.goldShade) }
                    else if isSel { PixelBox(fill: Lumen.violet, shine: Lumen.lavender, shade: Color(hex: 0x4a36a0)) }
                }
            )
            .contentShape(Rectangle())
            .onTapGesture { model.select(d) }
    }

    private func eventRow(_ e: EKEvent) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Rectangle().fill(Color(nsColor: e.calendar.color)).frame(width: 3, height: 30)
            VStack(alignment: .leading, spacing: 1) {
                Text(e.title ?? "").font(Lumen.font(13, bold: true)).foregroundStyle(Mocha.text).lineLimit(1)
                Text(e.isAllDay ? "All day" : "\(e.startDate.formatted(date: .omitted, time: .shortened)) – \(e.endDate.formatted(date: .omitted, time: .shortened))")
                    .font(Lumen.font(12)).foregroundStyle(Mocha.subtext)
            }
        }
    }

    private func navButton(_ sym: String, _ f: @escaping () -> Void) -> some View {
        Image(systemName: sym).font(Lumen.font(12, bold: true)).foregroundStyle(Mocha.text)
            .frame(width: 24, height: 24)
            .background(PixelBox(fill: Lumen.panelLight))
            .contentShape(Rectangle()).onTapGesture(perform: f)
    }
}
