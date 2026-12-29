import 'dart:async';

import 'package:flutter/material.dart';

class RefreshControl extends StatefulWidget {
  const RefreshControl({
    super.key,
    required this.nextAutoRefresh,
    required this.interval,
    required this.lastRefresh,
    required this.refreshing,
    required this.onRefresh,
  });

  final DateTime? nextAutoRefresh;

  /// Auto-refresh period; `null` when auto-refresh is off (empty ring).
  final Duration? interval;

  /// When the issues were last fully updated (for screen readers; the
  /// footer shows it too).
  final DateTime? lastRefresh;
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
    final interval = widget.interval;
    final left = due?.difference(DateTime.now());
    // The ring fills with the time gone by, once a second: a sliver just
    // after a refresh, full when the next one is due.
    final fraction = interval == null || left == null
        ? 0.0
        : (1 - left.inMilliseconds / interval.inMilliseconds).clamp(0.0, 1.0);
    String format(DateTime? time) => time == null
        ? '—'
        : MaterialLocalizations.of(context).formatTimeOfDay(
            TimeOfDay.fromDateTime(time),
            alwaysUse24HourFormat: true,
          );
    final time = format(widget.lastRefresh);
    final updatedLabel = 'Last updated $time';

    // Described for screen readers only; no hover popup.
    return Semantics(
      tooltip: interval == null
          ? '$updatedLabel · Auto-refresh off\nRefresh now (⌘R)'
          : '$updatedLabel · Next auto-refresh ${format(due)}'
                ' · Every ${interval.inMinutes} min\nRefresh now (⌘R)',
      child: SizedBox.square(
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
    );
  }
}
