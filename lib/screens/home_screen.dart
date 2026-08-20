import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:desktop_multi_window/desktop_multi_window.dart';
import 'package:flutter/material.dart';
import 'package:super_clipboard/super_clipboard.dart';
import 'package:window_manager/window_manager.dart';

import '../models/screenshot_model.dart';
import '../services/screenshot_service.dart';
import '../widgets/screenshot_card.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  // ============================================================
  // FLOATING WINDOW COMMUNICATION
  // ============================================================

  static const WindowMethodChannel _channel =
      WindowMethodChannel(
    'screenshot_manager',
    mode: ChannelMode.unidirectional,
  );

  // ============================================================
  // SERVICES
  // ============================================================

  final ScreenshotService _screenshotService =
      ScreenshotService();

  // ============================================================
  // STATE
  // ============================================================

  List<ScreenshotModel> _screenshots = [];

  final Set<String> _selectedPaths = {};

  bool _isLoading = true;
  bool _isCapturing = false;
  bool _isDeleting = false;
  bool _isCopying = false;

  bool _floatingButtonEnabled = false;

  WindowController? _floatingWindowController;

  // ============================================================
  // AUTO REFRESH
  // ============================================================

  Timer? _autoRefreshTimer;

  // ============================================================
  // INIT
  // ============================================================

  @override
  void initState() {
    super.initState();

    _channel.setMethodCallHandler(
      (call) async {
        switch (call.method) {
          case 'take_fullscreen_screenshot':
            await _takeScreenshot();
            return 'success';

          default:
            return null;
        }
      },
    );

    _loadScreenshots();
    _startAutoRefresh();
  }

  // ============================================================
  // AUTO REFRESH START
  // ============================================================

  void _startAutoRefresh() {
    _autoRefreshTimer?.cancel();

    _autoRefreshTimer = Timer.periodic(
      const Duration(seconds: 1),
      (_) async {
        if (!mounted || _isLoading || _isDeleting) {
          return;
        }

        await _refreshScreenshotList();
      },
    );
  }

  // ============================================================
  // AUTO REFRESH
  // ============================================================

  Future<void> _refreshScreenshotList() async {
    try {
      final screenshots =
          await _screenshotService.getRecentScreenshots();

      if (!mounted) {
        return;
      }

      final oldPaths = _screenshots
          .map(
            (screenshot) => screenshot.file.path,
          )
          .toSet();

      final newPaths = screenshots
          .map(
            (screenshot) => screenshot.file.path,
          )
          .toSet();

      final changed =
          oldPaths.length != newPaths.length ||
          !oldPaths.containsAll(newPaths);

      if (!changed) {
        return;
      }

      setState(() {
        _screenshots = screenshots;

        _selectedPaths.removeWhere(
          (path) => !newPaths.contains(path),
        );
      });
    } catch (e) {
      debugPrint(
        'Auto refresh failed: $e',
      );
    }
  }

  // ============================================================
  // DISPOSE
  // ============================================================

  @override
  void dispose() {
    _autoRefreshTimer?.cancel();
    _autoRefreshTimer = null;

    _channel.setMethodCallHandler(null);

    super.dispose();
  }

  // ============================================================
  // SCREENSHOTS
  // ============================================================

  Future<void> _loadScreenshots() async {
    try {
      final screenshots =
          await _screenshotService.getRecentScreenshots();

      if (!mounted) {
        return;
      }

      setState(() {
        _screenshots = screenshots;

        _selectedPaths.removeWhere(
          (path) => !screenshots.any(
            (screenshot) =>
                screenshot.file.path == path,
          ),
        );

        _isLoading = false;
      });
    } catch (e) {
      debugPrint(
        'Loading screenshots failed: $e',
      );

      if (!mounted) {
        return;
      }

      setState(() {
        _isLoading = false;
      });
    }
  }

  Future<void> _takeScreenshot() async {
    if (_isCapturing) {
      return;
    }

    setState(() {
      _isCapturing = true;
    });

    try {
      await _screenshotService.captureAndSave();

      await _loadScreenshots();

      if (!mounted) {
        return;
      }

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Screenshot saved successfully.',
          ),
        ),
      );
    } catch (e) {
      if (!mounted) {
        return;
      }

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Screenshot failed:\n$e',
          ),
          duration: const Duration(seconds: 6),
        ),
      );
    } finally {
      if (mounted) {
        setState(() {
          _isCapturing = false;
        });
      }
    }
  }

  // ============================================================
  // SELECTION
  // ============================================================

  void _toggleSelection(
    ScreenshotModel screenshot,
  ) {
    final path = screenshot.file.path;

    setState(() {
      if (_selectedPaths.contains(path)) {
        _selectedPaths.remove(path);
      } else {
        _selectedPaths.add(path);
      }
    });
  }

  void _clearSelection() {
    setState(() {
      _selectedPaths.clear();
    });
  }

  // ============================================================
  // SELECT ALL / UNSELECT ALL TOGGLE
  // ============================================================

  void _toggleSelectAll() {
    if (_screenshots.isEmpty) {
      return;
    }

    final allPaths = _screenshots
        .map(
          (screenshot) => screenshot.file.path,
        )
        .toSet();

    final allSelected =
        _selectedPaths.length == allPaths.length &&
        _selectedPaths.containsAll(allPaths);

    setState(() {
      if (allSelected) {
        _selectedPaths.clear();
      } else {
        _selectedPaths
          ..clear()
          ..addAll(allPaths);
      }
    });
  }

  // ============================================================
  // DELETE
  // ============================================================

  Future<void> _deleteSelected() async {
    if (_selectedPaths.isEmpty || _isDeleting) {
      return;
    }

    final count = _selectedPaths.length;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: const Text(
            'Delete screenshots?',
          ),
          content: Text(
            'Are you sure you want to permanently delete '
            '$count screenshot${count == 1 ? '' : 's'}?',
          ),
          actions: [
            TextButton(
              onPressed: () {
                Navigator.of(context).pop(false);
              },
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                Navigator.of(context).pop(true);
              },
              child: const Text('Delete'),
            ),
          ],
        );
      },
    );

    if (confirmed != true) {
      return;
    }

    setState(() {
      _isDeleting = true;
    });

    try {
      for (final path in _selectedPaths.toList()) {
        final screenshot = _screenshots.firstWhere(
          (item) => item.file.path == path,
        );

        if (await screenshot.file.exists()) {
          await screenshot.file.delete();
        }
      }

      _selectedPaths.clear();

      await _loadScreenshots();

      if (!mounted) {
        return;
      }

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '$count screenshot${count == 1 ? '' : 's'} deleted.',
          ),
        ),
      );
    } catch (e) {
      if (!mounted) {
        return;
      }

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Delete failed:\n$e',
          ),
        ),
      );
    } finally {
      if (mounted) {
        setState(() {
          _isDeleting = false;
        });
      }
    }
  }

  // ============================================================
  // COPY
  // ============================================================

  Future<void> _copySelected() async {
    if (_selectedPaths.isEmpty || _isCopying) {
      return;
    }

    setState(() {
      _isCopying = true;
    });

    try {
      final selected = _screenshots
          .where(
            (screenshot) =>
                _selectedPaths.contains(
              screenshot.file.path,
            ),
          )
          .toList();

      if (selected.isEmpty) {
        throw Exception(
          'No screenshot selected.',
        );
      }

      final clipboard =
          SystemClipboard.instance;

      if (clipboard == null) {
        throw Exception(
          'Clipboard is not available.',
        );
      }

      final screenshot = selected.first;

      final bytes =
          await screenshot.file.readAsBytes();

      final pngBytes = await _bmpToPng(bytes);

      final item = DataWriterItem();

      item.add(
        Formats.png(pngBytes),
      );

      await clipboard.write([item]);

      if (!mounted) {
        return;
      }

      final message = selected.length == 1
          ? 'Screenshot copied to clipboard.'
          : 'First selected screenshot copied to clipboard.';

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(message),
        ),
      );
    } catch (e) {
      if (!mounted) {
        return;
      }

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Copy failed:\n$e',
          ),
        ),
      );
    } finally {
      if (mounted) {
        setState(() {
          _isCopying = false;
        });
      }
    }
  }

  Future<Uint8List> _bmpToPng(
    Uint8List bmpBytes,
  ) async {
    final codec =
        await ui.instantiateImageCodec(
      bmpBytes,
    );

    final frame =
        await codec.getNextFrame();

    final byteData =
        await frame.image.toByteData(
      format: ui.ImageByteFormat.png,
    );

    codec.dispose();

    if (byteData == null) {
      throw Exception(
        'Could not convert screenshot to PNG.',
      );
    }

    return byteData.buffer.asUint8List();
  }

  // ============================================================
  // OPEN SCREENSHOT
  // ============================================================

  void _openScreenshot(
    ScreenshotModel screenshot,
  ) {
    showDialog(
      context: context,
      builder: (context) {
        return Dialog(
          child: Container(
            constraints: const BoxConstraints(
              maxWidth: 1200,
              maxHeight: 800,
            ),
            padding: const EdgeInsets.all(12),
            child: Column(
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        screenshot.file.path,
                        maxLines: 1,
                        overflow:
                            TextOverflow.ellipsis,
                        style:
                            Theme.of(context)
                                .textTheme
                                .titleMedium,
                      ),
                    ),
                    IconButton(
                      onPressed: () {
                        Navigator.of(context).pop();
                      },
                      icon: const Icon(
                        Icons.close,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Expanded(
                  child: InteractiveViewer(
                    child: Image.file(
                      screenshot.file,
                      fit: BoxFit.contain,
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  // ============================================================
  // FLOATING BUTTON
  // ============================================================

  Future<void> _toggleFloatingButton(
    bool enabled,
  ) async {
    try {
      if (enabled) {
        // --------------------------------------------------------
        // 1. Show/create floating button
        // --------------------------------------------------------

        await _showFloatingButton();

        if (!mounted) {
          return;
        }

        setState(() {
          _floatingButtonEnabled = true;
        });

        // --------------------------------------------------------
        // 2. Automatically minimize main application window
        // --------------------------------------------------------

        await windowManager.minimize();
      } else {
        // --------------------------------------------------------
        // Disable floating button
        // --------------------------------------------------------

        await _hideFloatingButton();

        if (!mounted) {
          return;
        }

        setState(() {
          _floatingButtonEnabled = false;
        });
      }
    } catch (e) {
      if (!mounted) {
        return;
      }

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Floating button failed:\n$e',
          ),
        ),
      );
    }
  }

  // ============================================================
  // SHOW FLOATING BUTTON
  // ============================================================

  Future<void> _showFloatingButton() async {
    final windows =
        await WindowController.getAll();

    // First try to reuse an existing floating window.
    for (final window in windows) {
      try {
        final arguments =
            jsonDecode(window.arguments);

        if (arguments is Map &&
            arguments['type'] ==
                'floating_button') {
          _floatingWindowController = window;

          await window.show();

          return;
        }
      } catch (_) {
        // Ignore invalid window arguments.
      }
    }

    // Create a new floating window.
    final controller =
        await WindowController.create(
      const WindowConfiguration(
        hiddenAtLaunch: true,
        arguments:
            '{"type":"floating_button"}',
      ),
    );

    _floatingWindowController =
        controller;

    await controller.show();
  }

  // ============================================================
  // HIDE FLOATING BUTTON
  // ============================================================

  Future<void> _hideFloatingButton() async {
    final controller =
        _floatingWindowController;

    if (controller != null) {
      await controller.hide();
      return;
    }

    final windows =
        await WindowController.getAll();

    for (final window in windows) {
      try {
        final arguments =
            jsonDecode(window.arguments);

        if (arguments is Map &&
            arguments['type'] ==
                'floating_button') {
          await window.hide();

          _floatingWindowController =
              window;

          return;
        }
      } catch (_) {
        // Ignore invalid window arguments.
      }
    }
  }

  // ============================================================
  // SETTINGS
  // ============================================================

  Future<void> _openSettings() async {
    await showDialog<void>(
      context: context,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (
            context,
            setDialogState,
          ) {
            return AlertDialog(
              title: const Row(
                children: [
                  Icon(
                    Icons.settings_outlined,
                  ),
                  SizedBox(width: 10),
                  Text('Settings'),
                ],
              ),
              content: SizedBox(
                width: 430,
                child: Column(
                  mainAxisSize:
                      MainAxisSize.min,
                  children: [
                    SwitchListTile(
                      contentPadding:
                          EdgeInsets.zero,
                      title: const Text(
                        'Floating Screenshot Button',
                      ),
                      subtitle: const Text(
                        'Show a small screenshot button over your desktop.',
                      ),
                      value:
                          _floatingButtonEnabled,
                      onChanged: (value) async {
                        setDialogState(() {
                          _floatingButtonEnabled =
                              value;
                        });

                        await _toggleFloatingButton(
                          value,
                        );

                        if (mounted) {
                          setDialogState(() {
                            _floatingButtonEnabled =
                                _floatingButtonEnabled;
                          });
                        }
                      },
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () {
                    Navigator.of(
                      dialogContext,
                    ).pop();
                  },
                  child: const Text('Close'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  // ============================================================
  // BUILD
  // ============================================================

  @override
  Widget build(BuildContext context) {
    final hasSelection =
        _selectedPaths.isNotEmpty;

    final allSelected =
        _screenshots.isNotEmpty &&
        _selectedPaths.length ==
            _screenshots.length &&
        _screenshots.every(
          (screenshot) =>
              _selectedPaths.contains(
            screenshot.file.path,
          ),
        );

    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'Screenshot Manager',
          style: TextStyle(
            fontWeight: FontWeight.w600,
          ),
        ),
        actions: [
          if (hasSelection) ...[
            Text(
              '${_selectedPaths.length} selected',
              style: Theme.of(context)
                  .textTheme
                  .labelLarge,
            ),
            const SizedBox(width: 8),

            // ==================================================
            // SELECT ALL / UNSELECT ALL
            // ==================================================

            IconButton(
              onPressed:
                  _screenshots.isEmpty
                      ? null
                      : _toggleSelectAll,
              tooltip: allSelected
                  ? 'Unselect all'
                  : 'Select all',
              icon: Icon(
                allSelected
                    ? Icons.deselect_rounded
                    : Icons.select_all_rounded,
              ),
            ),

            IconButton(
              onPressed:
                  _isCopying
                      ? null
                      : _copySelected,
              tooltip: 'Copy',
              icon: const Icon(
                Icons.content_copy_rounded,
              ),
            ),

            IconButton(
              onPressed:
                  _isDeleting
                      ? null
                      : _deleteSelected,
              tooltip: 'Delete',
              icon: const Icon(
                Icons.delete_outline_rounded,
              ),
            ),

            IconButton(
              onPressed: _clearSelection,
              tooltip: 'Clear selection',
              icon: const Icon(
                Icons.close_rounded,
              ),
            ),

            const SizedBox(width: 8),
          ] else ...[
            IconButton(
              onPressed: _loadScreenshots,
              tooltip: 'Refresh',
              icon: const Icon(
                Icons.refresh_rounded,
              ),
            ),

            IconButton(
              onPressed: _openSettings,
              tooltip: 'Settings',
              icon: const Icon(
                Icons.settings_outlined,
              ),
            ),

            const SizedBox(width: 8),
          ],
        ],
      ),
      body: Padding(
        padding: const EdgeInsets.fromLTRB(
          24,
          20,
          24,
          24,
        ),
        child: Column(
          crossAxisAlignment:
              CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment:
                  CrossAxisAlignment.center,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment:
                        CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Capture your screen',
                        style: Theme.of(context)
                            .textTheme
                            .headlineMedium
                            ?.copyWith(
                              fontWeight:
                                  FontWeight.w700,
                            ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Your recent screenshots will appear here.',
                        style: Theme.of(context)
                            .textTheme
                            .bodyMedium,
                      ),
                    ],
                  ),
                ),

                FilledButton.icon(
                  onPressed: _isCapturing
                      ? null
                      : _takeScreenshot,
                  icon: _isCapturing
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child:
                              CircularProgressIndicator(
                            strokeWidth: 2,
                          ),
                        )
                      : const Icon(
                          Icons.camera_alt_rounded,
                        ),
                  label: Text(
                    _isCapturing
                        ? 'Capturing...'
                        : 'Take Screenshot',
                  ),
                  style:
                      FilledButton.styleFrom(
                    padding:
                        const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 16,
                    ),
                  ),
                ),
              ],
            ),

            const SizedBox(height: 32),

            Row(
              children: [
                Text(
                  'Recent Screenshots',
                  style: Theme.of(context)
                      .textTheme
                      .titleLarge
                      ?.copyWith(
                        fontWeight:
                            FontWeight.w600,
                      ),
                ),
                const SizedBox(width: 10),
                if (!_isLoading)
                  Text(
                    '${_screenshots.length}',
                    style: Theme.of(context)
                        .textTheme
                        .bodyMedium,
                  ),
              ],
            ),

            const SizedBox(height: 16),

            Expanded(
              child: _buildScreenshotArea(),
            ),
          ],
        ),
      ),
    );
  }

  // ============================================================
  // SCREENSHOT AREA
  // ============================================================

  Widget _buildScreenshotArea() {
    if (_isLoading) {
      return const Center(
        child: CircularProgressIndicator(),
      );
    }

    if (_screenshots.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.photo_library_outlined,
              size: 64,
              color: Theme.of(context)
                  .colorScheme
                  .onSurfaceVariant,
            ),
            const SizedBox(height: 16),
            Text(
              'No screenshots yet',
              style: Theme.of(context)
                  .textTheme
                  .titleMedium,
            ),
            const SizedBox(height: 8),
            Text(
              'Click “Take Screenshot” to capture your screen.',
              style: Theme.of(context)
                  .textTheme
                  .bodyMedium,
            ),
          ],
        ),
      );
    }

    return GridView.builder(
      padding: const EdgeInsets.only(
        bottom: 8,
      ),
      gridDelegate:
          const SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 360,
        mainAxisExtent: 245,
        crossAxisSpacing: 16,
        mainAxisSpacing: 16,
      ),
      itemCount: _screenshots.length,
      itemBuilder: (
        context,
        index,
      ) {
        final screenshot =
            _screenshots[index];

        final selected =
            _selectedPaths.contains(
          screenshot.file.path,
        );

        return ScreenshotCard(
          screenshot: screenshot,
          selected: selected,
          onTap: () {
            _openScreenshot(
              screenshot,
            );
          },
          onSelect: () {
            _toggleSelection(
              screenshot,
            );
          },
        );
      },
    );
  }
}