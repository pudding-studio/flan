import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:flan/constants/reply_notification_keys.dart';
import 'package:flan/l10n/app_localizations.dart';
import 'package:flan/platform/reply_vibration.dart';
import 'package:flan/providers/sound_notification_provider.dart';
import 'package:flan/services/backup/backup_preferences.dart';
import 'package:flan/services/reply_notification_service.dart';
import 'package:flan/widgets/settings/reply_notification_settings.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Player extends Fake implements AudioPlayer {
  final volumes = <double?>[];
  final sources = <Source>[];
  int stops = 0;
  bool broken = false;
  bool disposed = false;

  @override
  Future<void> stop() async {
    stops++;
  }

  @override
  Future<void> play(
    Source source, {
    double? volume,
    double? balance,
    AudioContext? ctx,
    Duration? position,
    PlayerMode? mode,
  }) async {
    if (broken) throw StateError('Failed to play');
    volumes.add(volume);
    sources.add(source);
  }

  @override
  Future<void> dispose() async {
    disposed = true;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _Player player;
  late List<(int, int)> pulses;
  late int audioStarts;
  late int detections;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    player = _Player();
    pulses = [];
    audioStarts = detections = 0;
  });

  SoundNotificationProvider createProvider({
    VibrationControl mode = VibrationControl.amplitude,
    bool failVibration = false,
  }) {
    final provider = SoundNotificationProvider(
      service: ReplyNotificationService(
        createPlayer: () {
          audioStarts++;
          return player;
        },
        detectControl: () async {
          detections++;
          return mode;
        },
        pulse: (duration, amplitude) async {
          if (failVibration) throw StateError('Failed to vibrate');
          pulses.add((duration, amplitude));
        },
      ),
    );
    addTearDown(provider.dispose);
    return provider;
  }

  test(
    'disabled by default, with no audio or haptics initialization',
    () async {
      final settings = createProvider();
      await settings.notifyReply();
      expect(settings.enabled, isFalse);
      expect(settings.vibrationEnabled, isFalse);
      expect(audioStarts, 0);
      expect(detections, 0);
    },
  );

  test(
    'first reply loads legacy switches and retains the device pulse',
    () async {
      SharedPreferences.setMockInitialValues({
        'sound_notification_on_ai_reply': true,
        'vibration_notification_on_ai_reply': true,
      });
      final settings = createProvider();
      await settings.notifyReply();
      expect(player.volumes, [1.0]);
      expect(
        (player.sources.single as AssetSource).path,
        'sounds/notification.wav',
      );
      expect(pulses, [(250, -1)]);
      await settings.setVibrationStrength(100);
      await settings.notifyReply();
      expect(pulses.last, (250, 255));
      await settings.setVibrationStrength(null);
      await settings.notifyReply();
      expect(pulses.last, (250, -1));
      expect(audioStarts, 1);
      expect(detections, 1);
      expect(player.stops, 3);
    },
  );

  test(
    'each channel remembers its own level across toggles and restarts',
    () async {
      final settings = createProvider();
      await settings.setEnabled(true);
      await settings.setVibrationEnabled(true);
      await settings.setVolume(35);
      await settings.setVibrationStrength(50);
      await settings.setEnabled(false);
      await settings.notifyReply();
      expect(pulses, [(250, 128)]);
      expect(player.volumes, isEmpty);
      await settings.setVibrationEnabled(false);
      await settings.setEnabled(true);
      await settings.notifyReply();
      expect(player.volumes, [0.35]);
      expect(pulses, hasLength(1));
      await settings.setVibrationEnabled(true);
      final reloaded = createProvider();
      await reloaded.notifyReply();
      expect(player.volumes, [0.35, 0.35]);
      expect(pulses, [(250, 128), (250, 128)]);
    },
  );

  test('clamps levels and skips muted outputs including previews', () async {
    final settings = createProvider();
    await settings.setEnabled(true);
    await settings.setVibrationEnabled(true);
    await settings.setVolume(-5);
    await settings.setVibrationStrength(0);
    await settings.notifyReply();
    expect(await settings.previewSound(), isFalse);
    expect(await settings.previewVibration(), isFalse);
    expect(audioStarts, 0);
    expect(detections, 0);
    await settings.setVolume(110);
    await settings.notifyReply();
    expect(player.volumes, [1.0]);
    expect(pulses, isEmpty);
    await settings.setVolume(0);
    await settings.setVibrationStrength(200);
    await settings.notifyReply();
    expect(pulses, [(250, 255)]);
    expect(player.volumes, [1.0]);
  });

  test('uses a shorter pulse only when amplitude control is missing', () async {
    for (final mode in VibrationControl.values) {
      final settings = createProvider(mode: mode);
      await settings.setVibrationStrength(40);
      expect(
        await settings.previewVibration(),
        mode != VibrationControl.unavailable,
      );
    }
    expect(pulses, [(250, 102), (100, -1), (250, -1)]);
  });

  test('a failed preview or reply still allows the other channel', () async {
    final settings = createProvider();
    await settings.setEnabled(true);
    await settings.setVibrationEnabled(true);
    player.broken = true;
    await settings.notifyReply();
    expect(await settings.previewSound(), isFalse);
    expect(pulses, [(250, -1)]);
    player.broken = false;
    final brokenVibrator = createProvider(failVibration: true);
    await brokenVibrator.notifyReply();
    expect(await brokenVibrator.previewVibration(), isFalse);
    expect(player.volumes, [1.0]);
  });

  test(
    'disposing while detecting vibration cancels the pending pulse',
    () async {
      final control = Completer<VibrationControl>();
      final service = ReplyNotificationService(
        createPlayer: () => player,
        detectControl: () => control.future,
        pulse: (d, a) async => pulses.add((d, a)),
      );
      await service.playSound(40);
      final pending = service.playVibration(30);
      await service.dispose();
      control.complete(VibrationControl.amplitude);
      expect(await pending, isFalse);
      expect(player.disposed, isTrue);
      expect(pulses, isEmpty);
    },
  );

  for (final native in [true, false]) {
    test(
      'backs up and validates switches and levels (native: $native)',
      () async {
        final settings = createProvider();
        await settings.setEnabled(true);
        await settings.setVibrationEnabled(true);
        await settings.setVolume(0);
        await settings.setVibrationStrength(65);
        final copy = await BackupPreferences.snapshot(native: native);
        expect(copy, {
          ReplyNotificationKeys.soundEnabled: true,
          ReplyNotificationKeys.vibrationEnabled: true,
          ReplyNotificationKeys.volume: 0,
          ReplyNotificationKeys.strength: 65,
        });
        SharedPreferences.setMockInitialValues({});
        await BackupPreferences.restore(copy, (apply) => apply());
        final restored = createProvider();
        await restored.notifyReply();
        expect(restored.enabled, isTrue);
        expect(player.volumes, isEmpty);
        expect(pulses, [(250, 166)]);
        for (final value in [-1, 101, '30', 1.5]) {
          expect(
            () => BackupPreferences.validate({
              ...copy,
              ReplyNotificationKeys.strength: value,
            }, native: native),
            throwsFormatException,
          );
        }
      },
    );
  }

  Future<void> showControls(
    WidgetTester tester,
    SoundNotificationProvider settings, {
    String locale = 'ko',
    double scale = 1,
  }) async {
    await tester.binding.setSurfaceSize(const Size(320, 760));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        locale: Locale(locale),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: ChangeNotifierProvider.value(
          value: settings,
          child: Scaffold(
            body: MediaQuery(
              data: MediaQueryData(textScaler: TextScaler.linear(scale)),
              child: ListView(children: const [ReplyNotificationSettings()]),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('malformed local settings cannot break the settings page', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({
      ReplyNotificationKeys.soundEnabled: true,
      ReplyNotificationKeys.vibrationEnabled: 'true',
      ReplyNotificationKeys.volume: -10,
      ReplyNotificationKeys.strength: 'invalid',
    });
    final settings = createProvider();
    await showControls(tester, settings);
    expect(find.text('0%'), findsOneWidget);
    expect(settings.vibrationEnabled, isFalse);
    await tester.tap(find.text('AI 답장 진동 알림'));
    await tester.pumpAndSettle();
    expect(find.text('기기 기본값'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'the two sliders and preview buttons use the same levels as replies',
    (tester) async {
      final settings = createProvider();
      await showControls(tester, settings);
      expect(find.byType(Slider), findsNothing);
      await tester.tap(find.text('AI 답장 소리 알림'));
      await tester.pumpAndSettle();
      expect(find.byType(Slider), findsOneWidget);
      await tester.tap(find.text('AI 답장 진동 알림'));
      await tester.pumpAndSettle();
      expect(find.byType(Slider), findsNWidgets(2));
      expect(find.text('기기 기본값'), findsOneWidget);
      await tester.tap(find.byType(Slider).first);
      await tester.tap(find.byType(Slider).last);
      await tester.pumpAndSettle();
      expect(find.text('50%'), findsNWidgets(2));
      expect(player.volumes, isEmpty);
      expect(pulses, isEmpty);
      await tester.tap(find.byTooltip('알림음 미리 듣기'));
      await tester.pumpAndSettle();
      expect(player.volumes, [0.5]);
      expect(pulses, isEmpty);
      await tester.tap(find.byTooltip('진동 테스트'));
      await tester.pumpAndSettle();
      expect(pulses, [(250, 128)]);
      await settings.notifyReply();
      expect(player.volumes, [0.5, 0.5]);
      expect(pulses, [(250, 128), (250, 128)]);
      await tester.tap(find.byTooltip('기기 기본 진동으로 재설정'));
      await tester.pumpAndSettle();
      expect(settings.vibrationStrength, isNull);
      expect(find.text('기기 기본값'), findsOneWidget);
      final end = tester.getRect(find.byType(Slider).last).centerRight;
      await tester.tapAt(end - const Offset(8, 0));
      await tester.pumpAndSettle();
      expect(settings.vibrationStrength, 100);
      await settings.setVolume(0);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('알림음 미리 듣기'));
      await tester.pumpAndSettle();
      expect(player.volumes, hasLength(2));
    },
  );

  testWidgets(
    'unsupported devices explain the limitation, preview failures are visible',
    (tester) async {
      final settings = createProvider(mode: VibrationControl.unavailable);
      await settings.setEnabled(true);
      await settings.setVibrationEnabled(true);
      await showControls(tester, settings);
      expect(find.text('이 기기에서는 진동을 사용할 수 없습니다.'), findsOneWidget);
      await tester.tap(find.byTooltip('진동 테스트'));
      await tester.pumpAndSettle();
      expect(pulses, isEmpty);
      player.broken = true;
      await tester.tap(find.byTooltip('알림음 미리 듣기'));
      await tester.pumpAndSettle();
      expect(find.text('알림음을 재생할 수 없습니다.'), findsOneWidget);
    },
  );

  for (final lang in ['ko', 'en', 'ja']) {
    testWidgets(
      'duration fallback fits a narrow layout with large text ($lang)',
      (tester) async {
        final settings = createProvider(mode: VibrationControl.duration);
        await settings.setEnabled(true);
        await settings.setVibrationEnabled(true);
        await showControls(tester, settings, locale: lang, scale: 1.8);
        final l10n = AppLocalizations.of(
          tester.element(find.byType(ReplyNotificationSettings)),
        );
        expect(find.text(l10n.settingsReplyDuration), findsOneWidget);
        expect(find.text(l10n.settingsVibrationDurationHint), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }

  test('platform detection works without an installed vibrator', () async {
    final service = ReplyNotificationService();
    addTearDown(service.dispose);
    final control = await service.vibrationControl;
    if (kIsWeb) {
      expect(
        control,
        anyOf(VibrationControl.unavailable, VibrationControl.duration),
      );
    } else {
      expect(control, VibrationControl.unavailable);
      expect(await service.playVibration(100), isFalse);
    }
  });
}
