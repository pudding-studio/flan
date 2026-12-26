import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../l10n/app_localizations.dart';
import '../../models/chat/chat_model.dart';
import '../../models/chat/unified_model.dart';
import '../../providers/chat_model_provider.dart';
import '../../screens/settings/api_key_screen.dart';
import '../../widgets/common/common_appbar.dart';
import '../../widgets/common/common_title_medium.dart';
import 'custom_model_screen.dart';

class ChatModelScreen extends StatelessWidget {
  const ChatModelScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: CommonAppBar(
          title: l10n.chatModelTitle,
          actions: [
            CommonAppBarIconButton(
              icon: Icons.add,
              onPressed: () {
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (context) => const CustomModelScreen(),
                  ),
                );
              },
            ),
          ],
          bottom: TabBar(
            tabs: [
              Tab(text: l10n.chatModelTabMain),
              Tab(text: l10n.chatModelTabSub),
            ],
          ),
        ),
        body: const TabBarView(
          children: [
            _ModelTab(isSubModel: false),
            _ModelTab(isSubModel: true),
          ],
        ),
      ),
    );
  }
}

class _ModelTab extends StatelessWidget {
  final bool isSubModel;
  const _ModelTab({required this.isSubModel});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Consumer<ChatModelSettingsProvider>(
      builder: (context, provider, child) {
        final currentProvider = isSubModel
            ? provider.subProvider
            : provider.selectedProvider;
        final currentCustomProviderId = isSubModel
            ? provider.subCustomProviderId
            : provider.selectedCustomProviderId;
        final currentModel = isSubModel
            ? provider.subModel
            : provider.selectedModel;
        final availableModels = isSubModel
            ? provider.availableSubModels
            : provider.availableModels;

        final dropdownItems = <DropdownMenuItem<String>>[];
        for (final p in ChatModelProvider.values) {
          if (p == ChatModelProvider.custom) continue;
          dropdownItems.add(DropdownMenuItem(
            value: p.name,
            child: Text(p.displayName),
          ));
        }
        for (final cp in provider.customProviders) {
          dropdownItems.add(DropdownMenuItem(
            enabled: provider.getModelsByProvider(cp.id).isNotEmpty,
            value: 'custom:${cp.id}',
            child: Text(cp.name),
          ));
        }

        final selectedKey = currentProvider == ChatModelProvider.custom
            && currentCustomProviderId != null
            ? 'custom:$currentCustomProviderId'
            : currentProvider.name;

        // Determine API key type for current provider
        final apiKeyType = _getApiKeyType(currentProvider);

        return ListView(
          children: [
            if (isSubModel)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                child: Text(
                  l10n.chatModelSubInfo,
                  style: const TextStyle(fontSize: 12, color: Colors.grey),
                ),
              ),
            _buildSectionHeader(context, l10n.chatModelProviderSection),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: DropdownButton<String>(
                value: dropdownItems.any((i) => i.value == selectedKey)
                    ? selectedKey
                    : null,
                hint: Text(l10n.autoSummaryNoModel),
                isExpanded: true,
                underline: const SizedBox(),
                borderRadius: BorderRadius.circular(16),
                items: dropdownItems,
                onChanged: (value) {
                  if (value == null) return;
                  if (value.startsWith('custom:')) {
                    final cpId = value.substring(7);
                    if (isSubModel) {
                      provider.setSubCustomProviderSelection(cpId);
                    } else {
                      provider.setCustomProviderSelection(cpId);
                    }
                  } else {
                    final p = ChatModelProvider.values.firstWhere(
                      (e) => e.name == value,
                      orElse: () => ChatModelProvider.googleAIStudio,
                    );
                    if (isSubModel) {
                      provider.setSubProvider(p);
                    } else {
                      provider.setProvider(p);
                    }
                  }
                },
              ),
            ),
            const Divider(),
            _buildSectionHeader(context, l10n.chatModelUsedModelSection),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: DropdownButton<UnifiedModel>(
                value: availableModels.contains(currentModel) &&
                        !(isSubModel ? provider.hasSubLoadFailed : provider.hasPrimaryLoadFailed)
                    ? currentModel
                    : null,
                hint: Text(l10n.autoSummaryNoModel),
                isExpanded: true,
                underline: const SizedBox(),
                borderRadius: BorderRadius.circular(16),
                items: availableModels
                    .map((m) => DropdownMenuItem(
                          value: m,
                          child: Text(
                            m.displayName,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ))
                    .toList(),
                onChanged: (value) {
                  if (value != null) {
                    if (isSubModel) {
                      provider.setSubModel(value);
                    } else {
                      provider.setModel(value);
                    }
                  }
                },
              ),
            ),
            if (currentModel.isCustom) ...[
              const Divider(),
              _buildSectionHeader(context, l10n.chatModelInfoSection),
              _buildInfoTile(context, 'API', currentModel.apiFormat.displayName),
              if (currentModel.baseUrl != null)
                _buildInfoTile(context, 'Base URL', currentModel.baseUrl!),
              _buildInfoTile(context, 'Model ID', currentModel.modelId),
            ],
            if (provider.customModels.isNotEmpty) ...[
              const Divider(),
              _buildSectionHeader(context, l10n.chatModelManagement),
              ListTile(
                leading: const Icon(Icons.settings),
                title: Text(l10n.chatModelManagement),
                trailing: const Icon(Icons.chevron_right),
                onTap: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (context) => const CustomModelScreen(),
                    ),
                  );
                },
              ),
            ],
            // API key management section (only for built-in providers)
            if (apiKeyType != null) ...[
              const Divider(),
              Padding(
                padding: const EdgeInsets.all(16),
                child: ApiKeySection(type: apiKeyType),
              ),
            ],
          ],
        );
      },
    );
  }

  ApiKeyType? _getApiKeyType(ChatModelProvider provider) {
    switch (provider) {
      case ChatModelProvider.googleAIStudio:
        return ApiKeyType.googleAiStudio;
      case ChatModelProvider.vertexAi:
        return ApiKeyType.vertexAi;
      case ChatModelProvider.openai:
        return ApiKeyType.openai;
      case ChatModelProvider.anthropic:
        return ApiKeyType.anthropic;
      case ChatModelProvider.custom:
        return null;
    }
  }

  Widget _buildSectionHeader(BuildContext context, String title) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
      child: CommonTitleMedium(text: title),
    );
  }

  Widget _buildInfoTile(BuildContext context, String label, String value) {
    return ListTile(
      dense: true,
      title: Text(label, style: Theme.of(context).textTheme.bodySmall),
      subtitle: Text(
        value,
        style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
        overflow: TextOverflow.ellipsis,
      ),
    );
  }
}
