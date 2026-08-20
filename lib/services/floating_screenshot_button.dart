import 'package:flutter/material.dart';

class FloatingScreenshotButton extends StatefulWidget {
  final VoidCallback onTap;

  const FloatingScreenshotButton({
    super.key,
    required this.onTap,
  });

  @override
  State<FloatingScreenshotButton> createState() =>
      _FloatingScreenshotButtonState();
}

class _FloatingScreenshotButtonState
    extends State<FloatingScreenshotButton> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      onEnter: (_) {
        setState(() {
          _hovered = true;
        });
      },
      onExit: (_) {
        setState(() {
          _hovered = false;
        });
      },
      child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          width: _hovered ? 58 : 52,
          height: _hovered ? 58 : 52,
          decoration: BoxDecoration(
            color: Colors.black.withValues(alpha: 0.82),
            shape: BoxShape.circle,
            border: Border.all(
              color: Colors.white.withValues(alpha: 0.18),
              width: 1,
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.35),
                blurRadius: 16,
                spreadRadius: 2,
              ),
            ],
          ),
          child: const Icon(
            Icons.camera_alt_rounded,
            color: Colors.white,
            size: 25,
          ),
        ),
      ),
    );
  }
}