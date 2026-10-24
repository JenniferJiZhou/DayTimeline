import SwiftUI

/// Experimental composition. Production calendar views never instantiate this renderer.
struct AppearanceLabCalendar: View {
    let store: CalendarStore
    let palette: AppearanceLabPalette
    let textures: [String: WatercolorSettings]
    let selectedDate: Date
    let dayCount: Int
    let textured: Bool
    var style: AppearanceLabStyle = .wetPigment
    var printTextures: [String: VintagePrintSettings] = [:]
    @Environment(\.colorScheme) private var colorScheme
    @State private var days: [AppearanceLabDay] = []
    @State private var selectedItem: TimelineDisplayItem?
    private let calendar = Calendar.current
    private let gutter: CGFloat = 48

    private var firstDay: Date {
        dayCount == 7
            ? MondayFirstWeekPolicy.weekStart(containing: selectedDate, calendar: calendar)
            : calendar.startOfDay(for: selectedDate)
    }

    var body: some View {
        GeometryReader { viewport in
            let columnWidth = dayCount == 1
                ? max(viewport.size.width - gutter, 240)
                : max((viewport.size.width - gutter) / 7, 150)
            ScrollViewReader { scroll in
                ScrollView([.horizontal, .vertical]) {
                    LazyVStack(spacing: 0, pinnedViews: [.sectionHeaders]) {
                        Section {
                            TimelineView(.periodic(from: .now, by: 60)) { context in
                                HStack(alignment: .top, spacing: 0) {
                                    timeGutter
                                    ForEach(days) { day in
                                        dayColumn(day, width: columnWidth, now: context.date)
                                    }
                                }
                            }
                        } header: {
                            HStack(spacing: 0) {
                                Text("TIME").font(.caption2).foregroundStyle(.secondary).frame(width: gutter)
                                ForEach(days) { day in
                                    dayHeader(day).frame(width: columnWidth, height: 64)
                                }
                            }
                            .background(.background)
                        }
                    }
                    .frame(width: gutter + columnWidth * CGFloat(dayCount), alignment: .topLeading)
                }
                .task(id: "\(firstDay.timeIntervalSinceReferenceDate)-\(dayCount)") {
                    refreshDays()
                    await Task.yield()
                    scroll.scrollTo(8, anchor: .top)
                }
                .onChange(of: store.contentRevision) { _, _ in refreshDays() }
            }
        }
        .sheet(item: $selectedItem) { item in
            NavigationStack {
                List {
                    Section {
                        Text(item.title).font(.title3)
                        Label(item.category.displayName, systemImage: item.category.symbolName)
                        Text(DateFormatting.timeRange(from: item.startTime, to: item.endTime))
                        Text(item.kind == .actualSession ? "Actual session" : "Planned event")
                        if let location = item.locationName, !location.isEmpty { Text(location) }
                    }
                    Section { Text("Read-only in Appearance Lab.").foregroundStyle(.secondary) }
                }
                .navigationTitle("Calendar Detail")
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { selectedItem = nil } } }
                #if os(macOS)
                .frame(width: 440, height: 360)
                #endif
            }
        }
    }

    private var timeGutter: some View {
        VStack(spacing: 0) {
            ForEach(0..<24, id: \.self) { hour in
                Text(String(format: "%02d:00", hour))
                    .font(AppTypography.number(.caption2)).foregroundStyle(.secondary)
                    .frame(width: gutter, height: TimelineLayout.hourHeight, alignment: .top)
                    .id(hour)
            }
        }
    }

    private func dayHeader(_ day: AppearanceLabDay) -> some View {
        VStack(spacing: 4) {
            Text(day.date.formatted(.dateTime.weekday(.abbreviated).day()))
                .font(AppTypography.text(.subheadline, weight: .semibold))
            if day.allDayTitles.isEmpty {
                Text(day.items.isEmpty ? "No events" : "\(day.items.count) events")
                    .font(.caption2).foregroundStyle(.secondary)
            } else {
                Text(day.allDayTitles.joined(separator: " · "))
                    .font(.caption2).lineLimit(2)
                    .accessibilityLabel("All day: \(day.allDayTitles.joined(separator: ", "))")
            }
        }
        .padding(.horizontal, 6)
    }

    private func dayColumn(_ day: AppearanceLabDay, width: CGFloat, now: Date) -> some View {
        let height = TimelineLayout.totalHeight
        let pastHeight = boundary(for: day.date, now: now)
        let past = palette.surfaces[0]
        let future = palette.surfaces.last ?? past
        return ZStack(alignment: .topLeading) {
            field(future).frame(width: width, height: height)
            if past != future {
                field(past).frame(width: width, height: height)
                    .mask(alignment: .top) {
                        Rectangle().frame(height: pastHeight)
                    }
            }
            ForEach(0..<24, id: \.self) { hour in
                let y = CGFloat(hour) * TimelineLayout.hourHeight
                Rectangle().fill(palette.foreground(on: y < pastHeight ? past : future).opacity(0.16))
                    .frame(height: 0.5).offset(y: y)
            }
            ForEach(day.layout) { placement in
                let column = CGFloat(placement.column)
                let count = CGFloat(placement.columnCount)
                let blockWidth = max((width - 12) / count - 4, 1)
                let surface = placement.y < pastHeight ? past : future
                let alternate = placement.y < pastHeight && placement.y + placement.height > pastHeight ? future : nil
                AppearanceLabEventCard(
                    item: placement.displayItem, palette: palette, background: surface,
                    alternateBackground: alternate, height: max(placement.height - 2, 8),
                    printSettings: style == .vintagePrint && textured
                        ? (printTextures[surface.rawValue] ?? VintagePrintSettings()) : nil
                )
                .frame(width: blockWidth, height: max(placement.height - 2, 8))
                .contentShape(Rectangle())
                .onTapGesture { selectedItem = placement.displayItem }
                .accessibilityAddTraits(.isButton)
                .offset(x: 6 + column * (blockWidth + 4), y: placement.y)
            }
            if calendar.isDate(day.date, inSameDayAs: now) {
                // The mask and indicator use this identical boundary, with zero spacing.
                ContinuousNowIndicator(time: DateFormatting.clockTime24Hour(now, calendar: calendar), digitScale: dayCount == 1 ? 1 : 0.68)
                    .frame(width: width)
                    .offset(y: pastHeight - ContinuousNowIndicator.baseline)
                    .allowsHitTesting(false)
            }
        }
        .frame(width: width, height: height)
        .clipped()
        .overlay(alignment: .trailing) {
            Rectangle().fill(Color.primary.opacity(0.1)).frame(width: 0.5)
        }
    }

    @ViewBuilder private func field(_ background: AppBackgroundChoice) -> some View {
        if style == .vintagePrint {
            let settings = textured ? (printTextures[background.rawValue] ?? VintagePrintSettings())
                                    : VintagePrintSettings(intensity: 0)
            VintagePrintField(background: background, settings: settings, colorScheme: colorScheme)
        } else {
            let settings = textured ? (textures[background.rawValue] ?? WatercolorSettings())
                                    : WatercolorSettings(intensity: 0)
            WatercolorField(background: background, settings: settings, colorScheme: colorScheme)
        }
    }

    private func boundary(for date: Date, now: Date) -> CGFloat {
        let start = calendar.startOfDay(for: date)
        if now < start { return 0 }
        if let end = calendar.date(byAdding: .day, value: 1, to: start), now >= end {
            return TimelineLayout.totalHeight
        }
        return min(max(TimelineLayout.yPosition(for: now, on: date, calendar: calendar), 0), TimelineLayout.totalHeight)
    }

    private func refreshDays() {
        days = (0..<dayCount).compactMap { offset in
            guard let day = calendar.date(byAdding: .day, value: offset, to: firstDay) else { return nil }
            let occurrences = store.scheduledEventOccurrencesForNormalTimeline(on: day, calendar: calendar)
            var items = occurrences.filter { !$0.event.isAllDay }.map { occurrence in
                TimelineDisplayItem(id: occurrence.id, sourceID: occurrence.event.id, kind: .scheduledEvent,
                                    title: occurrence.event.title, category: occurrence.event.category,
                                    startTime: occurrence.occurrenceStartTime, endTime: occurrence.occurrenceEndTime,
                                    locationName: occurrence.event.locationName)
            }
            items += store.actualSessions(on: day, calendar: calendar).map { session in
                TimelineDisplayItem(id: "actual-\(session.id)", sourceID: session.id, kind: .actualSession,
                                    title: session.title, category: session.category, startTime: session.startTime,
                                    endTime: session.endTime, locationName: session.locationName)
            }
            return AppearanceLabDay(date: day, items: items,
                                    allDayTitles: occurrences.filter { $0.event.isAllDay }.map { $0.event.title },
                                    layout: TimelineOverlapLayout.layoutItems(for: items, on: day, calendar: calendar))
        }
    }
}

