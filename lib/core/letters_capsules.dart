import 'domain.dart';

/// Data keys shared by love letters and time capsules. Both kinds stay
/// generic [Entry] records; every key here is optional so older letters and
/// capsules (and packages from older app versions) keep validating.
const createdKey = 'created';
const replyToKey = 'replyTo';
const replyTitleKey = 'replyTitle';
const recipientKey = 'recipient';
const responsesKey = 'responses';
const memorySourceKey = 'capsuleSource';

/// Stored values for the capsule recipient field. They double as English UI
/// labels, matching how other choice fields (letter `mode`) are stored.
const recipientBoth = 'Both of us';
const recipientPartner = 'My partner';
const recipientMe = 'Me';
const capsuleRecipients = [recipientBoth, recipientPartner, recipientMe];

enum CapsuleRecipient { both, partner, me }

enum LetterState { draft, scheduled, ready, opened, saved }

enum CapsuleState { sealed, ready, opened, archived }

final _id = RegExp(r'^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$');

bool _validInstant(Object? value) =>
    value == null || value is String && DateTime.tryParse(value) != null;

bool _shortText(Object? value, int limit) =>
    value == null || value is String && value.runes.length <= limit;

/// Checks the letter fields added for replies and creation dates. Unknown or
/// legacy keys are left alone so older packages still import.
bool validLetter(Json data) {
  final reply = data[replyToKey];
  return (reply == null || reply is String && _id.hasMatch(reply)) &&
      _shortText(data[replyTitleKey], 170) &&
      _validInstant(data[createdKey]);
}

/// Checks the capsule fields added for recipients, creation dates and
/// responses after opening.
bool validCapsule(Json data) {
  final recipient = data[recipientKey];
  if (recipient != null && !capsuleRecipients.contains(recipient)) {
    return false;
  }
  if (!_validInstant(data[createdKey])) return false;
  final responses = data[responsesKey];
  if (responses == null) return true;
  if (responses is! Map || responses.length > 2) return false;
  return responses.entries.every(
    (item) =>
        item.key is String &&
        _id.hasMatch(item.key as String) &&
        item.value is Map &&
        (item.value as Map)['text'] is String &&
        ((item.value as Map)['text'] as String).trim().isNotEmpty &&
        _shortText((item.value as Map)['text'], 1000) &&
        (item.value as Map)['at'] is String &&
        _validInstant((item.value as Map)['at']),
  );
}

/// When the letter or capsule was first written, if the record knows.
DateTime? createdAt(Entry entry) =>
    DateTime.tryParse(entry.data[createdKey] as String? ?? '')?.toUtc();

/// Adds a creation instant to new records and keeps the existing one.
Json stampCreated(Json data, {DateTime? fallback}) => {
  ...data,
  createdKey:
      data[createdKey] ??
      (fallback ?? DateTime.now()).toUtc().toIso8601String(),
};

bool isSealed(Entry entry, DateTime now) =>
    entry.sealed(now) || entry.data['sealed'] == true;

/// Whether opening is allowed at [now]. Only the stored opening instant
/// counts: a notification, a link or an edited payload cannot open early.
bool canOpenNow(Entry entry, DateTime now) => !isSealed(entry, now);

/// Whether this person should be told when [entry] opens: a letter from the
/// partner, or a capsule addressed to them (both of us, or the one person).
bool releaseNotifiesMe(Entry entry, String me) => switch (entry.kind) {
  'letter' => entry.owner != me && !entry.isPrivate,
  'capsule' => switch (capsuleRecipient(entry.data)) {
    CapsuleRecipient.both => true,
    CapsuleRecipient.partner => entry.owner != me,
    CapsuleRecipient.me => entry.owner == me,
  },
  _ => false,
};

