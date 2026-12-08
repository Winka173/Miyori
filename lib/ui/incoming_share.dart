import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'design.dart';
import 'journal.dart';
import 'transfer.dart';

class IncomingContent {
  static const _channel = MethodChannel('miyori/share_in');
  GlobalKey<NavigatorState>? _navigator;
  bool Function()? _canReview;
  Map<String, Object?>? _held;
  int _generation = 0;
  bool _busy = false, _again = false;

  void listen(
    GlobalKey<NavigatorState> navigator, {
    required bool Function() canReview,
  }) {
    _navigator = navigator;
    _canReview = canReview;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'received') review();
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => review());
    WidgetsBinding.instance.scheduleFrame();
  }

  void review({bool heldOnly = false}) {
    if (_canReview?.call() != true || (heldOnly && _held == null)) return;
    unawaited(_take());
  }

  Future<void> _take() async {
    _again = true;
    if (_busy) return;
    _busy = true;
    try {
      while (_again && _canReview?.call() == true) {
        _again = false;
        final context = _navigator?.currentContext;
        if (context == null || !context.mounted) return;
        await protect(context, () async {
          final generation = _generation;
          final data =
              _held ?? await _channel.invokeMapMethod<String, Object?>('take');
          if (data == null || generation != _generation) return;
          _held = data;
          final files = [
            for (final value in data['files'] as List? ?? const [])
              Map<String, String>.from(value as Map),
          ];
          final text = (data['text'] as String? ?? '').trim();
          final batch = data['batch'] as String?;
          if (!context.mounted || _canReview?.call() != true) return;
          final package =
              files.length == 1 && files.single['kind'] == 'package';
          final world = WorldScope.of(context);
          if (!package && !world.exists) {
            note(
              context,
              'Finish setting up your space to review shared items.',
            );
            return;
          }
          final owner = world.me;
          var finish = true;
          try {
            if (package) {
              await importBackup(context, source: files.single['path']!);
              return;
            }
            if (files.isEmpty && text.isEmpty) return;
            final memoryId = batch == null
                ? null
                : world.singleton('incoming-share-memory', batch);
            if (memoryId != null && world.entry(memoryId) != null) return;
            final imported = <String>[];
            var saved = false;
            try {
              for (final item in files) {
                imported.add(await world.vault.importFile(item['path']!));
              }
              if (!context.mounted ||
                  _canReview?.call() != true ||
                  world.me != owner) {
                finish = false;
                return;
              }
              final link = Uri.tryParse(text);
              final validLink =
                  link != null &&
                  {'https', 'http'}.contains(link.scheme) &&
                  link.host.isNotEmpty &&
                  link.userInfo.isEmpty &&
                  text.length <= 2048;
              final result = await page(
                context,
                memoryEditor(
                  id: memoryId,
                  initial: {
                    'title': validLink ? link.host : '',
                    'body': text,
                    if (validLink) 'url': text,
                    'media': imported,
                  },
                  personal: true,
                ),
              );
              saved = result != null;
            } finally {
              if (!saved) {
                for (final name in imported) {
                  final file = world.vault.file(name);
                  final thumbnail = world.vault.thumbnail(name);
                  if (await file.exists()) await file.delete();
                  if (await thumbnail.exists()) await thumbnail.delete();
                }
              }
            }
          } finally {
            if (finish && generation == _generation) {
              _held = null;
              if (batch != null) {
                await _channel.invokeMethod<void>('finish', batch);
                _again = true;
              } else {
                for (final item in files) {
                  final file = File(item['path']!);
                  if (await file.exists()) await file.delete();
                }
              }
            }
          }
        });
      }
    } finally {
      _busy = false;
    }
  }

  Future<void> clear() async {
    _generation++;
    _held = null;
    _again = false;
    if (_navigator == null) return;
    try {
      await _channel.invokeMethod<void>('clear');
    } catch (_) {
      // A share provider may have already removed its temporary files.
    }
  }

  void dispose() {
    if (_navigator == null) return;
    _navigator = null;
    _canReview = null;
    _channel.setMethodCallHandler(null);
  }
}
