import 'package:flutter/material.dart';

import '../../l10n/app_localizations.dart';
import '../../services/provider_retry_settings.dart';
import '../common/common_title_medium.dart';

class ProviderRetrySetting extends StatelessWidget {
  const ProviderRetrySetting({
    super.key,
    required this.count,
    required this.onStep,
  });

  final int count;
  // Account for multiple taps before the parent has rebuilt.
  final ValueChanged<int> onStep;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        CommonTitleMedium(text: l10n.customModelRetrySection),
        const SizedBox(height: 4),
        Text(
          l10n.apiKeyRetryDescription,
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: Text(
                l10n.customModelRetryCount,
                style: theme.textTheme.bodyMedium,
              ),
            ),
            IconButton(
              key: const ValueKey('retryCountDecrease'),
              icon: const Icon(Icons.remove_circle_outline),
              onPressed: count > 0 ? () => onStep(-1) : null,
            ),
            SizedBox(
              width: 32,
              child: Text(
                '$count',
                key: const ValueKey('retryCountValue'),
                textAlign: TextAlign.center,
                style: theme.textTheme.titleMedium,
              ),
            ),
            IconButton(
              key: const ValueKey('retryCountIncrease'),
              icon: const Icon(Icons.add_circle_outline),
              onPressed:
                  count < ProviderRetrySettings.maxRetries
                      ? () => onStep(1)
                      : null,
            ),
          ],
        ),
      ],
    );
  }
}
