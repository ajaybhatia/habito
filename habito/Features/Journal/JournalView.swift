import SwiftData
import SwiftUI

struct JournalView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.appEnvironment) private var appEnvironment
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @Query(
        filter: #Predicate<JournalTag> { $0.deletedAt == nil },
        sort: \JournalTag.name,
        order: .forward
    )
    private var allTags: [JournalTag]

    @State private var today = DayKey.dayKey(for: Date(), calendar: DayKey.isoCalendar())
    @State private var selectedDay = DayKey.dayKey(for: Date(), calendar: DayKey.isoCalendar())
    @State private var mode: EditorMode = .edit
    @State private var draftBody = ""
    @State private var draftTagIDs: [UUID] = []
    @State private var draftMood: Int?
    @State private var savedBody = ""
    @State private var savedTagIDs: [UUID] = []
    @State private var savedMood: Int?
    @State private var activeSheet: JournalSheet?
    @State private var pendingDay: DayKey?
    @State private var statusMessage: String?
    @State private var errorMessage: String?

    init() {}

    private var calendar: Calendar { DayKey.isoCalendar() }

    private var deviceID: String {
        DeviceIdentifier.loadOrCreate(defaults: AppGroup.userDefaults(for: appEnvironment.appGroupID))
    }

    private var bodyService: BodyService {
        BodyService(context: modelContext, deviceID: deviceID, calendarProvider: { calendar })
    }

    private var journalService: JournalService {
        JournalService(
            context: modelContext,
            bodyService: bodyService,
            deviceID: deviceID,
            calendarProvider: { calendar }
        )
    }

    private var canGoToNextDay: Bool {
        selectedDay < today
    }

    private var selectedTags: [JournalTag] {
        let tagByID = Dictionary(uniqueKeysWithValues: allTags.map { ($0.id, $0) })
        return draftTagIDs.compactMap { tagByID[$0] }
    }

    private var isValidBody: Bool {
        JournalValidator.isValidBody(draftBody)
    }

    private var hasUnsavedChanges: Bool {
        draftBody != savedBody || draftTagIDs != savedTagIDs || draftMood != savedMood
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: HabitoSpacing.lg) {
                dateNavigationBar
                modePicker
                editorCard
                moodCard
                tagsCard
                saveRow
            }
            .padding(HabitoSpacing.lg)
        }
        .background(Color(.habitoBackground))
        .navigationTitle("Journal")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    activeSheet = .search
                } label: {
                    Image(systemName: "magnifyingglass")
                        .frame(minWidth: HabitoMetrics.minTapTarget, minHeight: HabitoMetrics.minTapTarget)
                }
                .accessibilityLabel("Search journal")
                .accessibilityIdentifier("journal.searchButton")
            }
        }
        .onAppear(perform: loadSelectedDay)
        .onChange(of: selectedDay) { _, _ in
            loadSelectedDay()
        }
        .onChange(of: hasUnsavedChanges) { _, isDirty in
            if isDirty {
                statusMessage = nil
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                refreshToday()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in
            refreshToday()
        }
        .sheet(item: $activeSheet) { sheet in
            switch sheet {
            case .calendar:
                JournalCalendarSheet(
                    selectedDay: selectedDay,
                    today: today,
                    calendar: calendar,
                    loadEntryDays: { year, month in
                        (try? journalService.entryDayKeys(year: year, month: month)) ?? []
                    },
                    onSelect: { day in
                        requestDayChange(to: day)
                    }
                )
            case .tags:
                JournalTagsSheet(
                    allTags: allTags,
                    selectedTagIDs: $draftTagIDs,
                    onCreateTag: { name in
                        try journalService.createOrFetchTag(name: name)
                    },
                    onDeleteTag: { id in
                        try journalService.deleteTag(id: id)
                        savedTagIDs.removeAll { $0 == id }
                    }
                )
            case .search:
                JournalSearchSheet(
                    allTags: allTags,
                    today: today,
                    calendar: calendar,
                    search: { query, tagID in
                        (try? journalService.searchEntries(query: query, tagID: tagID)) ?? []
                    },
                    onSelectDay: { day in
                        requestDayChange(to: day)
                    }
                )
            }
        }
        .alert(
            "Discard Unsaved Changes?",
            isPresented: Binding(
                get: { pendingDay != nil },
                set: { if !$0 { pendingDay = nil } }
            )
        ) {
            Button("Discard", role: .destructive) {
                guard let target = pendingDay else { return }
                pendingDay = nil
                selectedDay = target
            }
            Button("Cancel", role: .cancel) {
                pendingDay = nil
            }
        } message: {
            if let pendingDay {
                Text(
                    "Your unsaved changes for \(BodyFormatting.dateLabel(for: selectedDay, today: today, calendar: calendar)) will be lost if you switch to \(BodyFormatting.dateLabel(for: pendingDay, today: today, calendar: calendar))."
                )
            }
        }
        .alert(
            "Journal Error",
            isPresented: Binding(
                get: { errorMessage != nil },
                set: { if !$0 { errorMessage = nil } }
            )
        ) {
            Button("OK", role: .cancel) { errorMessage = nil }
        } message: {
            Text(errorMessage ?? "")
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("journal.view")
    }

    private var dateNavigationBar: some View {
        HStack(spacing: HabitoSpacing.sm) {
            Button {
                requestDayChange(to: selectedDay.addingDays(-1, calendar: calendar))
            } label: {
                Image(systemName: "chevron.left")
                    .font(.body.weight(.semibold))
                    .frame(width: HabitoMetrics.minTapTarget, height: HabitoMetrics.minTapTarget)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Previous day")
            .accessibilityIdentifier("journal.date.prev")

            Spacer()

            Button {
                activeSheet = .calendar
            } label: {
                HStack(spacing: HabitoSpacing.xs) {
                    Image(systemName: "calendar")
                        .foregroundStyle(Color.accentColor)
                    Text(BodyFormatting.dateLabel(for: selectedDay, today: today, calendar: calendar))
                        .font(.headline)
                        .foregroundStyle(Color(.habitoTextPrimary))
                }
                .padding(.horizontal, HabitoSpacing.md)
                .frame(minHeight: HabitoMetrics.minTapTarget)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Choose date, currently \(selectedDay.date(calendar: calendar).formatted(date: .long, time: .omitted))")
            .accessibilityIdentifier("journal.date.calendarButton")

            Spacer()

            Button {
                guard canGoToNextDay else { return }
                requestDayChange(to: selectedDay.addingDays(1, calendar: calendar))
            } label: {
                Image(systemName: "chevron.right")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(canGoToNextDay ? Color.accentColor : Color(.habitoTextSecondary).opacity(0.4))
                    .frame(width: HabitoMetrics.minTapTarget, height: HabitoMetrics.minTapTarget)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .disabled(!canGoToNextDay)
            .accessibilityLabel("Next day")
            .accessibilityIdentifier("journal.date.next")
        }
        .padding(.horizontal, HabitoSpacing.xs)
        .habitoSurface()
    }

    private var modePicker: some View {
        Picker("Mode", selection: $mode) {
            ForEach(EditorMode.allCases) { item in
                Text(item.title).tag(item)
            }
        }
        .pickerStyle(.segmented)
        .accessibilityIdentifier("journal.mode.picker")
    }

    private var editorCard: some View {
        VStack(alignment: .leading, spacing: HabitoSpacing.sm) {
            switch mode {
            case .edit:
                ZStack(alignment: .topLeading) {
                    if draftBody.isEmpty {
                        Text("Write your thoughts in Markdown…")
                            .font(.body)
                            .foregroundStyle(Color(.habitoTextSecondary).opacity(0.6))
                            .padding(.top, 8)
                            .padding(.leading, 5)
                            .allowsHitTesting(false)
                    }

                    TextEditor(text: $draftBody)
                        .font(.body)
                        .scrollContentBackground(.hidden)
                        .frame(minHeight: 220)
                        .privacySensitive()
                        .accessibilityIdentifier("journal.editor.text")
                }

                HStack {
                    Text("Markdown supported")
                        .font(.caption)
                        .foregroundStyle(Color(.habitoTextSecondary))
                    Spacer()
                    Text("\(draftBody.count) / \(JournalValidator.bodyMaxLength)")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(
                            isValidBody
                                ? Color(.habitoTextSecondary)
                                : .red
                        )
                }

            case .preview:
                JournalMarkdownPreview(markdown: draftBody)
                    .frame(minHeight: 220, alignment: .topLeading)
            }
        }
        .padding(HabitoSpacing.lg)
        .frame(maxWidth: .infinity, alignment: .leading)
        .habitoSurface()
    }

    private var moodCard: some View {
        VStack(alignment: .leading, spacing: HabitoSpacing.sm) {
            HStack {
                Text("Mood")
                    .font(.headline)
                    .foregroundStyle(Color(.habitoTextPrimary))
                Spacer()
                if draftMood != nil {
                    Button("Clear") {
                        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.15)) {
                            draftMood = nil
                        }
                    }
                    .font(.subheadline)
                    .frame(minHeight: HabitoMetrics.minTapTarget)
                }
            }

            HStack(spacing: HabitoSpacing.xs) {
                ForEach(1...5, id: \.self) { value in
                    let isSelected = draftMood == value
                    Button {
                        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.15)) {
                            draftMood = (draftMood == value) ? nil : value
                        }
                    } label: {
                        VStack(spacing: HabitoSpacing.xs) {
                            Image(systemName: BodyFormatting.moodSymbol(for: value))
                                .font(.title3)
                            Text(BodyFormatting.moodLabel(for: value))
                                .font(.caption2)
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                        }
                        .foregroundStyle(isSelected ? Color.white : Color(.habitoTextPrimary))
                        .frame(maxWidth: .infinity)
                        .frame(minHeight: HabitoMetrics.minTapTarget + 8)
                        .background(
                            isSelected ? Color.accentColor : Color(.habitoBackground),
                            in: .rect(cornerRadius: HabitoRadius.sm)
                        )
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(BodyFormatting.moodLabel(for: value)), \(value) of 5")
                    .accessibilityAddTraits(isSelected ? [.isSelected] : [])
                }
            }
        }
        .padding(HabitoSpacing.lg)
        .frame(maxWidth: .infinity, alignment: .leading)
        .habitoSurface()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("journal.mood.picker")
    }

    private var tagsCard: some View {
        VStack(alignment: .leading, spacing: HabitoSpacing.sm) {
            HStack {
                Text("Tags")
                    .font(.headline)
                    .foregroundStyle(Color(.habitoTextPrimary))
                Spacer()
                Button {
                    activeSheet = .tags
                } label: {
                    Label("Add Tag", systemImage: "plus")
                        .font(.subheadline.weight(.medium))
                        .frame(minHeight: HabitoMetrics.minTapTarget)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("journal.tags.addButton")
            }

            if selectedTags.isEmpty {
                Text("No tags attached to this entry.")
                    .font(.subheadline)
                    .foregroundStyle(Color(.habitoTextSecondary))
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: HabitoSpacing.sm) {
                        ForEach(selectedTags) { tag in
                            Button {
                                draftTagIDs.removeAll { $0 == tag.id }
                            } label: {
                                HStack(spacing: HabitoSpacing.xs) {
                                    Text(verbatim: tag.name)
                                        .font(.caption.weight(.medium))
                                    Image(systemName: "xmark")
                                        .font(.caption2.weight(.semibold))
                                }
                                .foregroundStyle(Color.accentColor)
                                .padding(.horizontal, HabitoSpacing.md)
                                .frame(minHeight: HabitoMetrics.minTapTarget)
                                .background(
                                    Color.accentColor.opacity(SemanticPalette.badgeFillOpacity),
                                    in: .capsule
                                )
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Remove tag \(tag.name)")
                        }
                    }
                }
            }
        }
        .padding(HabitoSpacing.lg)
        .frame(maxWidth: .infinity, alignment: .leading)
        .habitoSurface()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("journal.tags.bar")
    }

    private var saveRow: some View {
        VStack(spacing: HabitoSpacing.xs) {
            Button(action: saveEntry) {
                Text(hasUnsavedChanges ? "Save Entry" : "Saved")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .frame(minHeight: HabitoMetrics.minTapTarget)
            }
            .buttonStyle(.borderedProminent)
            .disabled(!isValidBody)
            .accessibilityIdentifier("journal.saveButton")

            if let statusMessage {
                Text(statusMessage)
                    .font(.caption)
                    .foregroundStyle(Color(.habitoTextSecondary))
            }
        }
    }

    private func requestDayChange(to day: DayKey) {
        let target = min(day, today)
        guard target != selectedDay else { return }
        if hasUnsavedChanges {
            pendingDay = target
        } else {
            selectedDay = target
        }
    }

    private func loadSelectedDay() {
        let entry = try? journalService.entry(on: selectedDay)
        let moodMetric = try? bodyService.metric(kind: .mood, on: selectedDay)

        draftBody = entry?.bodyMarkdown ?? ""
        draftTagIDs = entry?.tagIDs ?? []
        if let value = moodMetric?.value, value.isFinite {
            let rounded = Int(value.rounded())
            draftMood = (1...5).contains(rounded) ? rounded : nil
        } else {
            draftMood = nil
        }
        savedBody = draftBody
        savedTagIDs = draftTagIDs
        savedMood = draftMood
        statusMessage = nil
    }

    private func saveEntry() {
        do {
            try journalService.saveEntry(
                dayKey: selectedDay,
                bodyMarkdown: draftBody,
                tagIDs: draftTagIDs,
                mood: draftMood,
                clearMoodIfNil: draftMood == nil
            )
            savedBody = draftBody
            savedTagIDs = draftTagIDs
            savedMood = draftMood
            statusMessage = "Entry saved."
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func refreshToday() {
        let latest = DayKey.dayKey(for: Date(), calendar: calendar)
        if latest != today {
            let wasViewingToday = selectedDay == today
            today = latest
            if wasViewingToday || selectedDay > today {
                requestDayChange(to: latest)
            }
        }
    }
}

private enum EditorMode: String, CaseIterable, Identifiable {
    case edit
    case preview

    var id: String { rawValue }

    var title: String {
        switch self {
        case .edit: "Edit"
        case .preview: "Preview"
        }
    }
}

private enum JournalSheet: String, Identifiable {
    case calendar
    case tags
    case search

    var id: String { rawValue }
}
