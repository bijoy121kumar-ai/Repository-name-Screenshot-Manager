import 'dart:io';

class ScreenshotModel {
  final File file;
  final DateTime createdAt;

  ScreenshotModel({
    required this.file,
    required this.createdAt,
  });
}