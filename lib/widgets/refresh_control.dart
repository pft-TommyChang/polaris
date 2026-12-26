import 'dart:async';

import 'package:flutter/material.dart';

import '../issue_monitor.dart';

class RefreshControl extends StatefulWidget {
  const RefreshControl({
    super.key,
    required this.nextAutoRefresh,
    required this.refreshing,
    required this.onRefresh,
  });

  final DateTime? nextAutoRefresh;
  final bool refreshing;
  final VoidCallback onRefresh;

  @override
  State<RefreshControl> createState() => _RefreshControlState();
}

class _RefreshControlState extends State<RefreshControl> {
  late final Timer _ticker;

  @override
  void initState() {
    super.initState();
    _ticker = Timer.periodic(
      const Duration(seconds: 1),
      (_) => setState(() {}),
    );
  }

  @override
  void dispose() {
    _ticker.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final due = widget.nextAutoRefresh;
    final remaining = due?.difference(DateTime.now()) ?? IssueMonitor.interval;
    final fraction =
        (1 - remaining.inMilliseconds / IssueMonitor.interval.inMilliseconds)
            .clamp(0.0, 1.0);
    final time = due == null
        ? '—'
        : MaterialLocalizations.of(context).formatTimeOfDay(
            TimeOfDay.fromDateTime(due),
            alwaysUse24HourFormat: true,
          );
    final nextLabel = 'Next auto-refresh $time';

    return Tooltip(
      message:
          '$nextLabel · Every ${IssueMonitor.interval.inMinutes} min\nRefresh now (⌘R)',
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            time,
            semanticsLabel: nextLabel,
            style: theme.textTheme.labelSmall,
          ),
          const SizedBox(width: 6),
          SizedBox.square(
            dimension: 26,
            child: Stack(
              fit: StackFit.expand,
              children: [
                IconButton(
                  style: IconButton.styleFrom(
                    shape: const CircleBorder(),
                    padding: EdgeInsets.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  onPressed: widget.refreshing ? null : widget.onRefresh,
                  icon: widget.refreshing
                      ? const SizedBox.square(
                          dimension: 12,
                          child: CircularProgressIndicator(strokeWidth: 1.5),
                        )
                      : const Icon(Icons.refresh, size: 16),
                ),
                IgnorePointer(
                  child: CircularProgressIndicator(
                    value: fraction,
                    color: theme.colorScheme.primary,
                    backgroundColor: theme.colorScheme.outlineVariant,
                    strokeWidth: 1.5,
                    strokeAlign: CircularProgressIndicator.strokeAlignInside,
                    trackGap: 0,
                    strokeCap: StrokeCap.round,
                    semanticsLabel: 'Auto-refresh progress',
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
