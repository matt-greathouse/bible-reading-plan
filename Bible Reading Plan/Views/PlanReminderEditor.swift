import SwiftUI

struct PlanReminderEditor: View {
    @ObservedObject var reminders: ReadingReminderManager
    @Binding var draft: PlanReminder

    private var time: Binding<Date> {
        Binding(get: {
            Calendar.current.date(from: DateComponents(hour: draft.hour, minute: draft.minute)) ?? Date()
        }, set: {
            let components = Calendar.current.dateComponents([.hour, .minute], from: $0)
            draft.hour = components.hour ?? 8
            draft.minute = components.minute ?? 0
        })
    }

    var body: some View {
        Section {
            Toggle("Reminder", isOn: $draft.enabled).accessibilityIdentifier("reminder-enabled")
            if draft.enabled {
                DatePicker("Time", selection: time, displayedComponents: .hourAndMinute)
                    .accessibilityIdentifier("reminder-time")
            }
        } header: { Text("Reading reminder") } footer: {
            Text("Reminders open this plan in Today’s Readings. Times follow this device’s local time.")
        }
        .listRowBackground(ReadingPlanTheme.card)
        if draft.enabled {
            Section("Repeat") {
                ForEach(0..<7, id: \.self) { offset in
                    let weekday = (Calendar.current.firstWeekday - 1 + offset) % 7 + 1
                    Toggle(Calendar.current.weekdaySymbols[weekday - 1], isOn: Binding(
                        get: { draft.weekdays.contains(weekday) },
                        set: { enabled in
                            if enabled { draft.weekdays.insert(weekday) }
                            else { draft.weekdays.remove(weekday) }
                        }))
                    .accessibilityIdentifier("reminder-weekday-\(weekday)")
                }
                if draft.weekdays.isEmpty { Text("Choose at least one weekday.").foregroundStyle(.red) }
            }
            .listRowBackground(ReadingPlanTheme.card)
        }
        if reminders.blocked {
            Section {
                Text("Notifications are turned off in Settings.")
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    Link("Open Settings", destination: url)
                }
            }
        }
    }
}
