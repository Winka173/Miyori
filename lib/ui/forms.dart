import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../core/review_prompt.dart';
import '../core/cloud_account.dart' show CloudAccount;
import '../core/cloud_memories.dart' show CloudMemoryHub, memoryKind;
import '../core/desk.dart';
import '../core/domain.dart';
import '../core/letters_capsules.dart' show timeZoneLabel;
import '../core/model.dart';
import 'cloud_space.dart' show CloudScope;
import 'design.dart';
import 'moments.dart';
import 'field_dialog.dart';
import 'memory_comments.dart' show shareMemoryBody, shareMemoryTitle;
import 'photo_picker.dart';
import 'strings.dart';

String displayDate(BuildContext context, String date) {
  final parsed = DateTime.tryParse(date);
  return parsed == null
      ? date
      : MaterialLocalizations.of(context).formatShortDate(parsed);
}

String displayLocalMoment(BuildContext context, DateTime instant) {
  final local = instant.toLocal();
  final date = MaterialLocalizations.of(context).formatShortDate(local);
  return '$date · ${TimeOfDay.fromDateTime(local).format(context)}';
}

/// Explains that letters and capsules open by this phone's clock, and names
/// the time zone the chosen opening time is read in.
String scheduleClockNote(BuildContext context) {
  final zone = timeZoneLabel(DateTime.now());
  return MiyoriStrings.of(context).vi
      ? 'Thời điểm mở dựa theo đồng hồ của điện thoại này ($zone). Đây là một lời hẹn, không phải ổ khóa chống can thiệp.'
      : 'Opening time follows this phone’s clock ($zone). It’s a promise, not a tamper-proof lock.';
}

Future<DateTime?> selectDate(
  BuildContext context, {
  DateTime? initial,
  bool future = false,
  bool past = false,
}) {
  final now = DateTime.now();
  final first = future ? now : DateTime(1900);
  final last = past ? now : DateTime(2200);
  final preferred = initial ?? now;
  leaveField();
  return showDatePicker(
    context: context,
    builder: pickerRoom,
    firstDate: first,
    lastDate: last,
    initialDate: preferred.isBefore(first)
        ? first
        : preferred.isAfter(last)
        ? last
        : preferred,
  );
}

class Field {
  const Field(
    this.key,
    this.label, {
    this.required = false,
    this.lines = 1,
    this.choices = const [],
    this.date = false,
    this.number = false,
    this.clearable = false,
    this.pick,
    this.visibleWhen,
  });
  final String key, label;
  final bool required, date, number, clearable;
  final int lines;
  final List<String> choices;
  final Future<String?> Function(BuildContext context, String value)? pick;
  final (String, String)? visibleWhen;
}

class EntryEditor extends StatefulWidget {
  const EntryEditor({
    super.key,
    required this.title,
    required this.kind,
    required this.fields,
    this.existing,
    this.initial = const {},
    this.media = false,
    this.video = false,
    this.visibility = false,
    this.schedule = false,
    this.mustSchedule = false,
    this.personal,
    this.id,
    this.submit = 'Save',
    this.description,
    this.onSave,
    this.normalize,
  });
  final String title, kind, submit;
  final String? description;
  final String? id;
  final List<Field> fields;
  final Entry? existing;
  final Json initial;
  final bool media, video, visibility, schedule, mustSchedule;
  final bool? personal;
  final Future<Entry> Function(Json, bool?, DateTime?)? onSave;
  final Json Function(Json data)? normalize;

  @override
  State<EntryEditor> createState() => _EntryEditorState();
}

class _EntryEditorState extends State<EntryEditor> with WidgetsBindingObserver {
  static const _attachmentLimit = 8;
  bool get _libraryMedia => widget.kind == 'memory' || widget.kind == 'journal';
  final _form = GlobalKey<FormState>();
  late final Json data = {...widget.initial, ...?widget.existing?.data};
  late final List<String> images = List<String>.from(
    data['media'] as List? ?? [],
  );
  late final controllers = {
    for (final field in widget.fields)
      field.key: TextEditingController(text: data[field.key]?.toString() ?? ''),
  };
  late bool personal = widget.personal ?? widget.existing?.isPrivate ?? false;
  late DateTime? release = widget.existing?.releaseAt;
  var busy = false;
  bool _showErrors = false;
  var preparingVideo = false;
  String? error;
  World? _world;
  Timer? _draftTimer;
  Future<bool>? _draftWrite;
  late final String _owner;
  late String _id = widget.existing?.id ?? widget.id ?? uuid.v4();
  bool _draftReady = false,
      _dirtyDraft = false,
      _saved = false,
      _restored = false;

