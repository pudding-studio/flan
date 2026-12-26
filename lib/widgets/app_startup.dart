import 'package:flutter/material.dart';

import '../l10n/app_localizations.dart';
import '../theme/app_theme.dart';

/// Keep the rest of the app out of the widget tree until storage is usable.
class AppStartup extends StatefulWidget {
  const AppStartup({super.key, required this.initialize, required this.child});

  final Future<void> Function() initialize;
  final Widget child;

  /// Restored records and images can reuse the previous database's IDs and
  /// file paths. Rebuild navigation and providers from the new storage.
  static void reloadAfterRestore(BuildContext context) {
    final startup = context.findAncestorStateOfType<_AppStartupState>();
    if (startup == null) return;
    imageCache.clear();
    imageCache.clearLiveImages();
    startup._reload();
  }

  @override
  State<AppStartup> createState() => _AppStartupState();
}

class _AppStartupState extends State<AppStartup> {
  late Future<void> _ready = Future.sync(widget.initialize);

  void _reload() {
    setState(() {
      _ready = Future.sync(widget.initialize);
    });
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<void>(
      future: _ready,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.done &&
            !snapshot.hasError) {
          return KeyedSubtree(key: ObjectKey(_ready), child: widget.child);
        }
        return MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: AppTheme.getTheme(
            seedColor: AppTheme.seedColor,
            brightness: MediaQuery.platformBrightnessOf(context),
          ),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: Scaffold(
            body: Center(
              child:
                  snapshot.connectionState != ConnectionState.done
                      ? const CircularProgressIndicator()
                      : Builder(builder: _retryMessage),
            ),
          ),
        );
      },
    );
  }

  Widget _retryMessage(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(l10n.startupStorageError, textAlign: TextAlign.center),
          const SizedBox(height: 16),
          FilledButton.icon(
            icon: const Icon(Icons.refresh),
            onPressed: _reload,
            label: Text(l10n.commonRetry),
          ),
        ],
      ),
    );
  }
}