private struct AppearanceLabDay: Identifiable {
    var date: Date
    var items: [TimelineDisplayItem]
    var allDayTitles: [String]
    var layout: [TimelineLayoutItem]
    var id: Date { date }
}

private struct AppearanceLabEventCard: View {
    let item: TimelineDisplayItem
    let palette: AppearanceLabPalette
    let background: AppBackgroundChoice
    let alternateBackground: AppBackgroundChoice?
    let height: CGFloat
    var printSettings: VintagePrintSettings? = nil
    @Environment(\.colorScheme) private var colorScheme

    private var category: AppearanceLabCategory? { palette.categories.first { $0.id == item.category.id } }
    private var colorName: String { category?.colorName ?? item.category.colorName }
    private var parentColorName: String {
        if let parentID = category?.parentID,
           let parent = palette.categories.first(where: { $0.id == parentID }) { return parent.colorName }
        return item.category.parentColorName ?? colorName
    }
    private var surface: SessionBlockSurface {
        let rgb = CategoryColor.rgb(for: colorName, theme: .resolved(rawValue: palette.categoryTheme),
                                    background: background, systemColorScheme: colorScheme)
        let state: SessionSurfaceState = item.kind == .actualSession ? .actual : .planned
        let foreground: RGBColor?
        if let alternateBackground, let rgb {
            // A card crossing Now needs contrast on both canvases, not one side's accent.
            let tone = TimelineBlockPresentationPolicy.foregroundTone(
                categoryRGB: rgb,
                opacity: TimelineBlockPresentationPolicy.backgroundOpacity(state: state, background: background),
                canvasRGBs: [background, alternateBackground].compactMap(\.rgb)
            )
            foreground = RGBColor(hex: tone == .dark ? "#000000" : "#FFFFFF")
        } else {
            foreground = CalendarBackgroundPolicy.foregroundRGB(
                for: background, selectedBackground: .resolved(rawValue: palette.background),
                temporalBackground: .resolved(rawValue: palette.temporalBackground)
            )
        }
        return SessionBlockSurface(
            categoryColor: palette.categoryColor(colorName, on: background, scheme: colorScheme),
            categoryRGB: rgb,
            state: state,
            style: .resolved(rawValue: palette.sessionStyle), background: background,
            alternateBackground: alternateBackground,
            foregroundRGBOverride: foreground,
            stableIdentifier: item.id,
            height: height, cornerRadius: 8
        )
    }

