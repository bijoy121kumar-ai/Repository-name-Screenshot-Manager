import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:window_manager/window_manager.dart';

import 'floating_window.dart';
import 'screens/home_screen.dart';
import 'services/clipboard_service.dart';

Future<void> main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();

  await windowManager.ensureInitialized();

  // ============================================================
  // MULTI WINDOW
  // ============================================================

  if (args.isNotEmpty &&
      args.first == 'multi_window' &&
      args.length >= 3) {
    Map<String, dynamic>? arguments;

    try {
      final decoded = jsonDecode(args[2]);

      if (decoded is Map) {
        arguments = Map<String, dynamic>.from(decoded);
      }
    } catch (_) {}

    final type = arguments?['type'];

    // ==========================================================
    // FLOATING BUTTON WINDOW
    // ==========================================================

    if (type == 'floating_button') {
      const floatingOptions = WindowOptions(
        size: Size(76, 76),
        minimumSize: Size(76, 76),
        maximumSize: Size(76, 76),
        backgroundColor: Colors.transparent,
        skipTaskbar: true,
        titleBarStyle: TitleBarStyle.hidden,
        windowButtonVisibility: false,
        alwaysOnTop: true,
      );

      await windowManager.waitUntilReadyToShow(
        floatingOptions,
        () async {
          await windowManager.setAsFrameless();
          await windowManager.setAlwaysOnTop(true);
          await windowManager.show();
          await windowManager.focus();
        },
      );

      runApp(
        const FloatingWindow(),
      );

      return;
    }

    // ==========================================================
    // AREA SELECTION WINDOW
    // ==========================================================

    if (type == 'selection_overlay') {
      const selectionOptions = WindowOptions(
        backgroundColor: Colors.transparent,
        skipTaskbar: true,
        titleBarStyle: TitleBarStyle.hidden,
        windowButtonVisibility: false,
        alwaysOnTop: true,
        fullScreen: true,
      );

      await windowManager.waitUntilReadyToShow(
        selectionOptions,
        () async {
          await windowManager.setAsFrameless();
          await windowManager.setAlwaysOnTop(true);
          await windowManager.setFullScreen(true);
          await windowManager.show();
          await windowManager.focus();
        },
      );

      runApp(
        const SelectionOverlayWindow(),
      );

      return;
    }
  }

  // ============================================================
  // MAIN WINDOW
  // ============================================================

  const mainOptions = WindowOptions(
    title: 'Screenshot Manager',
    center: true,
    minimumSize: Size(800, 500),
  );

  await windowManager.waitUntilReadyToShow(
    mainOptions,
    () async {
      await windowManager.show();
      await windowManager.focus();
    },
  );

  final clipboardService = ClipboardService();

  runApp(
    ScreenshotManagerApp(
      clipboardService: clipboardService,
    ),
  );
}

class ScreenshotManagerApp extends StatefulWidget {
  final ClipboardService clipboardService;

  const ScreenshotManagerApp({
    super.key,
    required this.clipboardService,
  });

  // ============================================================
  // MINIMIZE MAIN WINDOW
  // ============================================================

  static Future<void> minimizeMainWindow() async {
    try {
      await windowManager.minimize();
    } catch (e) {
      debugPrint(
        'Could not minimize Screenshot Manager: $e',
      );
    }
  }

  @override
  State<ScreenshotManagerApp> createState() =>
      _ScreenshotManagerAppState();
}

class _ScreenshotManagerAppState
    extends State<ScreenshotManagerApp> {
  @override
  void initState() {
    super.initState();

    _startClipboardMonitoring();
  }

  Future<void> _startClipboardMonitoring() async {
    await widget.clipboardService.startMonitoring(
      onScreenshotSaved: (path) async {
        debugPrint(
          'Screenshot saved: $path',
        );
      },
    );
  }

  @override
  void dispose() {
    widget.clipboardService.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Screenshot Manager',
      theme: ThemeData(
        brightness: Brightness.dark,
        useMaterial3: true,
      ),
      home: const HomeScreen(),
    );
  }
}