  bool get _isDiary =>
      widget.kind == 'journal' && widget.initial['entryType'] == 'diary';

  /// Forms that ask before closing with unsaved text: the diary and love
  /// letters (the same Keep / Discard / Save prompt).
  bool get _asksOnLeave => _isDiary || widget.kind == 'letter';

  String? get _draftKey {
    const kinds = {
      'memory',
      'goal',
      'goal_completion',
      'event',
      'letter',
      'capsule',
      'milestone',
      'journal',
      'date_idea',
      'wishlist',
      'first_moment',
      'coupon',
      'passport',
    };
    if (!kinds.contains(widget.kind) ||
        (widget.existing == null &&
            widget.initial['media'] != null &&
            widget.kind != 'journal')) {
      return null;
    }
    final type = widget.kind == 'journal'
        ? '/${widget.initial['entryType']}'
        : '';
    return 'draft/${widget.kind}$type/${widget.existing?.id ?? widget.id ?? 'new'}';
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_world != null) return;
    final world = _world = WorldScope.of(context);
    _owner = world.me;
    WidgetsBinding.instance.addObserver(this);
    final key = _draftKey;
    if (key == null) {
      _draftReady = true;
      return;
    }
    unawaited(_loadDraft(world, key));
  }

  Future<void> _loadDraft(World world, String key) async {
    try {
      final draft = await world.vault.setting(key, <String, dynamic>{});
      if (!mounted) return;
      final id = draft['id'] as String?;
      if (id != null &&
          draft['base'] == widget.existing?.operation &&
          (widget.existing != null || world.entry(id) == null)) {
        _id = id;
        data.addAll(Json.from(draft['fields'] as Map));
        for (final field in controllers.entries) {
          field.value.text = data[field.key]?.toString() ?? '';
        }
        images
          ..clear()
          ..addAll(List<String>.from(draft['media'] as List? ?? const []));
        personal = draft['personal'] as bool? ?? personal;
        release = DateTime.tryParse(draft['release'] as String? ?? '');
        _restored = true;
      }
    } catch (_) {
      // The saved record can still be edited if a draft cannot be recovered.
    } finally {
      if (mounted) setState(() => _draftReady = true);
    }
  }

  void _draftChanged() {
    if (_draftKey == null || !_draftReady || _saved) return;
    _draftTimer?.cancel();
    _dirtyDraft = true;
    _draftTimer = Timer(const Duration(milliseconds: 300), _persistDraft);
  }

  Future<bool> _persistDraft() async {
    final key = _draftKey;
    final world = _world;
    if (key == null || world == null || !_dirtyDraft || _saved) {
      return await _draftWrite ?? true;
    }
    _draftTimer?.cancel();
    final values = <String, dynamic>{
      for (final field in widget.fields)
        field.key: field.choices.isEmpty
            ? controllers[field.key]!.text
            : data[field.key],
    };
    _dirtyDraft = false;
    return _draftWrite = world
        .writeDraft(key, _owner, {
          'id': _id,
          'base': widget.existing?.operation,
          'fields': values,
          'media': [...images],
          'personal': personal,
          'release': release?.toIso8601String(),
        })
        .then(
          (_) => true,
          onError: (Object _) {
            _dirtyDraft = true;
            return false;
          },
        );
  }

  Future<void> _leaveWithDraft() async {
    if (busy) return;
    final changed = _dirtyDraft || _draftWrite != null;
    if (changed) {
      // Typed text is never dropped without a say: keep it as a draft,
      // throw it away, or go on writing.
      final choice = await showDialog<String>(
        context: context,
        builder: (dialog) => AlertDialog(
          title: LocalizedText(
            _isDiary ? 'Keep your diary draft?' : 'Keep your letter draft?',
          ),
          content: const LocalizedText(
            'You have text that is not saved as an entry yet.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog, 'edit'),
              child: const LocalizedText('Keep editing'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(dialog, 'discard'),
              child: const LocalizedText('Discard draft'),
            ),
            FilledButton(
              autofocus: true,
              onPressed: () => Navigator.pop(dialog, 'keep'),
              child: const LocalizedText('Save draft'),
            ),
          ],
        ),
      );
      if (!mounted || choice == null || choice == 'edit') return;
      if (choice == 'discard') {
        _draftTimer?.cancel();
        _dirtyDraft = false;
        _saved = true;
        final key = _draftKey;
        final world = _world;
        setState(() => busy = true);
        try {
          if (key != null && world != null) {
            await world.writeDraft(key, _owner, null);
          }
        } finally {
          if (mounted) setState(() => busy = false);
        }
        if (mounted) Navigator.pop(context);
        return;
      }
    }
    setState(() => busy = true);
    try {
      // Save before closing so immediately reopening Write sees this draft.
      do {
        if (!await _persistDraft()) {
          if (mounted) {
            note(context, 'Could not save. Your changes are still here.');
          }
          return;
        }
      } while (mounted && _dirtyDraft);
      if (mounted && ModalRoute.of(context)?.isCurrent == true) {
        if (changed) {
          ScaffoldMessenger.of(context)
            ..hideCurrentSnackBar()
            ..showSnackBar(
              SnackBar(
                margin: const EdgeInsets.fromLTRB(16, 0, 16, 80),
                content: LocalizedText(
                  _isDiary ? 'Diary draft saved.' : 'Letter draft saved.',
                ),
              ),
            );
        }
        Navigator.pop(context);
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused) {
      _persistDraft();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _persistDraft();
    _draftTimer?.cancel();
    for (final controller in controllers.values) {
      controller.dispose();
    }
    super.dispose();
  }

  /// What a required picker field is missing, read with its name.
  final _pickIssues = <String, String?>{};

  Future<void> _attach({bool video = false, bool camera = false}) async {
    setState(() {
      busy = true;
      preparingVideo = video;
      error = null;
    });
    try {
      final selected = await pickMedia(context, video: video, camera: camera);
      if (mounted && selected != null) {
        setState(() => images.add(selected));
        _draftChanged();
      }
    } on FormatException catch (issue) {
      if (mounted) setState(() => error = context.miyoriLabel(issue.message));
    } catch (_) {
      if (mounted) {
        setState(
          () =>
              error = 'Unable to attach that file. Check access and file size.',
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          busy = false;
          preparingVideo = false;
        });
      }
    }
  }

  Future<void> _attachMultiple() async {
    final available = _attachmentLimit - images.length;
    if (busy || available < 1) return;
    final world = WorldScope.of(context);
    setState(() {
      busy = true;
      error = null;
    });
    var failures = 0;
    try {
      final staged = await photoPicker().pickMultipleMedia(
        limit: available,
        requestFullMetadata: false,
      );
      for (final item in staged.take(available)) {
        if (!mounted) return;
        try {
          final name = await world.vault.importFile(item.path);
          if (!mounted) return;
          setState(() => images.add(name));
          _draftChanged();
        } catch (_) {
          failures++;
        }
      }
      if (mounted && failures > 0) {
        setState(
          () => error = 'Some files could not be added. Check their size and format, or add videos individually to optimize them.',
        );
      }
    } catch (_) {
      if (mounted) {
        setState(
          () =>
              error = 'Unable to attach that file. Check access and file size.',
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) {
      // The message stays until the field is filled, even when the field
      // scrolls away and back (or the keyboard closing rebuilds it).
      if (!_showErrors) setState(() => _showErrors = true);
      return;
    }
    if (widget.mustSchedule && release == null) {
      setState(() => error = 'Choose when the capsule can open.');
      return;
    }
    final world = WorldScope.of(context);
    setState(() {
      busy = true;
      error = null;
    });
    try {
      for (final item in widget.fields.where(
        (field) => field.choices.isEmpty,
      )) {
        data[item.key] = controllers[item.key]!.text.trim();
      }
      if (widget.media) data['media'] = images;
      final prepared = widget.normalize?.call(data) ?? data;
      final entry = widget.onSave != null
          ? await widget.onSave!(prepared, personal, release)
          : await world.save(
              widget.kind,
              prepared,
              id: _id,
              personal: personal,
              releaseAt: release,
              replaceRelease: widget.schedule,
              expectedOperation: widget.existing?.operation,
            );
      _saved = true;
      final key = _draftKey;
      if (key != null) {
        await world.writeDraft(key, _owner, null).catchError((Object _) {});
      }
      if (mounted && !personal) {
        await offerCloudShare(context, entry);
      }
      if (mounted) {
        // A little scene of its own as the saved page closes.
        if (widget.existing == null || widget.onSave != null) {
          savedMoment(context, widget.kind, entry.data);
        }
        Navigator.pop(context, entry);
        if (widget.existing == null) {
          unawaited(ReviewPrompt.moment(world.vault));
        }
      }
    } on FormatException catch (issue) {
      if (mounted) setState(() => error = issue.message);
    } catch (_) {
      if (mounted) {
        setState(
          () => error = context.miyoriLabel(
            'Could not save. Your changes are still here.',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Widget attachmentIcon(String name) {
    final vault = _world?.vault;
    final thumbnail = vault?.thumbnail(name);
    if (thumbnail == null || !thumbnail.existsSync()) {
      return const Icon(Icons.attachment);
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: Image.file(
        thumbnail,
        width: 48,
        height: 48,
        fit: BoxFit.cover,
        cacheWidth: 96,
        excludeFromSemantics: true,
        errorBuilder: (_, _, _) => const Icon(Icons.attachment),
      ),
    );
  }

  Widget input(Field field) {
    final controller = controllers[field.key]!;
    final translated = context.miyoriLabel(field.label);
    final label = InputDecoration(labelText: translated);
    String? check(String? value) {
      if (field.required && (value == null || value.trim().isEmpty)) {
        return MiyoriStrings.of(context).vi
            ? 'Cần nhập ${translated.toLowerCase()}.'
            : 'Enter ${field.label.toLowerCase()}.';
      }
      if (field.number &&
          (value?.isNotEmpty ?? false) &&
          double.tryParse(value!) == null) {
        return context.miyoriLabel('Enter a number.');
      }
      return null;
    }

    if (field.choices.isNotEmpty) {
      final selected = data[field.key] as String?;
      return DropdownButtonFormField<String>(
        initialValue: field.choices.contains(selected) ? selected : null,
        isExpanded: true,
        decoration: label,
        validator: check,
        items: field.choices
            .map(
              (value) => DropdownMenuItem(
                value: value,
                child: Text(
                  context.miyoriLabel(
                    field.key == 'category' && value == 'Date'
                        ? 'Date night'
                        : value,
                  ),
                ),
              ),
            )
            .toList(),
        onChanged: (value) => setState(() {
          data[field.key] = value;
          _draftChanged();
          if (widget.kind != 'capsule' || field.key != 'occasion') return;
          final now = DateTime.now();
          final start = DateTime.tryParse(
            WorldScope.of(context).relationshipStart,
          );
          final preset = switch (value) {
            'One year' => inYear(now, now.year + 1),
            'Five years' => inYear(now, now.year + 5),
            'Anniversary' when start != null => Together(
              start,
              now.add(const Duration(days: 1)),
            ).anniversary,
            _ => null,
          };
          if (preset != null) {
            release = DateTime(
              preset.year,
              preset.month,
              preset.day,
              9,
            ).toUtc();
          }
        }),
      );
    }
    final valuePicker = field.date || field.pick != null;
    final localizedDate = field.date;
    final clearable = field.clearable && controller.text.isNotEmpty;
    final Future<void> Function()? open = valuePicker && !busy
        ? () async {
            final String? result;
            if (field.pick case final picker?) {
              result = await picker(context, controller.text);
            } else {
              final choice = await selectDate(
                context,
                initial: DateTime.tryParse(controller.text),
              );
              result = choice == null ? null : dayKey(choice);
            }
            if (!mounted) return;
            if (result case final String chosen) {
              setState(() => controller.text = chosen);
              _draftChanged();
            }
          }
        : null;
    void clear() {
      setState(controller.clear);
      _draftChanged();
    }

    String? checkPicked(String? value) {
      final issue = check(value);
      if (_pickIssues[field.key] != issue) {
        _pickIssues[field.key] = issue;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) setState(() {});
        });
      }
      return issue;
    }

    final input = TextFormField(
      key: localizedDate ? ValueKey(controller.text) : null,
      controller: localizedDate ? null : controller,
      initialValue: localizedDate
          ? displayDate(context, controller.text)
          : null,
      decoration: label.copyWith(
        suffixIcon: clearable
            ? IconButton(
                tooltip: MiyoriStrings.of(context).clearField(translated),
                onPressed: busy ? null : clear,
                icon: const Icon(Icons.close),
              )
            : field.date
            ? const Icon(Icons.calendar_today_outlined)
            : field.pick != null
            ? const Icon(Icons.expand_more)
            : null,
      ),
      validator: valuePicker ? checkPicked : check,
      readOnly: valuePicker,
      onChanged: (_) => _draftChanged(),
      maxLines: field.lines,
      maxLength: field.date || field.number
          ? null
          : (field.lines > 1 ? 12000 : 170),
      buildCounter: (
        _, {
        required currentLength,
        required isFocused,
        maxLength,
      }) => null,
      textCapitalization: field.number
          ? TextCapitalization.none
          : TextCapitalization.sentences,
      keyboardType: field.number
          ? const TextInputType.numberWithOptions(decimal: true, signed: true)
          : null,
      onTap: open,
    );
    if (!valuePicker) return input;
    // It opens a picker, so a screen reader hears a button with the field's
    // name and choice, not a text field nothing can be typed in.
    return Stack(
      children: [
        Semantics(
          container: true,
          button: true,
          enabled: !busy,
          label: translated,
          value: localizedDate
              ? displayDate(context, controller.text)
              : controller.text,
          hint: _pickIssues[field.key],
          onTap: open,
          child: ExcludeSemantics(child: input),
        ),
        // The clear button inside the field, for a screen reader.
        if (clearable && !busy)
          PositionedDirectional(
            top: 4,
            end: 4,
            width: 48,
            height: 48,
            child: Semantics(
              container: true,
              button: true,
              label: MiyoriStrings.of(context).clearField(translated),
              onTap: clear,
              child: const SizedBox.expand(),
            ),
          ),
      ],
    );
  }

  /// The keyboard leaves only a strip of a phone on its side.
  bool get _cramped =>
      MediaQuery.viewInsetsOf(context).bottom > 0 &&
      MediaQuery.sizeOf(context).height -
              MediaQuery.viewInsetsOf(context).bottom <
          260;

  /// Save stays in view, but never takes the last strip above the keyboard
  /// from the field being typed in (MINH33-miyori-01).
  bool get _pinDiaryActions =>
      _isDiary && !_cramped && MediaQuery.textScalerOf(context).scale(16) <= 24;

  Widget _submitButton() => FilledButton(
    onPressed: busy ? null : _submit,
    child: busy
        ? const SizedBox.square(
            dimension: 20,
            child: CircularProgressIndicator(strokeWidth: 2),
          )
        : LocalizedText(widget.submit),
  );

  Widget _errorMessage() => Padding(
    padding: const EdgeInsets.symmetric(vertical: 8),
    child: Text(
      context.miyoriLabel(error!),
      style: TextStyle(color: Theme.of(context).colorScheme.error),
    ),
  );

  @override
  Widget build(BuildContext context) => PopScope<Object?>(
    canPop: !_asksOnLeave,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop && _asksOnLeave) unawaited(_leaveWithDraft());
    },
    child: Scaffold(
      appBar: AppBar(
        toolbarHeight: _cramped ? 44 : null,
        leading: _asksOnLeave ? BackButton(onPressed: _leaveWithDraft) : null,
        title: Text(context.miyoriLabel(widget.title)),
      ),
      body: !_draftReady
          ? const Content(children: [SkeletonList(avatar: false)])
          : _pinDiaryActions
          ? SafeArea(
              top: false,
              child: Column(
                children: [
                  Expanded(child: _editorForm()),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 740),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (error != null) _errorMessage(),
                          _submitButton(),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            )
          : _editorForm(),
    ),
  );

  Widget _editorForm() => Form(
    key: _form,
    autovalidateMode: _showErrors
        ? AutovalidateMode.always
        : AutovalidateMode.disabled,
    child: Content(
      bottomInset: _pinDiaryActions ? 20 : 96,
      children: [
        if (widget.description case final description?)
          LocalizedText(description),
        if (_restored)
          const Padding(
            padding: EdgeInsets.only(bottom: 12),
            child: LocalizedText('Recovered your unsaved draft.'),
          ),
        for (final field in widget.fields)
          if (field.visibleWhen == null ||
              data[field.visibleWhen!.$1] == field.visibleWhen!.$2)
            Padding(
              key: ValueKey(field.key),
              padding: const EdgeInsets.only(bottom: 12),
              child: input(field),
            ),
        // A private entry can be opened up later; a shared one stays
        // shared (taking it back is done from the cloud space).
        if (widget.visibility &&
            (widget.existing == null || widget.existing!.isPrivate))
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: personal,
            title: const LocalizedText('Only for me'),
            subtitle: const LocalizedText(
              'Keep this entry in your personal collection.',
            ),
            onChanged: busy
                ? null
                : (value) {
                    setState(() => personal = value);
                    _draftChanged();
                  },
          ),
        if (widget.schedule)
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.lock_clock_outlined),
            title: Text(
              release == null
                  ? context.miyoriLabel('Choose an opening date')
                  : '${context.miyoriLabel('Opens')} ${displayLocalMoment(context, release!)}',
            ),
            subtitle: Text(scheduleClockNote(context)),
            onTap: busy
                ? null
                : () async {
                    final day = await selectDate(
                      context,
                      future: true,
                      initial: release?.toLocal(),
                    );
                    if (day == null || !mounted) return;
                    final time = await showTimePicker(
                      context: context,
                      builder: pickerRoom,
                      initialTime: const TimeOfDay(hour: 9, minute: 0),
                    );
                    if (time == null || !mounted) return;
                    final date = DateTime(
                      day.year,
                      day.month,
                      day.day,
                      time.hour,
                      time.minute,
                    );
                    if (!date.isAfter(DateTime.now())) {
                      setState(() => error = 'Choose a future time.');
                    } else {
                      setState(() {
                        release = date.toUtc();
                        error = null;
                      });
                      _draftChanged();
                    }
                  },
            trailing: release != null && !widget.mustSchedule
                ? IconButton(
                    tooltip: context.miyoriLabel('Clear opening date'),
                    onPressed: () {
                      setState(() => release = null);
                      _draftChanged();
                    },
                    icon: const Icon(Icons.close),
                  )
                : null,
          ),
        if (widget.media) ...[
          for (var index = 0; index < images.length; index++)
            ListTile(
              title: Text(MiyoriStrings.of(context).attachment(index + 1)),
              leading: attachmentIcon(images[index]),
              trailing: IconButton(
                tooltip: MiyoriStrings.of(context).removeAttachment(index + 1),
                onPressed: busy
                    ? null
                    : () {
                        setState(() => images.removeAt(index));
                        _draftChanged();
                      },
                icon: const Icon(Icons.close),
              ),
            ),
          Wrap(
            spacing: 8,
            children: [
              OutlinedButton.icon(
                onPressed: busy || images.length >= _attachmentLimit
                    ? null
                    : _libraryMedia
                    ? _attachMultiple
                    : () => _attach(),
                icon: const Icon(Icons.add_photo_alternate_outlined),
                label: LocalizedText(
                  _libraryMedia ? 'Add photos or videos' : 'Photo',
                ),
              ),
              if (_libraryMedia)
                OutlinedButton.icon(
                  onPressed: busy || images.length >= _attachmentLimit
                      ? null
                      : () => _attach(camera: true),
                  icon: const Icon(Icons.photo_camera_outlined),
                  label: const LocalizedText('Take photo'),
                ),
              if (widget.video)
                OutlinedButton.icon(
                  onPressed: busy || images.length >= _attachmentLimit
                      ? null
                      : () => _attach(video: true),
                  icon: const Icon(Icons.video_library_outlined),
                  label: const LocalizedText('Add a video'),
                ),
              // Windows' camera app records videos; Add a video takes them.
              if (_libraryMedia && widget.video && !onPc)
                OutlinedButton.icon(
                  onPressed: busy || images.length >= _attachmentLimit
                      ? null
                      : () => _attach(video: true, camera: true),
                  icon: const Icon(Icons.videocam_outlined),
                  label: const LocalizedText('Record video'),
                ),
            ],
          ),
        ],
        if (preparingVideo)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: LinearProgressIndicator(
              semanticsLabel: context.miyoriLabel('Preparing video'),
            ),
          ),
        if (!_pinDiaryActions) ...[
          if (error != null) _errorMessage(),
          const SizedBox(height: 12),
          _submitButton(),
        ],
      ],
    ),
  );
}

