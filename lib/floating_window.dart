
import 'dart:convert';
import 'dart:ui' as ui;

import 'package:desktop_multi_window/desktop_multi_window.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:window_manager/window_manager.dart';

import 'services/screenshot_service.dart';

class FloatingWindow extends StatelessWidget {
  const FloatingWindow({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        brightness: Brightness.dark,
        useMaterial3: true,
      ),
      home: const _FloatingButtonScreen(),
    );
  }
}

class _FloatingButtonScreen extends StatefulWidget {
  const _FloatingButtonScreen();

  @override
  State<_FloatingButtonScreen> createState() =>
      _FloatingButtonScreenState();
}

class _FloatingButtonScreenState
    extends State<_FloatingButtonScreen> {
  static const WindowMethodChannel _channel =
      WindowMethodChannel(
    'screenshot_manager',
    mode: ChannelMode.unidirectional,
  );

  bool _isBusy = false;

  // ============================================================
  // DRAG FLOATING BUTTON
  // ============================================================

  Future<void> _startDragging() async {
    try {
      await windowManager.startDragging();
    } catch (e) {
      debugPrint(
        'Floating button dragging failed: $e',
      );
    }
  }

  // ============================================================
  // SINGLE LEFT CLICK
  // ============================================================

  Future<void> _takeFullScreenScreenshot() async {
    if (_isBusy) {
      return;
    }

    _isBusy = true;

    try {
      await _channel.invokeMethod(
        'take_fullscreen_screenshot',
      );
    } catch (e) {
      debugPrint(
        'Floating fullscreen screenshot failed: $e',
      );
    } finally {
      _isBusy = false;
    }
  }

  // ============================================================
  // DOUBLE LEFT CLICK
  // ============================================================

  Future<void> _openAreaSelector() async {
    if (_isBusy) {
      return;
    }

    _isBusy = true;

    try {
      // ----------------------------------------------------------
      // 1. Hide floating button.
      // ----------------------------------------------------------

      await windowManager.hide();

      // ----------------------------------------------------------
      // 2. Find an existing selection window.
      // ----------------------------------------------------------

      final windows =
          await WindowController.getAll();

      for (final window in windows) {
        try {
          final arguments =
              jsonDecode(window.arguments);

          if (arguments is Map &&
              arguments['type'] ==
                  'selection_overlay') {
            await window.show();
            return;
          }
        } catch (_) {
          // Ignore invalid window arguments.
        }
      }

      // ----------------------------------------------------------
      // 3. Create selection window.
      // ----------------------------------------------------------

      final controller =
          await WindowController.create(
        const WindowConfiguration(
          hiddenAtLaunch: true,
          arguments:
              '{"type":"selection_overlay"}',
        ),
      );

      await controller.show();

      // IMPORTANT:
      //
      // Do NOT call:
      //
      // await controller.focus();
      //
      // WindowController does not provide focus().
      //
      // SelectionOverlayWindow itself calls:
      // windowManager.focus()
      // after the new window starts.
    } catch (e) {
      debugPrint(
        'Could not open area selector: $e',
      );

      // If selector could not open,
      // restore floating button.
      try {
        await windowManager.show();
      } catch (_) {}
    } finally {
      _isBusy = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: Center(
        child: GestureDetector(
          // ------------------------------------------------------
          // Drag floating button.
          // ------------------------------------------------------

          onPanStart: (_) {
            _startDragging();
          },

          // ------------------------------------------------------
          // Single click = full screenshot.
          // ------------------------------------------------------

          onTap: _takeFullScreenScreenshot,

          // ------------------------------------------------------
          // Double click = area selector.
          // ------------------------------------------------------

          onDoubleTap: _openAreaSelector,

          child: Container(
            width: 62,
            height: 62,
            decoration: BoxDecoration(
              color: const Color(0xFF151515),
              shape: BoxShape.circle,
              border: Border.all(
                color: Colors.white24,
                width: 1.2,
              ),
              boxShadow: const [
                BoxShadow(
                  color: Colors.black54,
                  blurRadius: 18,
                  spreadRadius: 2,
                ),
              ],
            ),
            child: const Icon(
              Icons.camera_alt_rounded,
              color: Colors.white,
              size: 28,
            ),
          ),
        ),
      ),
    );
  }
}

// ================================================================
// FULL SCREEN AREA SELECTION WINDOW
// ================================================================

class SelectionOverlayWindow extends StatefulWidget {
  const SelectionOverlayWindow({
    super.key,
  });

  @override
  State<SelectionOverlayWindow> createState() =>
      _SelectionOverlayWindowState();
}

