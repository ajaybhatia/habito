import AppIntents
import Foundation
import SwiftUI
import WidgetKit

struct TodayWidgetEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetSnapshot
}

struct TodayTimelineProvider: TimelineProvider {
    func placeholder(in _: Context) -> TodayWidgetEntry {
        TodayWidgetEntry(date: Date(), snapshot: .placeholder())
    }

    func getSnapshot(in context: Context, completion: @escaping (TodayWidgetEntry) -> Void) {
        let now = Date()
        if context.isPreview {
            completion(TodayWidgetEntry(date: now, snapshot: .placeholder(now: now)))
            return
        }
        Task { @MainActor in
            let appGroupID = AppEnvironment.fromBundle().appGroupID
            let snapshot = WidgetSnapshotBuilder.loadFromStore(appGroupID: appGroupID, date: now)
            completion(TodayWidgetEntry(date: now, snapshot: snapshot))
        }
    }

    func getTimeline(in _: Context, completion: @escaping (Timeline<TodayWidgetEntry>) -> Void) {
        let now = Date()
        Task { @MainActor in
            let appGroupID = AppEnvironment.fromBundle().appGroupID
            let snapshot = WidgetSnapshotBuilder.loadFromStore(appGroupID: appGroupID, date: now)
            let nextRollover = WidgetSnapshotBuilder.midnightRolloverDate(from: now)
            let entry = TodayWidgetEntry(date: now, snapshot: snapshot)
            completion(Timeline(entries: [entry], policy: .after(nextRollover)))
        }
    }
}

struct TodayHabitsWidget: Widget {
    static let kind = "com.ajaybhatia.habito.today-widget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: Self.kind, provider: TodayTimelineProvider()) { entry in
            TodayHabitsWidgetView(snapshot: entry.snapshot)
                .containerBackground(.fill.tertiary, for: .widget)
                .widgetURL(WidgetSnapshot.todayDeepLinkURL)
        }
        .configurationDisplayName("Today")
        .description("Track today's habit progress and check in binary habits.")
        .supportedFamilies([
            .systemSmall,
            .systemMedium,
            .accessoryCircular,
            .accessoryRectangular,
            .accessoryInline,
        ])
    }
}

