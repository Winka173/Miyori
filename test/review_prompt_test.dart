import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:miyori/core/review_prompt.dart';
import 'package:miyori/core/storage.dart';

class _MemoryVault implements Vault {
  final Map<String, Object?> kept = {};

  @override
  Future<T> setting<T>(String name, T fallback) async =>
      (kept[name] ?? fallback) as T;

  @override
  Future<void> commit({
    Iterable<dynamic> entries = const [],
    Iterable<dynamic> conflicts = const [],
    Map<String, Object> settings = const {},
    bool clearEntries = false,
    bool clearSettings = false,
    Iterable<String> deleteSettings = const [],
    Iterable<String> deleteEntries = const [],
    Iterable<String> clearConflicts = const [],
  }) async => kept.addAll(settings);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final first = DateTime(2027);

  test('three good moments on the third day, then not for 120 days', () {
    bool due(Duration after, int moments, [DateTime? last]) => ReviewPrompt.due(
      now: first.add(after),
      first: first,
      moments: moments,
      lastAsk: last,
    );
    expect(due(const Duration(hours: 47), 9), isFalse);
    expect(due(const Duration(days: 2), 2), isFalse);
    expect(due(const Duration(days: 2), 3), isTrue);
    expect(due(const Duration(days: 121), 9, first), isTrue);
    expect(due(const Duration(days: 119), 9, first), isFalse);
  });

  test('on Windows the Microsoft Store asks; offline waits a week', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    var asked = 0;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('miyori/store'), (
          call,
        ) async {
          expect(call.method, 'review');
          asked++;
          return 'offline';
        });
    final vault = _MemoryVault();
    Future<void> on(int day) =>
        ReviewPrompt.moment(vault, now: first.add(Duration(days: day)));
    await on(0);
    await on(0);
    expect(asked, 0);
    await on(2);
    expect(asked, 1);
    await on(8);
    expect(asked, 1);
    await on(9);
    expect(asked, 2);
  });
}