class _SelectionOverlayWindowState
    extends State<SelectionOverlayWindow> {
  final ScreenshotService _screenshotService =
      ScreenshotService();

  Offset? _startPoint;
  Offset? _currentPoint;

  bool _dragging = false;
  bool _processing = false;

  ui.Size _screenSize = ui.Size.zero;

  @override
  void initState() {
    super.initState();

    WidgetsBinding.instance.addPostFrameCallback(
      (_) async {
        await _prepareWindow();
      },
    );
  }

  // ============================================================
  // WINDOW SETUP
  // ============================================================

  Future<void> _prepareWindow() async {
    try {
      await windowManager.setAsFrameless();
      await windowManager.setAlwaysOnTop(true);
      await windowManager.setFullScreen(true);
      await windowManager.show();

      // IMPORTANT:
      // focus() belongs to window_manager,
      // not WindowController.
      await windowManager.focus();
    } catch (e) {
      debugPrint(
        'Selection window setup failed: $e',
      );
    }
  }

  // ============================================================
  // POINTER DOWN
  // ============================================================

  void _onPointerDown(
    PointerDownEvent event,
  ) {
    if (_processing) {
      return;
    }

    final isLeftButton =
        (event.buttons & kPrimaryMouseButton) != 0;

    // Any non-left mouse button cancels.
    if (!isLeftButton) {
      _cancelSelection();
      return;
    }

    _screenSize = _getScreenSize();

    setState(() {
      _startPoint = event.position;
      _currentPoint = event.position;
      _dragging = true;
    });
  }

  // ============================================================
  // POINTER MOVE
  // ============================================================

  void _onPointerMove(
    PointerMoveEvent event,
  ) {
    if (_processing || !_dragging) {
      return;
    }

    // Only LEFT button can remain pressed.
    //
    // If right/middle/another button becomes pressed,
    // cancel the selection.
    final onlyLeftButton =
        event.buttons == kPrimaryMouseButton;

    if (!onlyLeftButton) {
      _cancelSelection();
      return;
    }

    setState(() {
      _currentPoint = event.position;
    });
  }

  // ============================================================
  // POINTER UP
  // ============================================================

  Future<void> _onPointerUp(
    PointerUpEvent event,
  ) async {
    if (_processing || !_dragging) {
      return;
    }

    final start = _startPoint;
    final current = _currentPoint;

    if (start == null || current == null) {
      await _cancelSelection();
      return;
    }

    final rect = _makeSelectionRect(
      start,
      current,
    );

    setState(() {
      _dragging = false;
    });

    // ==========================================================
    // 0 × 0 = CANCEL
    // ==========================================================

    if (rect.width <= 0 ||
        rect.height <= 0) {
      await _cancelSelection();
      return;
    }

    await _captureSelectedArea(rect);
  }

  // ============================================================
  // POINTER CANCEL
  // ============================================================

  void _onPointerCancel(
    PointerCancelEvent event,
  ) {
    _cancelSelection();
  }

  // ============================================================
  // SCREEN SIZE
  // ============================================================

  ui.Size _getScreenSize() {
    final view = View.of(context);

    return ui.Size(
      view.physicalSize.width /
          view.devicePixelRatio,
      view.physicalSize.height /
          view.devicePixelRatio,
    );
  }

  // ============================================================
  // RECTANGLE
  // ============================================================

  Rect _makeSelectionRect(
    Offset a,
    Offset b,
  ) {
    return Rect.fromLTRB(
      a.dx < b.dx ? a.dx : b.dx,
      a.dy < b.dy ? a.dy : b.dy,
      a.dx > b.dx ? a.dx : b.dx,
      a.dy > b.dy ? a.dy : b.dy,
    );
  }

  // ============================================================
  // CANCEL
  // ============================================================

  Future<void> _cancelSelection() async {
    if (_processing) {
      return;
    }

    _processing = true;

    if (mounted) {
      setState(() {
        _startPoint = null;
        _currentPoint = null;
        _dragging = false;
      });
    }

    await _hideSelectionWindow();
    await _restoreFloatingButton();

    _processing = false;
  }

  // ============================================================
  // CAPTURE SELECTED AREA
  // ============================================================

  Future<void> _captureSelectedArea(
    Rect rect,
  ) async {
    if (_processing) {
      return;
    }

    _processing = true;

    final captureSize = _screenSize;

    try {
      await _screenshotService
          .captureRegionAndSave(
        region: rect,
        overlaySize: captureSize,
      );

      debugPrint(
        'Selected area screenshot saved.',
      );
    } catch (e) {
      debugPrint(
        'Area screenshot failed: $e',
      );
    } finally {
      // Hide selector.
      await _hideSelectionWindow();

      // Restore floating button.
      await _restoreFloatingButton();

      if (mounted) {
        setState(() {
          _startPoint = null;
          _currentPoint = null;
          _dragging = false;
        });
      }

      _processing = false;
    }
  }

  // ============================================================
  // HIDE SELECTION WINDOW
  // ============================================================

  Future<void> _hideSelectionWindow() async {
    try {
      await windowManager.hide();
    } catch (e) {
      debugPrint(
        'Could not hide selection window: $e',
      );
    }
  }

  // ============================================================
  // RESTORE FLOATING BUTTON
  // ============================================================

  Future<void> _restoreFloatingButton() async {
    try {
      final windows =
          await WindowController.getAll();

      for (final window in windows) {
        try {
          final arguments =
              jsonDecode(window.arguments);

          if (arguments is Map &&
              arguments['type'] ==
                  'floating_button') {
            await window.show();
            return;
          }
        } catch (_) {
          // Ignore invalid arguments.
        }
      }
    } catch (e) {
      debugPrint(
        'Could not restore floating button: $e',
      );
    }
  }

  // ============================================================
  // BUILD
  // ============================================================

  @override
  Widget build(BuildContext context) {
    final selection =
        _startPoint != null &&
                _currentPoint != null
            ? _makeSelectionRect(
                _startPoint!,
                _currentPoint!,
              )
            : null;

    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        brightness: Brightness.dark,
        useMaterial3: true,
      ),
      home: Scaffold(
        backgroundColor: Colors.transparent,
        body: Listener(
          behavior: HitTestBehavior.opaque,
          onPointerDown: _onPointerDown,
          onPointerMove: _onPointerMove,
          onPointerUp: _onPointerUp,
          onPointerCancel: _onPointerCancel,
          child: CustomPaint(
            painter: _SelectionPainter(
              selection: selection,
              dragging: _dragging,
            ),
            child: const SizedBox.expand(),
          ),
        ),
      ),
    );
  }
}

