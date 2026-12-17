import 'package:flutter/material.dart';

import '../store.dart';
import 'sync_card.dart';

bool _conflictShown = false;

/// أيقونة السحابة في الشريط العلوي: حالة المزامنة في لمحة.
class SyncBadge extends StatelessWidget {
  const SyncBadge({super.key, required this.store});
  final PosStore store;

  @override
  Widget build(BuildContext context) {
    final sync = store.sync;
    if (sync == null || store.user == null) return const SizedBox.shrink();
    return ListenableBuilder(
      listenable: sync,
      builder: (context, _) {
        final IconData icon;
        final Color color;
        final String tip;
        if (sync.conflict) {
          icon = Icons.warning_amber;
          color = Colors.red;
          tip = 'محتاج قرارك';
          if (!_conflictShown) {
            _conflictShown = true;
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (context.mounted) showConflictDialog(context, store);
            });
          }
        } else {
          _conflictShown = false;
          if (sync.waiting) {
            icon = Icons.hourglass_top;
            color = Colors.orange;
            tip = 'في انتظار المدير يشغّل أول جهاز';
          } else if (!sync.enabled) {
            icon = Icons.cloud_sync;
            color = sync.lastError == null ? Colors.amber : Colors.orange;
            tip = sync.lastError ?? 'المزامنة بتتجهز تلقائياً...';
          } else if (sync.lastError != null) {
            icon = Icons.cloud_off;
            color = Colors.orange;
            tip = sync.lastError!;
          } else if (sync.busy || sync.pending > 0) {
            icon = Icons.cloud_sync;
            color = Colors.amber;
            tip = 'بيزامن... (${sync.pending} مستنية الرفع)';
          } else {
            icon = Icons.cloud_done;
            color = Colors.green;
            tip = 'المزامنة شغالة';
          }
        }
        return IconButton(
          tooltip: tip,
          onPressed: () => showSyncStatusDialog(context, store),
          icon: Badge(
            isLabelVisible: sync.enabled && sync.pending > 0,
            label: Text('${sync.pending}'),
            child: Icon(icon, color: color),
          ),
        );
      },
    );
  }
}
