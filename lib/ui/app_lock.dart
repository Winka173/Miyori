import 'package:material_ui/material_ui.dart';

import '../core/app_lock.dart';
import 'strings.dart';

class AppLockScope extends InheritedNotifier<AppLock> {
  const AppLockScope({super.key, required AppLock lock, required super.child})
    : super(notifier: lock);

  static AppLock? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AppLockScope>()?.notifier;
}

class PrivacyGate extends StatelessWidget {
  const PrivacyGate({super.key, required this.lock, required this.child});
  final AppLock lock;
  final Widget child;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: lock,
    child: child,
    builder: (context, navigator) {
      final covered = lock.coversContent;
      final strings = MiyoriStrings.of(context);
      final failure = lock.failure;
      return Stack(
        children: [
          Offstage(
            offstage: covered,
            child: ExcludeFocus(
              excluding: covered,
              child: TickerMode(enabled: !covered, child: navigator!),
            ),
          ),
          if (covered)
            Positioned.fill(
              child: Material(
                color: Theme.of(context).colorScheme.surface,
                child: SafeArea(
                  child: Center(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 28,
                        vertical: 24,
                      ),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 380),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            const Icon(Icons.lock_outline, size: 38),
                            const SizedBox(height: 20),
                            Text(
                              strings.lockedSpace,
                              textAlign: TextAlign.center,
                              style: Theme.of(context).textTheme.headlineMedium,
                            ),
                            if (lock.active) ...[
                              const SizedBox(height: 8),
                              Text(
                                strings.unlockInstruction,
                                textAlign: TextAlign.center,
                              ),
                              if (failure != null)
                                Padding(
                                  padding: const EdgeInsets.only(top: 12),
                                  child: Semantics(
                                    liveRegion: true,
                                    child: Text(
                                      strings.lockFailure(failure),
                                      textAlign: TextAlign.center,
                                    ),
                                  ),
                                ),
                              const SizedBox(height: 20),
                              FilledButton.icon(
                                icon: const Icon(Icons.lock_open_outlined),
                                onPressed: lock.busy
                                    ? null
                                    : () => lock.unlock(reason: strings.unlock),
                                label: Text(
                                  lock.busy
                                      ? strings.authenticating
                                      : strings.unlock,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      );
    },
  );
}
