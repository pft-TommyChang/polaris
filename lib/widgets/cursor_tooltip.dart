import 'dart:math' as math;

import 'package:flutter/material.dart';

class CursorTooltip extends StatefulWidget {
  const CursorTooltip({super.key, required this.message, required this.child});

  final String message;
  final Widget child;

  @override
  State<CursorTooltip> createState() => _CursorTooltipState();
}

class _CursorTooltipState extends State<CursorTooltip> {
  final _overlay = OverlayPortalController();
  final _pointer = ValueNotifier(Offset.zero);

  void _hide() {
    if (_overlay.isShowing) _overlay.hide();
  }

  @override
  void dispose() {
    _pointer.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return OverlayPortal(
      controller: _overlay,
      overlayChildBuilder: (context) {
        final overlayBox =
            Overlay.of(context).context.findRenderObject()! as RenderBox;
        return Positioned.fill(
          child: IgnorePointer(
            child: ExcludeSemantics(
              child: ValueListenableBuilder(
                valueListenable: _pointer,
                builder: (context, pointer, child) => CustomSingleChildLayout(
                  delegate: _CursorTooltipPosition(
                    overlayBox.globalToLocal(pointer),
                  ),
                  child: child,
                ),
                child: _TooltipBubble(message: widget.message),
              ),
            ),
          ),
        );
      },
      child: MouseRegion(
        onEnter: (event) {
          _pointer.value = event.position;
          _overlay.show();
        },
        onHover: (event) => _pointer.value = event.position,
        onExit: (_) => _hide(),
        child: Listener(
          onPointerDown: (_) => _hide(),
          child: Semantics(tooltip: widget.message, child: widget.child),
        ),
      ),
    );
  }
}

class _TooltipBubble extends StatelessWidget {
  const _TooltipBubble({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      color: theme.colorScheme.inverseSurface,
      borderRadius: BorderRadius.circular(4),
      elevation: 2,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
        child: Text(
          message,
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onInverseSurface,
          ),
        ),
      ),
    );
  }
}

class _CursorTooltipPosition extends SingleChildLayoutDelegate {
  const _CursorTooltipPosition(this.pointer);

  static const _margin = 8.0;
  static const _gap = 10.0;
  final Offset pointer;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) {
    return BoxConstraints.loose(
      Size(
        math.max(0.0, math.min(260.0, constraints.maxWidth - 2 * _margin)),
        math.max(0.0, constraints.maxHeight - 2 * _margin),
      ),
    );
  }

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    final maxX = math.max(_margin, size.width - childSize.width - _margin);
    final maxY = math.max(_margin, size.height - childSize.height - _margin);
    final right = pointer.dx + _gap;
    final above = pointer.dy - _gap - childSize.height;
    final x = right <= maxX ? right : pointer.dx - _gap - childSize.width;
    final y = above >= _margin ? above : pointer.dy + _gap;
    return Offset(x.clamp(_margin, maxX), y.clamp(_margin, maxY));
  }

  @override
  bool shouldRelayout(covariant _CursorTooltipPosition oldDelegate) =>
      pointer != oldDelegate.pointer;
}
