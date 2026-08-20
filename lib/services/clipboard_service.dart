import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:super_clipboard/super_clipboard.dart';

class ClipboardService {
  Timer? _timer;

  String? _lastClipboardHash;
  bool _isChecking = false;

  Future<void> startMonitoring({
    required Future<void> Function(String path) onScreenshotSaved,
  }) async {
    await stopMonitoring();

    // Remember the image that is already in the clipboard.
    // This prevents an old clipboard image from being saved
    // immediately when the app starts.
    _lastClipboardHash = await _getClipboardImageHash();

    _timer = Timer.periodic(
      const Duration(milliseconds: 700),
      (_) async {
        await _checkClipboard(
          onScreenshotSaved: onScreenshotSaved,
        );
      },
    );
  }

  Future<void> stopMonitoring() async {
    _timer?.cancel();
    _timer = null;
  }

  Future<void> _checkClipboard({
    required Future<void> Function(String path)
        onScreenshotSaved,
  }) async {
    if (_isChecking) {
      return;
    }

    _isChecking = true;

    try {
      final result = await _readClipboardImage();

      if (result == null) {
        return;
      }

      final bytes = result.bytes;
      final hash = _simpleHash(bytes);

      // Same clipboard image as before.
      if (hash == _lastClipboardHash) {
        return;
      }

      _lastClipboardHash = hash;

      final path = await _savePng(bytes);

      await onScreenshotSaved(path);
    } catch (_) {
      // Clipboard can temporarily be unavailable while
      // another application is writing to it.
    } finally {
      _isChecking = false;
    }
  }

  Future<String?> _getClipboardImageHash() async {
    try {
      final result = await _readClipboardImage();

      if (result == null) {
        return null;
      }

      return _simpleHash(result.bytes);
    } catch (_) {
      return null;
    }
  }

  Future<_ClipboardImage?> _readClipboardImage() async {
    final clipboard = SystemClipboard.instance;

    if (clipboard == null) {
      return null;
    }

    final reader = await clipboard.read();

    if (!reader.canProvide(Formats.png)) {
      return null;
    }

    final completer =
        Completer<DataReaderFile?>();

    reader.getFile(
      Formats.png,
      (file) {
        if (!completer.isCompleted) {
          completer.complete(file);
        }
      },
    );

    final file = await completer.future;

    if (file == null) {
      return null;
    }

    final bytes = await file.readAll();

    if (bytes.isEmpty) {
      return null;
    }

    return _ClipboardImage(bytes);
  }

  Future<String> _savePng(Uint8List bytes) async {
    final userProfile =
        Platform.environment['USERPROFILE'];

    if (userProfile == null ||
        userProfile.isEmpty) {
      throw Exception(
        'Could not find Windows user folder.',
      );
    }

    final directory = Directory(
      '$userProfile\\Pictures\\Screenshot Manager',
    );

    if (!await directory.exists()) {
      await directory.create(
        recursive: true,
      );
    }

    final now = DateTime.now();

    final fileName =
        'Screenshot_'
        '${now.year}'
        '${now.month.toString().padLeft(2, '0')}'
        '${now.day.toString().padLeft(2, '0')}_'
        '${now.hour.toString().padLeft(2, '0')}'
        '${now.minute.toString().padLeft(2, '0')}'
        '${now.second.toString().padLeft(2, '0')}_'
        '${now.millisecond.toString().padLeft(3, '0')}'
        '.png';

    final file = File(
      '${directory.path}\\$fileName',
    );

    await file.writeAsBytes(bytes);

    return file.path;
  }

  String _simpleHash(Uint8List bytes) {
    var hash = 0;

    for (final byte in bytes) {
      hash = ((hash * 31) + byte) & 0x7fffffff;
    }

    return '$hash-${bytes.length}';
  }

  void dispose() {
    _timer?.cancel();
    _timer = null;
  }
}

class _ClipboardImage {
  final Uint8List bytes;

  const _ClipboardImage(this.bytes);
}