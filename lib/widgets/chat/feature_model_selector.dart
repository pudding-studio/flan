import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../l10n/app_localizations.dart';
import '../../models/chat/model_preset.dart';
import '../../models/chat/unified_model.dart';
import '../../providers/chat_model_provider.dart';
import '../common/common_dropdown_button.dart';
import '../common/common_setting_row.dart';

/// Both dropdowns are derived from a feature's own saved ID. They only
/// read the shared catalog, never the primary/sub model setters.
class FeatureModelSelector extends StatelessWidget {
  final String? modelId;
  final String providerLabel;
  final String modelLabel;
  final ValueChanged<UnifiedModel> onChanged;

  const FeatureModelSelector({
    super.key,
    required this.modelId,
    required this.providerLabel,
    required this.modelLabel,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final catalog = context.watch<ChatModelSettingsProvider>();
    final id =
        modelId ?? catalog.unresolvedPrimaryModelId ?? catalog.selectedModel.id;
    final current = catalog.findModel(id);
    final options = ProviderOption.buildOptions(catalog.customProviders);
    List<UnifiedModel> models(ProviderOption option) =>
        option.isCustom
            ? UnifiedModel.getByCustomProvider(
              option.customProviderId!,
              catalog.customModels,
              catalog.customProviders,
            )
            : UnifiedModel.getByProvider(option.builtInProvider!, const []);

    final available =
        options
            .where(
              (option) =>
                  !option.isCustom ||
                  catalog
                      .getModelsByProvider(option.customProviderId!)
                      .isNotEmpty,
            )
            .toList();
    final selected =
        available
            .where(
              (option) =>
                  option.isCustom
                      ? catalog
                          .getModelsByProvider(option.customProviderId!)
                          .any((model) => 'custom:${model.id}' == id)
                      : option.builtInProvider == current?.provider,
            )
            .firstOrNull;
    final choices = selected == null ? <UnifiedModel>[] : models(selected);
    return Column(
      children: [
        CommonSettingRow(
          label: providerLabel,
          child: CommonDropdownButton<ProviderOption>(
            value: selected,
            items: available,
            onChanged: (option) {
              if (option == null || option == selected) return;
              final first = models(option).firstOrNull;
              if (first != null) onChanged(first);
            },
            labelBuilder: (option) => option.displayName,
            size: CommonDropdownButtonSize.xsmall,
          ),
        ),
        const SizedBox(height: 8),
        CommonSettingRow(
          label: modelLabel,
          child: CommonDropdownButton<UnifiedModel>(
            value: current,
            items: choices,
            hintText: AppLocalizations.of(context).autoSummaryNoModel,
            onChanged: (model) {
              if (model != null) onChanged(model);
            },
            labelBuilder: (model) => model.displayName,
            size: CommonDropdownButtonSize.xsmall,
          ),
        ),
      ],
    );
  }
}
