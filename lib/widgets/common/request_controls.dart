import 'package:flutter/material.dart';

import '../../l10n/app_localizations.dart';
import '../../services/ai_requests.dart';

/// Only the owner of a send can expose a contextual stop button. Summaries
/// run in a separate service and are matched by room.
class RequestStop extends StatelessWidget {
  const RequestStop({super.key, this.owner, this.summaryRoom, this.type});
  final Object? owner;
  final int? summaryRoom;
  final String? type;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: AiRequests.instance,
    builder: (context, _) {
      final request =
          AiRequests.instance.active.where((r) {
            if (type != null && type != r.type) return false;
            if (summaryRoom != null) {
              return r.roomId == summaryRoom &&
                  const {'auto_summary', 'agent_summary'}.contains(r.type);
            }
            return identical(owner, r.owner);
          }).firstOrNull;
      return request == null
          ? const SizedBox.shrink()
          : IconButton(
            tooltip: AppLocalizations.of(context).aiRequestStop,
            onPressed: request.cancel,
            icon: const Icon(Icons.stop_circle_outlined),
          );
    },
  );
}

void showRequestError(
  BuildContext context,
  Object error,
  String message, {
  VoidCallback? retry,
}) {
  final l = AppLocalizations.of(context);
  final stopped = error is RequestCancelled;
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      content: Text(stopped ? l.aiRequestStopped : message),
      action:
          stopped || retry == null
              ? null
              : SnackBarAction(
                label: l.commonRetry,
                onPressed: () {
                  if (context.mounted) retry();
                },
              ),
    ),
  );
}