/// The same offer for a memory, whose photos upload along with it.
Future<void> _offerMemoryShare(
  BuildContext context,
  CloudAccount account,
  Entry entry,
) async {
  if (!account.paired || account.plans?.row(entry.id) != null) return;
  final me = WorldScope.of(context).me;
  try {
    await CloudMemoryHub.prepare();
  } catch (_) {
    return;
  }
  final hub = CloudMemoryHub.of(account);
  if (!context.mounted ||
      hub == null ||
      !hub.media.available ||
      entry.owner != me ||
      hub.memories.pending(entry.id) != null) {
    return;
  }
  if (!await confirm(context, shareMemoryTitle, shareMemoryBody, 'Share')) {
    return;
  }
  try {
    await hub.memories.publish(entry, me: me);
  } on FormatException catch (issue) {
    if (context.mounted) note(context, context.miyoriLabel(issue.message));
  } catch (_) {
    if (context.mounted) {
      note(
        context,
        context.miyoriLabel(
          'Could not share it now. You can share it from the memory.',
        ),
      );
    }
  }
}

/// After a save, offers to send a shareable entry to the partner right away
/// instead of making the person find it in the cloud space later.
Future<void> offerCloudShare(BuildContext context, Entry entry) async {
  final account = CloudScope.maybeOf(context);
  if (account != null && entry.kind == memoryKind) {
    return _offerMemoryShare(context, account, entry);
  }
  if (account == null ||
      !account.publishable.any((candidate) => candidate.id == entry.id)) {
    return;
  }
  if (!await confirm(
    context,
    'Share with your partner?',
    'Your partner will be able to read and edit this on their devices.',
    'Share',
  )) {
    return;
  }
  try {
    await account.publish(entry.id, entry.operation);
    if (context.mounted) {
      heartRain(context);
      note(context, context.miyoriLabel('Shared with your partner.'));
    }
  } catch (_) {
    if (context.mounted) {
      note(
        context,
        context.miyoriLabel(
          'Could not share it now. You can share it from Our cloud space.',
        ),
      );
    }
  }
}

