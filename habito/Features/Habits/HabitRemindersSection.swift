import SwiftUI

struct HabitRemindersSection: View {
    @Binding var reminderTimes: [ReminderTime]

    @State private var draftDate = ReminderTime(hour: 9, minute: 0).pickerDate

    var body: some View {
        Section {
            ForEach(Array(reminderTimes.enumerated()), id: \.offset) { index, time in
                HStack(spacing: HabitoSpacing.sm) {
                    DatePicker(
                        "Reminder \(index + 1)",
                        selection: Binding(
                            get: { time.pickerDate },
                            set: { newDate in
                                let updated = ReminderTime(pickerDate: newDate)
                                var copy = reminderTimes
                                copy[index] = updated
                                reminderTimes = Array(Set(copy)).sorted()
                            }
                        ),
                        displayedComponents: .hourAndMinute
                    )
                    .labelsHidden()
                    .frame(minHeight: HabitoMetrics.minTapTarget, alignment: .leading)
                    .accessibilityLabel("Reminder time \(index + 1)")
                    .accessibilityIdentifier("habits.editor.reminder.\(index)")

                    Spacer(minLength: HabitoSpacing.sm)

                    Button("Remove reminder", systemImage: "minus.circle.fill") {
                        reminderTimes.remove(at: index)
                    }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
                    .foregroundStyle(Color(.habitCoral))
                    .frame(minWidth: HabitoMetrics.minTapTarget, minHeight: HabitoMetrics.minTapTarget)
                    .accessibilityIdentifier("habits.editor.reminder.remove.\(index)")
                }
            }

            HStack(spacing: HabitoSpacing.sm) {
                DatePicker(
                    "New reminder time",
                    selection: $draftDate,
                    displayedComponents: .hourAndMinute
                )
                .labelsHidden()
                .frame(minHeight: HabitoMetrics.minTapTarget, alignment: .leading)
                .accessibilityIdentifier("habits.editor.reminder.newTime")

                Spacer(minLength: HabitoSpacing.sm)

                Button("Add Reminder", systemImage: "plus.circle.fill") {
                    let time = ReminderTime(pickerDate: draftDate)
                    reminderTimes = Array(Set(reminderTimes + [time])).sorted()
                }
                .font(.subheadline.weight(.semibold))
                .buttonStyle(.borderless)
                .frame(minHeight: HabitoMetrics.minTapTarget)
                .accessibilityIdentifier("habits.editor.reminder.add")
            }
        } header: {
            Text("Reminders")
                .accessibilityIdentifier("habits.editor.reminders.section")
        } footer: {
            Text("Receive a notification at each scheduled time when this habit is still due.")
        }
    }
}
