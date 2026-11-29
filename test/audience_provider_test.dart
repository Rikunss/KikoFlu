import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:kikoeru_flutter/src/models/audience_mode.dart';
import 'package:kikoeru_flutter/src/providers/audience_provider.dart';
import 'package:kikoeru_flutter/src/services/audience_mode_store.dart';

class MemoryModeStore extends AudienceModeStore {
  AudienceMode saved = AudienceMode.general;
  Completer<AudienceMode>? pendingRead;
  bool failWrite = false;

  @override
  Future<AudienceMode> read() async =>
      pendingRead == null ? saved : await pendingRead!.future;

  @override
  Future<void> write(AudienceMode mode) async {
    if (failWrite) throw StateError('Storage unavailable');
    saved = mode;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('invalid saved mode defaults to General', () async {
    SharedPreferences.setMockInitialValues({'audience_mode_v1': 'invalid'});
    expect(await AudienceModeStore().read(), AudienceMode.general);
  });

  test('persisted R18 selection survives a new store instance', () async {
    SharedPreferences.setMockInitialValues({});
    await AudienceModeStore().write(AudienceMode.r18);
    expect(await AudienceModeStore().read(), AudienceMode.r18);
  });

  test('late initialization does not overwrite the user choice', () async {
    final store = MemoryModeStore()..pendingRead = Completer<AudienceMode>();
    final applied = <AudienceMode>[];
    final notifier = AudienceNotifier(
      store: store,
      applyRuntimeMode: (mode) async => applied.add(mode),
    );
    addTearDown(notifier.dispose);
    final initializing = notifier.initialize();
    await notifier.setMode(AudienceMode.general);
    store.pendingRead!.complete(AudienceMode.r18);
    await initializing;
    expect(notifier.state.mode, AudienceMode.general);
    expect(notifier.state.ready, isTrue);
    expect(applied, [AudienceMode.general]);
  });

  test('content stays gated until runtime enforcement finishes', () async {
    final enforcement = Completer<void>();
    final notifier = AudienceNotifier(
      store: MemoryModeStore(),
      applyRuntimeMode: (_) => enforcement.future,
    );
    addTearDown(notifier.dispose);
    final switching = notifier.setMode(AudienceMode.r18);
    expect(notifier.state.switching, isTrue);
    expect(notifier.state.ready, isFalse);
    enforcement.complete();
    await switching;
    expect(notifier.state.ready, isTrue);
    expect(notifier.state.switching, isFalse);
    expect(notifier.state.mode, AudienceMode.r18);
  });

  test(
    'failed save reports an error without reopening restricted content',
    () async {
      final store = MemoryModeStore()..saved = AudienceMode.r18;
      final applied = <AudienceMode>[];
      final notifier = AudienceNotifier(
        store: store,
        applyRuntimeMode: (mode) async => applied.add(mode),
      );
      addTearDown(notifier.dispose);
      await notifier.initialize();
      store.failWrite = true;
      await notifier.setMode(AudienceMode.general);
      expect(notifier.state.mode, AudienceMode.general);
      expect(notifier.state.ready, isTrue);
      expect(notifier.state.error, isNotNull);
      expect(applied.last, AudienceMode.general);
    },
  );

  test('failed runtime enforcement keeps content inaccessible', () async {
    final notifier = AudienceNotifier(
      store: MemoryModeStore(),
      applyRuntimeMode: (_) async => throw StateError('Player unavailable'),
    );
    addTearDown(notifier.dispose);
    await notifier.setMode(AudienceMode.general);
    expect(notifier.state.ready, isFalse);
    expect(notifier.state.error, isNotNull);
  });

  test(
    'retry keeps requested General mode after failure with persisted R18',
    () async {
      final store = MemoryModeStore()..saved = AudienceMode.r18;
      var fail = true;
      final notifier = AudienceNotifier(
        store: store,
        applyRuntimeMode: (_) async {
          if (fail) throw StateError('Transient failure');
        },
      );
      addTearDown(notifier.dispose);
      await notifier.setMode(AudienceMode.general);
      expect(store.saved, AudienceMode.r18);
      fail = false;
      await notifier.retry();
      expect(notifier.state.mode, AudienceMode.general);
      expect(notifier.state.ready, isTrue);
      expect(store.saved, AudienceMode.general);
    },
  );

  test(
    'rapid choices serialize runtime changes and newest choice wins',
    () async {
      final firstStarted = Completer<void>();
      final firstFinished = Completer<void>();
      final applied = <AudienceMode>[];
      final notifier = AudienceNotifier(
        store: MemoryModeStore(),
        applyRuntimeMode: (mode) async {
          applied.add(mode);
          if (mode == AudienceMode.r18) {
            firstStarted.complete();
            await firstFinished.future;
          }
        },
      );
      addTearDown(notifier.dispose);
      final first = notifier.setMode(AudienceMode.r18);
      await firstStarted.future;
      final last = notifier.setMode(AudienceMode.general);
      expect(notifier.state.switching, isTrue);
      firstFinished.complete();
      await Future.wait([first, last]);
      expect(applied, [AudienceMode.r18, AudienceMode.general]);
      expect(notifier.state.mode, AudienceMode.general);
      expect(notifier.state.ready, isTrue);
    },
  );
}
