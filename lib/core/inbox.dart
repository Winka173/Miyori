import 'destination.dart';
import 'domain.dart';
import 'model.dart';
import 'notification_prefs.dart';

typedef InboxItem = ({Entry entry, Destination destination, String title});

List<InboxItem> importedUpdates(World world) {
  if (!world.exists) return [];
  const categories = {
    'memory': (Destination.memory, 'A shared memory was imported'),
    'goal': (Destination.goal, 'A shared goal was imported'),
    'event': (Destination.event, 'A calendar event was imported'),
    'checkin': (Destination.checkinEntry, 'A check-in was imported'),
    'letter': (Destination.letter, 'A letter was imported'),
    'capsule': (Destination.capsule, 'A time capsule was imported'),
    'ping': (Destination.ping, 'A Love Ping was imported'),
    'booth': (Destination.booth, 'A Photobooth session was imported'),
  };
  final hidden = inboxKeys(world, 'inboxHidden');
  final rows = <InboxItem>[
    for (final category in categories.entries)
      for (final entry in world.list(category.key))
        if (entry.owner != world.me &&
            !entry.isPrivate &&
            !hidden.contains(entry.operation))
          (
            entry: entry,
            destination: category.value.$1,
            title: category.value.$2,
          ),
  ]..sort((a, b) => b.entry.updated.compareTo(a.entry.updated));
  return rows.take(120).toList();
}

Set<String> inboxKeys(World world, String key) =>
    Set<String>.from(world.preferences[key] as List? ?? const []);

/// Operation ids of imported updates not yet read on this device.
Iterable<String> unreadImports(World world) {
  final read = inboxKeys(world, 'inboxRead');
  return importedUpdates(world)
      .map((e) => e.entry.operation)
      .where((op) => !read.contains(op));
}

/// Unread activity. With cloud notices, [remoteCount] is the account's
/// synced unread count and [remoteEvents] its unread event keys, so a local
/// import of the same operation is counted once.
int inboxUnread(
  World world, {
  int remoteCount = 0,
  Set<String> remoteEvents = const {},
}) => combinedUnread(
  localUnread: unreadImports(world),
  remoteCount: remoteCount,
  remoteEvents: remoteEvents,
);

int launcherUnread(
  World world, {
  required bool allowed,
  int remoteCount = 0,
  Set<String> remoteEvents = const {},
}) =>
    allowed &&
        world.preferences['launcherActivityBadge'] == true &&
        world.preferences['appLock'] != true
    ? inboxUnread(world, remoteCount: remoteCount, remoteEvents: remoteEvents)
    : 0;