// ================================================================
// SELECTION PAINTER
// ================================================================

class _SelectionPainter extends CustomPainter {
  final Rect? selection;
  final bool dragging;

  const _SelectionPainter({
    required this.selection,
    required this.dragging,
  });

  @override
  void paint(
    Canvas canvas,
    Size size,
  ) {
    // ==========================================================
    // DARK OVERLAY
    // ==========================================================

    final darkPaint = Paint()
      ..color = Colors.black.withValues(
        alpha: 0.58,
      );

    canvas.drawRect(
      Offset.zero & size,
      darkPaint,
    );

    // ==========================================================
    // SELECTED AREA = CLEAR
    // ==========================================================

    if (selection != null &&
        selection!.width > 0 &&
        selection!.height > 0) {
      final clearPaint = Paint()
        ..blendMode = BlendMode.clear;

      canvas.saveLayer(
        Offset.zero & size,
        Paint(),
      );

      canvas.drawRect(
        Offset.zero & size,
        darkPaint,
      );

      canvas.drawRect(
        selection!,
        clearPaint,
      );

      canvas.restore();

      // ========================================================
      // SELECTION BORDER
      // ========================================================

      final borderPaint = Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2;

      canvas.drawRect(
        selection!,
        borderPaint,
      );

      // ========================================================
      // SIZE INFORMATION
      // ========================================================

      if (dragging) {
        final width =
            selection!.width.round();

        final height =
            selection!.height.round();

        final textPainter = TextPainter(
          text: TextSpan(
            text: '$width × $height',
            style: const TextStyle(
              color: Colors.white,
              fontSize: 13,
              fontWeight: FontWeight.w600,
            ),
          ),
          textDirection: TextDirection.ltr,
        );

        textPainter.layout();

        final textX =
            selection!.left + 8;

        final textY =
            selection!.top >= 34
                ? selection!.top - 28
                : selection!.bottom + 8;

        final backgroundRect =
            Rect.fromLTWH(
          textX - 6,
          textY - 3,
          textPainter.width + 12,
          textPainter.height + 6,
        );

        final backgroundPaint =
            Paint()
              ..color = Colors.black87;

        canvas.drawRRect(
          RRect.fromRectAndRadius(
            backgroundRect,
            const Radius.circular(5),
          ),
          backgroundPaint,
        );

        textPainter.paint(
          canvas,
          Offset(textX, textY),
        );
      }
    }

    // ==========================================================
    // INSTRUCTION
    // ==========================================================

    if (!dragging) {
      final textPainter = TextPainter(
        text: const TextSpan(
          text:
              'Drag with LEFT mouse button to select an area\n'
              'Right / middle click to cancel',
          style: TextStyle(
            color: Colors.white,
            fontSize: 16,
            fontWeight: FontWeight.w500,
            shadows: [
              Shadow(
                color: Colors.black,
                blurRadius: 6,
              ),
            ],
          ),
        ),
        textAlign: TextAlign.center,
        textDirection: TextDirection.ltr,
      );

      textPainter.layout(
        maxWidth: size.width - 40,
      );

      textPainter.paint(
        canvas,
        Offset(
          (size.width -
                  textPainter.width) /
              2,
          30,
        ),
      );
    }
  }

  @override
  bool shouldRepaint(
    covariant _SelectionPainter oldDelegate,
  ) {
    return oldDelegate.selection != selection ||
        oldDelegate.dragging != dragging;
  }
}
