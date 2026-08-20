import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:screenshot_desktop/screenshot_desktop.dart';

import '../models/screenshot_model.dart';

class ScreenshotService {
  // ============================================================
  // SCREENSHOT DIRECTORY
  // ============================================================

  String? get _screenshotDirectoryPath {
    final userProfile = Platform.environment['USERPROFILE'];

    if (userProfile == null || userProfile.isEmpty) {
      return null;
    }

    return '$userProfile\\Pictures\\Screenshot Manager';
  }

  // ============================================================
  // PERMISSION
  // ============================================================

  Future<void> _ensurePermission() async {
    if (!ScreenshotDesktop.instance.hasPermission()) {
      await ScreenshotDesktop.instance.requestPermission();
    }
  }

  // ============================================================
  // DIRECTORY
  // ============================================================

  Future<Directory> _getScreenshotDirectory() async {
    final directoryPath = _screenshotDirectoryPath;

    if (directoryPath == null) {
      throw Exception(
        'Could not find Windows user folder.',
      );
    }

    final directory = Directory(directoryPath);

    if (!await directory.exists()) {
      await directory.create(recursive: true);
    }

    return directory;
  }

  // ============================================================
  // FULL SCREEN SCREENSHOT
  // ============================================================

  Future<String> captureAndSave() async {
    if (!Platform.isWindows) {
      throw UnsupportedError(
        'Screenshot capture is currently supported on Windows only.',
      );
    }

    await _ensurePermission();

    final monitors =
        await ScreenshotDesktop.instance.getAvailableMonitors();

    if (monitors.isEmpty) {
      throw Exception(
        'No monitor was found.',
      );
    }

    final screenshot =
        await ScreenshotDesktop.instance.takeScreenshot(
      monitors.first,
    );

    final directory = await _getScreenshotDirectory();

    final now = DateTime.now();

    final fileName =
        'Screenshot_'
        '${now.year}'
        '${now.month.toString().padLeft(2, '0')}'
        '${now.day.toString().padLeft(2, '0')}_'
        '${now.hour.toString().padLeft(2, '0')}'
        '${now.minute.toString().padLeft(2, '0')}'
        '${now.second.toString().padLeft(2, '0')}_'
        '${now.millisecond.toString().padLeft(3, '0')}.bmp';

    final file = File(
      '${directory.path}\\$fileName',
    );

    await file.writeAsBytes(
      screenshot,
      flush: true,
    );

    return file.path;
  }

  // ============================================================
  // SELECTED AREA SCREENSHOT
  // ============================================================

