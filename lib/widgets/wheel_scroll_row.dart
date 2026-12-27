import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

/// A one-line horizontal scroller a mouse can move: the wheel scrolls it
/// sideways (only while it overflows, so the card list still scrolls
/// otherwise), and it can be dragged with the mouse.
class WheelScrollRow extends StatefulWidget {
  const WheelScrollRow({super.key, required this.child});

  final Widget child;

  @override
  State<WheelScrollRow> createState() => _WheelScrollRowState();
}

class _WheelScrollRowState extends State<WheelScrollRow> {
  final _controller = ScrollController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _onPointerSignal(PointerSignalEvent event) {
    if (event is! PointerScrollEvent || !_controller.hasClients) return;
    final position = _controller.position;
    if (position.maxScrollExtent <= 0) return;
    // Claim the wheel before the card list behind this row does.
    GestureBinding.instance.pointerSignalResolver.register(event, (event) {
      final delta = (event as PointerScrollEvent).scrollDelta;
      final step = delta.dx != 0 ? delta.dx : delta.dy;
      position.jumpTo(
        math.min(
          math.max(position.pixels + step, position.minScrollExtent),
          position.maxScrollExtent,
        ),
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      onPointerSignal: _onPointerSignal,
      child: ScrollConfiguration(
        behavior: ScrollConfiguration.of(context).copyWith(
          dragDevices: {...PointerDeviceKind.values},
          scrollbars: false,
        ),
        child: SingleChildScrollView(
          controller: _controller,
          scrollDirection: Axis.horizontal,
          child: widget.child,
        ),
      ),
    );
  }
}
