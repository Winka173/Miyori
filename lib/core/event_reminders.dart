import 'domain.dart';

/// Extra event reminders, in days before each occurrence. They are a device
/// preference (`eventReminders/<event id>`), never part of the shared event,
/// so each partner chooses their own and Cloud payloads stay unchanged.
const eventReminderLeadOptions = [0, 1, 2, 3, 7, 14, 30];
const eventReminderLimit = 5;

String eventRemindersKey(String eventId) => 'eventReminders/$eventId';

/// Reads and validates the stored lead times. Unknown values are dropped.
List<int> eventReminderLeads(Json preferences, String eventId) {
  final stored = preferences[eventRemindersKey(eventId)];
  if (stored is! List) return const [];
  final leads = {
    for (final value in stored)
      if (value is int && eventReminderLeadOptions.contains(value)) value,
  }.toList()..sort();
  return leads.take(eventReminderLimit).toList();
}

/// Validates a list chosen in the editor. Returns null when it is invalid.
List<int>? cleanEventReminderLeads(Iterable<int> values) {
  final leads = values.toSet().toList()..sort();
  if (leads.length > eventReminderLimit ||
      leads.any((value) => !eventReminderLeadOptions.contains(value))) {
    return null;
  }
  return leads;
}
