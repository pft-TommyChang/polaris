import 'package:flutter/material.dart';

/// Shows [message] as a small toast above the bottom bar; it fades out on
/// its own. A new toast replaces the one on screen.
void showToast(BuildContext context, String message) =>
    toaster(context)(message);

/// A [showToast] bound to [context]'s root overlay, for messages shown after
/// the page that asked for them has closed.
void Function(String message) toaster(BuildContext context) {
  final overlay = Overlay.of(context, rootOverlay: true);
  return (message) {
    _current?.remove();
    late final OverlayEntry entry;
    entry = OverlayEntry(
      builder: (_) => _Toast(
        message: message,
        onDone: () {
          if (_current == entry) _current = null;
          entry.remove();
        },
      ),
    );
    _current = entry;
    overlay.insert(entry);
  };
}

OverlayEntry? _current;

class _Toast extends StatefulWidget {
  const _Toast({required this.message, required this.onDone});

  final String message;
  final VoidCallback onDone;

  @override
  State<_Toast> createState() => _ToastState();
}

class _ToastState extends State<_Toast> with SingleTickerProviderStateMixin {
  // Fade in, hold, fade out: two seconds in all. Driven by the animation
  // rather than a timer so nothing is left pending when the toast is gone.
  late final _controller = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 2),
  )..forward().whenComplete(widget.onDone);

  late final _opacity = TweenSequence([
    TweenSequenceItem(tween: Tween(begin: 0.0, end: 1.0), weight: 1),
    TweenSequenceItem(tween: ConstantTween(1.0), weight: 8),
    TweenSequenceItem(tween: Tween(begin: 1.0, end: 0.0), weight: 1),
  ]).animate(_controller);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Positioned(
      left: 16,
      right: 16,
      // Clear of the 45 px bottom bar.
      bottom: 60,
      child: IgnorePointer(
        child: FadeTransition(
          opacity: _opacity,
          child: Center(
            child: Material(
              color: Colors.black87,
              shape: const StadiumBorder(),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 7,
                ),
                child: Text(
                  widget.message,
                  key: const ValueKey('toast'),
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.white, fontSize: 12),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
