import 'dart:async';
import 'dart:io' show File;

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

import '../../l10n/app_localizations.dart';
import '../../utils/risu_media.dart';

/// Native playback uses an app-managed file. Web playback is restricted to
/// the verified bytes read from this character's database row.
class RisuMediaPlayer extends StatefulWidget {
  final RisuMedia item;
  const RisuMediaPlayer({super.key, required this.item});
  @override
  State<RisuMediaPlayer> createState() => _RisuMediaPlayerState();
}

class _RisuMediaPlayerState extends State<RisuMediaPlayer>
    with WidgetsBindingObserver {
  AudioPlayer? audio;
  VideoPlayerController? video;
  final subscriptions = <StreamSubscription<Object?>>[];
  bool busy = false, failed = false, playing = false, active = true;
  Duration position = Duration.zero, duration = Duration.zero;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    active = TickerMode.of(context);
    if (!active && playing) unawaited(_pause());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) unawaited(_pause());
  }

  void _refresh() {
    if (!mounted) return;
    final state = video?.value;
    setState(() {
      playing = state?.isPlaying ?? audio?.state == PlayerState.playing;
      if (state != null) {
        failed = state.hasError;
        position = state.position;
        duration = state.duration;
      }
    });
  }

  Future<void> _open() async {
    final item = widget.item;
    final path = kIsWeb ? null : item.path;
    final bytes = path == null ? await item.read() : null;
    if (!mounted) return;
    final mime = bytes == null ? null : cardMediaMime(bytes);
    if (path == null &&
        (mime == null || item.video != mime.startsWith('video/'))) {
      throw const FormatException();
    }
    if (item.video) {
      final controller =
          video =
              path != null
                  ? VideoPlayerController.file(File(path))
                  : VideoPlayerController.networkUrl(
                    Uri.dataFromBytes(bytes!, mimeType: mime!),
                  );
      controller.addListener(_refresh);
      await controller.initialize();
    } else {
      final player = audio = AudioPlayer();
      subscriptions.addAll([
        player.onPlayerStateChanged.listen((_) {
          _refresh();
        }),
        player.onDurationChanged.listen((d) {
          duration = d;
          _refresh();
        }),
        player.onPositionChanged.listen((p) {
          position = p;
          _refresh();
        }),
        player.onPlayerComplete.listen((_) {
          position = Duration.zero;
          _refresh();
        }),
      ]);
      await player.setReleaseMode(ReleaseMode.stop);
      if (!mounted) return;
      await player.setSource(
        path != null
            ? DeviceFileSource(path)
            : BytesSource(bytes!, mimeType: mime),
      );
    }
  }

  Future<void> _pause() async {
    try {
      await video?.pause();
      await audio?.pause();
    } catch (_) {
      if (mounted) setState(() => failed = true);
    }
  }

  Future<void> _toggle() async {
    if (busy || failed) return;
    setState(() => busy = true);
    try {
      if (playing) {
        await _pause();
      } else {
        if (video == null && audio == null) await _open();
        if (!mounted ||
            !active ||
            WidgetsBinding.instance.lifecycleState ==
                AppLifecycleState.paused) {
          return;
        }
        if (video != null) {
          await video!.play();
        } else {
          await audio?.resume();
        }
      }
    } catch (_) {
      if (mounted) setState(() => failed = true);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _seek(double value) async {
    final target = Duration(milliseconds: value.round());
    try {
      await video?.seekTo(target);
      await audio?.seek(target);
    } catch (_) {
      if (mounted) setState(() => failed = true);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    video?.removeListener(_refresh);
    for (final subscription in subscriptions) {
      unawaited(subscription.cancel());
    }
    unawaited(audio?.dispose());
    unawaited(video?.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final max = duration.inMilliseconds.toDouble();
    return Material(
      borderRadius: BorderRadius.circular(12),
      clipBehavior: Clip.antiAlias,
      color: Theme.of(context).colorScheme.surfaceContainerHigh,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (video?.value.isInitialized == true && !failed)
            AspectRatio(
              aspectRatio: video!.value.aspectRatio.clamp(0.55, 3.0),
              child: Center(
                child: AspectRatio(
                  aspectRatio: video!.value.aspectRatio,
                  child: VideoPlayer(video!),
                ),
              ),
            ),
          Row(
            children: [
              if (failed)
                const Padding(
                  padding: EdgeInsets.all(10),
                  child: Icon(Icons.error_outline),
                )
              else
                IconButton(
                  tooltip: playing ? l.risuPause : l.risuPlay,
                  onPressed: busy ? null : _toggle,
                  icon:
                      busy
                          ? const SizedBox.square(
                            dimension: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                          : Icon(
                            playing
                                ? Icons.pause
                                : widget.item.video
                                ? Icons.play_circle
                                : Icons.play_arrow,
                          ),
                ),
              Expanded(
                child: Text(
                  failed ? l.risuMediaFailed : widget.item.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
              ),
              const SizedBox(width: 8),
            ],
          ),
          if (max > 0 && !failed)
            Slider(
              max: max,
              value: position.inMilliseconds.toDouble().clamp(0.0, max),
              onChanged:
                  (v) => setState(
                    () => position = Duration(milliseconds: v.round()),
                  ),
              onChangeEnd: _seek,
            ),
        ],
      ),
    );
  }
}