    var body: some View {
        HStack(spacing: 7) {
            Rectangle().fill(palette.categoryColor(parentColorName, on: background, scheme: colorScheme))
                .frame(width: 7)
            if height >= 24 {
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.title).font(AppTypography.text(.caption, weight: .semibold))
                        .lineLimit(height < 56 ? 1 : 2)
                    if height >= 56 {
                        Text(category.map { CategoryNameFormatting.displayName($0.name) } ?? item.category.displayName).font(AppTypography.text(.caption2)).lineLimit(1)
                        Text(DateFormatting.timeRange(from: item.startTime, to: item.endTime))
                            .font(AppTypography.number(.caption2)).lineLimit(1)
                    }
                }
            }
            Spacer(minLength: 3)
        }
        .foregroundStyle(surface.foregroundColor)
        .background {
            surface.overlay {
                if let printSettings {
                    VintagePrintInkOverlay(
                        baseRGB: CategoryColor.rgb(for: colorName, theme: .resolved(rawValue: palette.categoryTheme),
                                                   background: background, systemColorScheme: colorScheme)
                            ?? background.rgb ?? RGBColor(red: 0.5, green: 0.5, blue: 0.5),
                        settings: printSettings
                    )
                    .opacity(0.55)
                }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .overlay {
            if item.kind == .scheduledEvent {
                ScheduledSessionOutlineShape(leadingInset: 7, cornerRadius: 8)
                    .stroke(palette.categoryColor(colorName, on: background, scheme: colorScheme).opacity(0.9),
                            style: StrokeStyle(lineWidth: 1, dash: [5, 3]))
            }
        }
        .accessibilityElement(children: .combine)
    }
}
