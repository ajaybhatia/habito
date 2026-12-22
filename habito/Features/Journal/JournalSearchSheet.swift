import SwiftUI

struct JournalSearchSheet: View {
    let allTags: [JournalTag]
    let today: DayKey
    let calendar: Calendar
    let search: (_ query: String, _ tagID: UUID?) -> [JournalSearchMatch]
    let onSelectDay: (DayKey) -> Void

    @Environment(\.dismiss) private var dismiss

    @State private var query = ""
    @State private var selectedTagID: UUID?
    @State private var results: [JournalSearchMatch] = []

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                VStack(spacing: HabitoSpacing.sm) {
                    HStack(spacing: HabitoSpacing.sm) {
                        Image(systemName: "magnifyingglass")
                            .foregroundStyle(Color(.habitoTextSecondary))
                        TextField("Search entries or tags", text: $query)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .submitLabel(.search)
                            .privacySensitive()
                            .accessibilityIdentifier("journal.search.field")
                        if !query.isEmpty {
                            Button {
                                query = ""
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .foregroundStyle(Color(.habitoTextSecondary))
                                    .frame(width: HabitoMetrics.minTapTarget, height: HabitoMetrics.minTapTarget)
                                    .contentShape(.rect)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Clear search")
                        }
                    }
                    .padding(.horizontal, HabitoSpacing.md)
                    .frame(minHeight: HabitoMetrics.minTapTarget)
                    .background(Color(.habitoSurface), in: .rect(cornerRadius: HabitoRadius.md))

                    if !allTags.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: HabitoSpacing.sm) {
                                tagFilterChip(title: "All", isSelected: selectedTagID == nil) {
                                    selectedTagID = nil
                                }
                                ForEach(allTags) { tag in
                                    tagFilterChip(title: tag.name, isSelected: selectedTagID == tag.id) {
                                        selectedTagID = (selectedTagID == tag.id) ? nil : tag.id
                                    }
                                }
                            }
                            .padding(.vertical, HabitoSpacing.xs)
                        }
                    }
                }
                .padding(.horizontal, HabitoSpacing.lg)
                .padding(.vertical, HabitoSpacing.sm)

                Divider()

                Group {
                    if results.isEmpty {
                        HabitoEmptyState(
                            title: "No Matching Entries",
                            systemImage: "magnifyingglass",
                            description: "Try a different keyword or clear the tag filter."
                        )
                    } else {
                        List(results) { match in
                            Button {
                                onSelectDay(match.dayKey)
                                dismiss()
                            } label: {
                                VStack(alignment: .leading, spacing: HabitoSpacing.xs) {
                                    Text(BodyFormatting.dateLabel(for: match.dayKey, today: today, calendar: calendar))
                                        .font(.headline)
                                        .foregroundStyle(Color(.habitoTextPrimary))

                                    if !match.snippet.isEmpty {
                                        Text(verbatim: match.snippet)
                                            .font(.subheadline)
                                            .foregroundStyle(Color(.habitoTextSecondary))
                                            .lineLimit(3)
                                            .privacySensitive()
                                    }

                                    if !match.matchedTagNames.isEmpty {
                                        HStack(spacing: HabitoSpacing.xs) {
                                            ForEach(match.matchedTagNames, id: \.self) { name in
                                                HabitoBadge(text: name, tint: .accentColor)
                                            }
                                        }
                                    }
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.vertical, HabitoSpacing.xs)
                                .contentShape(.rect)
                            }
                            .buttonStyle(.plain)
                        }
                        .listStyle(.plain)
                    }
                }
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("journal.search.results")
            }
            .background(Color(.habitoBackground))
            .navigationTitle("Search Journal")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .onAppear(perform: runSearch)
            .onChange(of: query) { _, _ in runSearch() }
            .onChange(of: selectedTagID) { _, _ in runSearch() }
        }
    }

    private func tagFilterChip(title: String, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(verbatim: title)
                .font(.caption.weight(.medium))
                .foregroundStyle(isSelected ? Color.white : Color(.habitoTextPrimary))
                .padding(.horizontal, HabitoSpacing.md)
                .padding(.vertical, HabitoSpacing.xs)
                .frame(minHeight: HabitoMetrics.minTapTarget)
                .background(
                    isSelected ? Color.accentColor : Color(.habitoSurface),
                    in: .capsule
                )
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(title) filter\(isSelected ? ", selected" : "")")
    }

    private func runSearch() {
        results = search(query, selectedTagID)
    }
}