struct TodayHabitsWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let snapshot: WidgetSnapshot

    var body: some View {
        switch family {
        case .systemSmall:
            smallView
        case .systemMedium:
            mediumView
        case .accessoryCircular:
            accessoryCircularView
        case .accessoryRectangular:
            accessoryRectangularView
        case .accessoryInline:
            accessoryInlineView
        default:
            smallView
        }
    }

    private var smallView: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(snapshot.date, format: .dateTime.weekday(.abbreviated).day().month(.abbreviated))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer(minLength: 0)
            }

            Spacer(minLength: 0)

            HStack(spacing: 12) {
                ProgressRingView(fraction: snapshot.completionFraction, lineWidth: 8)
                    .frame(width: 56, height: 56)
                    .overlay {
                        Text("\(snapshot.completedCount)/\(snapshot.totalDue)")
                            .font(.caption.weight(.semibold).monospacedDigit())
                    }

                VStack(alignment: .leading, spacing: 2) {
                    Text(snapshot.remainingText)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(2)
                    Text("Today")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    private var mediumView: some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 8) {
                Text(snapshot.date, format: .dateTime.weekday(.abbreviated).day().month(.abbreviated))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)

                ProgressRingView(fraction: snapshot.completionFraction, lineWidth: 8)
                    .frame(width: 58, height: 58)
                    .overlay {
                        Text("\(snapshot.completedCount)/\(snapshot.totalDue)")
                            .font(.caption.weight(.semibold).monospacedDigit())
                    }

                Text(snapshot.remainingText)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .frame(maxWidth: 108, alignment: .leading)

            Divider()

            VStack(alignment: .leading, spacing: 6) {
                if snapshot.items.isEmpty {
                    Text("Nothing due today")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(snapshot.items.prefix(WidgetSnapshotBuilder.maxMediumWidgetItems)) { item in
                        widgetItemRow(item)
                    }
                    if snapshot.items.count > WidgetSnapshotBuilder.maxMediumWidgetItems {
                        Text("+\(snapshot.items.count - WidgetSnapshotBuilder.maxMediumWidgetItems) more")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }

    @ViewBuilder
    private func widgetItemRow(_ item: WidgetHabitItem) -> some View {
        if item.canToggleInWidget {
            Button(intent: ToggleBinaryHabitWidgetIntent(habitID: item.id.uuidString)) {
                itemRowContent(item)
            }
            .buttonStyle(.plain)
        } else {
            Link(destination: WidgetSnapshot.todayDeepLinkURL) {
                itemRowContent(item)
            }
        }
    }

    private func itemRowContent(_ item: WidgetHabitItem) -> some View {
        HStack(spacing: 8) {
            Image(systemName: item.isCompleted ? "checkmark.circle.fill" : "circle")
                .foregroundStyle(item.isCompleted ? Color.accentColor : Color.secondary)
                .font(.subheadline)

            Text(item.displayTitle)
                .font(.caption.weight(.medium))
                .foregroundStyle(item.isCompleted ? .secondary : .primary)
                .strikethrough(item.isCompleted)
                .lineLimit(1)

            Spacer(minLength: 0)

            if let detail = item.detailText {
                Text(detail)
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
    }

    private var accessoryCircularView: some View {
        Gauge(value: snapshot.completionFraction) {
            Text("Done")
        } currentValueLabel: {
            Text("\(snapshot.completedCount)")
                .monospacedDigit()
        }
        .gaugeStyle(.accessoryCircularCapacity)
    }

    private var accessoryRectangularView: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(snapshot.date, format: .dateTime.weekday(.abbreviated).day().month(.abbreviated))
                .font(.caption2)
                .foregroundStyle(.secondary)
            Text(snapshot.progressLabel)
                .font(.headline.monospacedDigit())
            Text(snapshot.remainingText)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var accessoryInlineView: some View {
        Text(snapshot.remainingText)
    }
}

private struct ProgressRingView: View {
    let fraction: Double
    let lineWidth: CGFloat

    var body: some View {
        ZStack {
            Circle()
                .stroke(.secondary.opacity(0.25), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: min(1, max(0, fraction)))
                .stroke(
                    Color.accentColor,
                    style: StrokeStyle(lineWidth: lineWidth, lineCap: .round)
                )
                .rotationEffect(.degrees(-90))
        }
        .accessibilityHidden(true)
    }
}

struct TodayProgressControlProvider: ControlValueProvider {
    var previewValue: WidgetSnapshot {
        .placeholder()
    }

    func currentValue() async throws -> WidgetSnapshot {
        await MainActor.run {
            let appGroupID = AppEnvironment.fromBundle().appGroupID
            return WidgetSnapshotBuilder.loadFromStore(appGroupID: appGroupID)
        }
    }
}

struct TodayProgressControl: ControlWidget {
    static let kind = "com.ajaybhatia.habito.today-control"

    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: Self.kind, provider: TodayProgressControlProvider()) { snapshot in
            ControlWidgetButton(action: OpenHabitoTodayIntent()) {
                Label {
                    Text(snapshot.totalDue == 0 ? "Today" : "\(snapshot.completedCount)/\(snapshot.totalDue)")
                } icon: {
                    Image(systemName: snapshot.remainingCount == 0 && snapshot.totalDue > 0
                        ? "checkmark.circle.fill"
                        : "circle.dotted")
                }
            }
        }
        .displayName("Today Progress")
        .description("View today's completion and open Habito Today.")
    }
}

@available(iOS 18.0, *)
struct LogWaterControl: ControlWidget {
    static let kind = "com.ajaybhatia.habito.log-water-control"

    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: Self.kind) {
            ControlWidgetButton(action: LogWaterIntent(amountMl: WaterIntentService.defaultAmountMl)) {
                Label("+250 ml", systemImage: "drop.fill")
            }
        }
        .displayName("Log Water")
        .description("Quickly add 250 ml to today's water intake.")
    }
}

@main
struct HabitoWidgetsBundle: WidgetBundle {
    var body: some Widget {
        TodayHabitsWidget()
        TodayProgressControl()
        if #available(iOS 18.0, *) {
            LogWaterControl()
        }
    }
}
