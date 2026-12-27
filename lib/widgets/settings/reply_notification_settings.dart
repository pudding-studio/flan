import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../l10n/app_localizations.dart';
import '../../platform/reply_vibration.dart';
import '../../providers/sound_notification_provider.dart';

class ReplyNotificationSettings extends StatelessWidget {
  const ReplyNotificationSettings({super.key});

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SoundNotificationProvider>();
    final l10n = AppLocalizations.of(context);
    return Column(
      children: [
        SwitchListTile(
          secondary: const Icon(Icons.notifications_active_outlined),
          title: Text(l10n.settingsSoundOnAiReply),
          subtitle: Text(l10n.generationNotificationHint),
          value: settings.enabled,
          onChanged: settings.setEnabled,
        ),
        if (settings.enabled)
          _LevelControl(
            title: l10n.settingsReplyVolume,
            value: settings.volume,
            onChanged: settings.setVolume,
            preview: settings.previewSound,
            previewLabel: l10n.settingsPreviewSound,
            previewIcon: Icons.volume_up_outlined,
            error: l10n.settingsPreviewSoundFailed,
          ),
        SwitchListTile(
          secondary: const Icon(Icons.vibration),
          title: Text(l10n.settingsVibrateOnAiReply),
          value: settings.vibrationEnabled,
          onChanged: settings.setVibrationEnabled,
        ),
        if (settings.vibrationEnabled)
          FutureBuilder<VibrationControl>(
            future: settings.vibrationControl,
            builder: (context, snapshot) {
              final mode = snapshot.data;
              final duration = mode == VibrationControl.duration;
              return _LevelControl(
                title:
                    duration
                        ? l10n.settingsReplyDuration
                        : l10n.settingsReplyStrength,
                value: settings.vibrationStrength,
                onChanged: settings.setVibrationStrength,
                reset: () => settings.setVibrationStrength(null),
                preview:
                    mode == null || mode == VibrationControl.unavailable
                        ? null
                        : settings.previewVibration,
                previewLabel: l10n.settingsPreviewVibration,
                previewIcon: Icons.vibration,
                error: l10n.settingsPreviewVibrationFailed,
                hint: switch (mode) {
                  VibrationControl.duration =>
                    l10n.settingsVibrationDurationHint,
                  VibrationControl.fixed => l10n.settingsVibrationFixedHint,
                  VibrationControl.unavailable =>
                    l10n.settingsVibrationUnavailable,
                  _ => null,
                },
              );
            },
          ),
      ],
    );
  }
}

class _LevelControl extends StatelessWidget {
  const _LevelControl({
    required this.title,
    required this.value,
    required this.onChanged,
    required this.preview,
    required this.previewIcon,
    required this.previewLabel,
    required this.error,
    this.reset,
    this.hint,
  });

  final String title;
  final int? value;
  final ValueChanged<int> onChanged;
  final Future<bool> Function()? preview;
  final IconData previewIcon;
  final String previewLabel;
  final String error;
  final VoidCallback? reset;
  final String? hint;

  Future<void> _preview(BuildContext context) async {
    if (!await preview!() && context.mounted) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(error)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final label = value == null ? l10n.settingsVibrationDefault : '$value%';
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(32, 0, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsetsDirectional.only(start: 24, end: 8),
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              children: [
                Text(title, style: theme.textTheme.bodyMedium),
                Text(
                  label,
                  style: theme.textTheme.labelLarge?.copyWith(
                    color: theme.colorScheme.primary,
                  ),
                ),
              ],
            ),
          ),
          Row(
            children: [
              Expanded(
                child: Slider(
                  value: (value ?? 100).toDouble(),
                  max: 100,
                  divisions: 20,
                  label: label,
                  semanticFormatterCallback:
                      (v) =>
                          value == null && v == 100
                              ? '$title, $label'
                              : '$title, ${v.round()}%',
                  onChanged: (v) => onChanged(v.round()),
                  // Tapping the right endpoint can select 100% explicitly
                  // even when the default thumb was already there.
                  onChangeEnd:
                      value == null ? (v) => onChanged(v.round()) : null,
                ),
              ),
              if (reset != null)
                IconButton(
                  tooltip: l10n.settingsResetVibration,
                  onPressed: value == null ? null : reset,
                  icon: const Icon(Icons.restore),
                ),
              IconButton.filledTonal(
                tooltip: previewLabel,
                onPressed:
                    value == 0 || preview == null
                        ? null
                        : () => _preview(context),
                icon: Icon(previewIcon),
              ),
            ],
          ),
          if (hint != null)
            Padding(
              padding: const EdgeInsetsDirectional.only(start: 24, end: 8),
              child: Text(
                hint!,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
        ],
      ),
    );
  }
}