  Future<String> captureRegionAndSave({
    required Rect region,
    required Size overlaySize,
  }) async {
    if (!Platform.isWindows) {
      throw UnsupportedError(
        'Screenshot capture is currently supported on Windows only.',
      );
    }

    // ------------------------------------------------------------
    // IMPORTANT
    //
    // The selection overlay must be hidden BEFORE taking
    // the screenshot.
    //
    // We intentionally do NOT use SetWindowDisplayAffinity here.
    // Reusing a window with WDA_EXCLUDEFROMCAPTURE was causing
    // subsequent screenshots to become completely black.
    // ------------------------------------------------------------

    await _ensurePermission();

    // Give Windows enough time to completely remove the
    // selection overlay from the desktop.
    await Future.delayed(
      const Duration(milliseconds: 150),
    );

    final monitors =
        await ScreenshotDesktop.instance.getAvailableMonitors();

    if (monitors.isEmpty) {
      throw Exception(
        'No monitor was found.',
      );
    }

    // ------------------------------------------------------------
    // CAPTURE FULL MONITOR
    // ------------------------------------------------------------

    final screenshot =
        await ScreenshotDesktop.instance.takeScreenshot(
      monitors.first,
    );

    if (screenshot.isEmpty) {
      throw Exception(
        'Screenshot capture returned empty data.',
      );
    }

    // ------------------------------------------------------------
    // DECODE IMAGE
    // ------------------------------------------------------------

    final codec = await ui.instantiateImageCodec(
      screenshot,
    );

    final frame = await codec.getNextFrame();

    final image = frame.image;

    try {
      // ----------------------------------------------------------
      // COORDINATE CONVERSION
      // ----------------------------------------------------------

      final safeOverlayWidth =
          overlaySize.width > 0
              ? overlaySize.width
              : 1.0;

      final safeOverlayHeight =
          overlaySize.height > 0
              ? overlaySize.height
              : 1.0;

      final scaleX =
          image.width / safeOverlayWidth;

      final scaleY =
          image.height / safeOverlayHeight;

      int left =
          (region.left * scaleX).floor();

      int top =
          (region.top * scaleY).floor();

      int right =
          (region.right * scaleX).ceil();

      int bottom =
          (region.bottom * scaleY).ceil();

      // ----------------------------------------------------------
      // CLAMP
      // ----------------------------------------------------------

      left = left.clamp(
        0,
        image.width - 1,
      );

      top = top.clamp(
        0,
        image.height - 1,
      );

      right = right.clamp(
        left + 1,
        image.width,
      );

      bottom = bottom.clamp(
        top + 1,
        image.height,
      );

      final cropWidth =
          right - left;

      final cropHeight =
          bottom - top;

      // ----------------------------------------------------------
      // 0 x 0 PROTECTION
      // ----------------------------------------------------------

      if (cropWidth <= 0 ||
          cropHeight <= 0) {
        throw Exception(
          'Selected area has zero size.',
        );
      }

      // ----------------------------------------------------------
      // CROP
      // ----------------------------------------------------------

      final recorder =
          ui.PictureRecorder();

      final canvas = Canvas(recorder);

      final paint = Paint();

      final sourceRect = Rect.fromLTWH(
        left.toDouble(),
        top.toDouble(),
        cropWidth.toDouble(),
        cropHeight.toDouble(),
      );

      final destinationRect =
          Rect.fromLTWH(
        0,
        0,
        cropWidth.toDouble(),
        cropHeight.toDouble(),
      );

      canvas.drawImageRect(
        image,
        sourceRect,
        destinationRect,
        paint,
      );

      final picture =
          recorder.endRecording();

      final croppedImage =
          await picture.toImage(
        cropWidth,
        cropHeight,
      );

      try {
        // --------------------------------------------------------
        // PNG ENCODE
        // --------------------------------------------------------

        final byteData =
            await croppedImage.toByteData(
          format: ui.ImageByteFormat.png,
        );

        if (byteData == null) {
          throw Exception(
            'Could not create selected screenshot.',
          );
        }

        // --------------------------------------------------------
        // SAVE
        // --------------------------------------------------------

        final directory =
            await _getScreenshotDirectory();

        final now = DateTime.now();

        final fileName =
            'Screenshot_Area_'
            '${now.year}'
            '${now.month.toString().padLeft(2, '0')}'
            '${now.day.toString().padLeft(2, '0')}_'
            '${now.hour.toString().padLeft(2, '0')}'
            '${now.minute.toString().padLeft(2, '0')}'
            '${now.second.toString().padLeft(2, '0')}_'
            '${now.millisecond.toString().padLeft(3, '0')}.png';

        final file = File(
          '${directory.path}\\$fileName',
        );

        await file.writeAsBytes(
          byteData.buffer.asUint8List(),
          flush: true,
        );

        debugPrint(
          'Area screenshot saved: ${file.path}',
        );

        return file.path;
      } finally {
        croppedImage.dispose();
        picture.dispose();
      }
    } finally {
      image.dispose();
      codec.dispose();
    }
  }

  // ============================================================
  // LOAD RECENT SCREENSHOTS
  // ============================================================

  Future<List<ScreenshotModel>>
      getRecentScreenshots() async {
    final directoryPath =
        _screenshotDirectoryPath;

    if (directoryPath == null) {
      return [];
    }

    final directory =
        Directory(directoryPath);

    if (!await directory.exists()) {
      return [];
    }

    final entities =
        await directory.list().toList();

    final screenshots =
        <ScreenshotModel>[];

    for (final entity in entities) {
      if (entity is! File) {
        continue;
      }

      final path =
          entity.path.toLowerCase();

      if (!path.endsWith('.bmp') &&
          !path.endsWith('.png')) {
        continue;
      }

      try {
        final modified =
            await entity.lastModified();

        screenshots.add(
          ScreenshotModel(
            file: entity,
            createdAt: modified,
          ),
        );
      } catch (e) {
        debugPrint(
          'Could not read screenshot: ${entity.path} - $e',
        );
      }
    }

    screenshots.sort(
      (a, b) =>
          b.createdAt.compareTo(
        a.createdAt,
      ),
    );

    return screenshots;
  }
}