Future<bool> confirm(
  BuildContext context,
  String title,
  String message,
  String action,
) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: LocalizedText(title),
        content: LocalizedText(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const LocalizedText('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: LocalizedText(action),
          ),
        ],
      ),
    ) ??
    false;

Future<String?> askText(
  BuildContext context,
  String title,
  String label, {
  String? initial,
  bool number = false,
}) async {
  var answer = initial ?? '';
  return showDialog<String>(
    context: context,
    builder: (context) => FieldDialog(
      title: title,
      content: TextFormField(
        initialValue: initial,
        onChanged: (value) => answer = value,
        autofocus: true,
        maxLength: 400,
        maxLines: null,
        keyboardType: number ? TextInputType.number : null,
        decoration: InputDecoration(labelText: context.miyoriLabel(label)),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const LocalizedText('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, answer.trim()),
          child: const LocalizedText('Save'),
        ),
      ],
    ),
  );
}

class Thread extends StatelessWidget {
  const Thread(this.entry, {super.key});
  final Entry entry;
  @override
  Widget build(BuildContext context) {
    final world = WorldScope.of(context);
    final comments = world
        .list('comment')
        .where((e) => e.data['parent'] == entry.id)
        .toList()
        .reversed;
    final reactions = world
        .list('reaction')
        .where((e) => e.data['parent'] == entry.id);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!entry.isPrivate)
          Wrap(
            spacing: 8,
            children: [
              for (final name in ['Love', 'Smile', 'Remember'])
                FilterChip(
                  selected: reactions.any(
                    (e) => e.owner == world.me && e.title == name,
                  ),
                  onSelected: (selected) => protect(context, () async {
                    tapFeedback();
                    await world.save(
                      'reaction',
                      {'title': name, 'parent': entry.id},
                      id: world.singleton(
                        'reaction',
                        '${entry.id}/${world.me}/$name',
                      ),
                      deleted: !selected,
                    );
                  }),
                  label: Text(
                    '${context.miyoriLabel(name)} · ${reactions.where((e) => e.title == name).length}',
                  ),
                ),
            ],
          ),
        const Section('Notes', localize: true),
        for (final comment in comments)
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(comment.body),
            subtitle: Text(
              comment.owner == world.me ? world.myName : world.partnerName,
            ),
          ),
        Align(
          alignment: Alignment.centerLeft,
          child: OutlinedButton.icon(
            icon: const Icon(Icons.chat_bubble_outline),
            label: const LocalizedText('Add a note'),
            onPressed: () async {
              final text = await askText(context, 'Add a note', 'Your note');
              if (text == null || text.isEmpty || !context.mounted) return;
              await protect(context, () async {
                await world.save('comment', {
                  'parent': entry.id,
                  'body': text,
                }, personal: entry.isPrivate);
              });
            },
          ),
        ),
      ],
    );
  }
}