/// The earliest opening time still ahead of [now], so a screen can refresh
/// the moment something unseals.
DateTime? nextUnlock(Iterable<Entry> entries, DateTime now) {
  DateTime? next;
  for (final entry in entries) {
    final at = entry.releaseAt;
    if (at == null || !at.isAfter(now.toUtc())) continue;
    if (next == null || at.isBefore(next)) next = at;
  }
  return next;
}

LetterState letterState(
  Entry letter, {
  required String me,
  required bool opened,
  required DateTime now,
}) {
  if (letter.isPrivate) return LetterState.draft;
  if (isSealed(letter, now)) return LetterState.scheduled;
  if (letter.owner == me) return LetterState.saved;
  return opened ? LetterState.opened : LetterState.ready;
}

String letterStateLabel(LetterState state) => switch (state) {
  LetterState.draft => 'Draft',
  LetterState.scheduled => 'Scheduled',
  LetterState.ready => 'Ready to open',
  LetterState.opened => 'Opened',
  LetterState.saved => 'Saved for sharing',
};

/// Prefills a reply letter. The reply keeps a link to the original letter.
Json letterReplyInitial(Entry original, {String prefix = 'Re:'}) {
  final subject = '$prefix ${original.title}'.trim();
  return {
    'title': subject.runes.length > 170
        ? String.fromCharCodes(subject.runes.take(170))
        : subject,
    replyToKey: original.id,
    replyTitleKey: original.title.runes.length > 170
        ? String.fromCharCodes(original.title.runes.take(170))
        : original.title,
    'mode': 'Open immediately',
  };
}

CapsuleRecipient capsuleRecipient(Json data) => switch (data[recipientKey]) {
  recipientPartner => CapsuleRecipient.partner,
  recipientMe => CapsuleRecipient.me,
  _ => CapsuleRecipient.both,
};

CapsuleState capsuleState(
  Entry capsule, {
  required bool opened,
  required bool archived,
  required DateTime now,
}) {
  if (archived) return CapsuleState.archived;
  if (isSealed(capsule, now)) return CapsuleState.sealed;
  return opened ? CapsuleState.opened : CapsuleState.ready;
}

/// Adds or replaces one person's response note on an opened capsule.
Json capsuleWithResponse(
  Entry capsule,
  String author,
  String text, {
  DateTime? now,
}) {
  final responses = Map<String, dynamic>.from(
    capsule.data[responsesKey] as Map? ?? const {},
  );
  final trimmed = text.trim();
  if (trimmed.isEmpty) {
    responses.remove(author);
  } else {
    responses[author] = {
      'text': trimmed,
      'at': (now ?? DateTime.now()).toUtc().toIso8601String(),
    };
  }
  return stampCreated({
    ...capsule.data,
    responsesKey: responses,
  }, fallback: capsule.updated);
}

/// A shared memory prefilled from an opened capsule. The memory is dated on
/// the day the capsule was first written and reuses its attachments.
Json capsuleMemoryData(Entry capsule) {
  final created = createdAt(capsule) ?? capsule.updated;
  final story = [
    for (final key in ['body', 'predictions', 'promises', 'questions'])
      if ((capsule.data[key] as String? ?? '').trim().isNotEmpty)
        (capsule.data[key] as String).trim(),
  ].join('\n\n');
  return {
    'title': capsule.title,
    'body': story,
    'date': dayKey(created.toLocal()),
    'category': 'Special moments',
    'media': capsule.media,
    memorySourceKey: capsule.id,
  };
}

/// The device time zone that scheduled opening times are interpreted in.
String timeZoneLabel(DateTime now) {
  final offset = now.timeZoneOffset;
  final sign = offset.isNegative ? '-' : '+';
  final minutes = offset.inMinutes.abs();
  final hours = (minutes ~/ 60).toString().padLeft(2, '0');
  final rest = (minutes % 60).toString().padLeft(2, '0');
  final name = now.timeZoneName;
  final utc = 'UTC$sign$hours:$rest';
  return name.isEmpty || name == utc ? utc : '$name, $utc';
}
