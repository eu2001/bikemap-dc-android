import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

/// On-device cache for POIs and infra features, mirroring the iOS 24h-TTL
/// disk-cache layer. Stored as JSON files in the app's documents directory.
class LocalCache {
  static const _ttl = Duration(hours: 24);

  static Future<Directory> _dir() async {
    return getApplicationDocumentsDirectory();
  }

  static Future<File> _file(String name) async {
    final d = await _dir();
    return File('${d.path}/$name');
  }

  /// Write a list of JSON rows to disk, wrapped with a timestamp.
  static Future<void> save(String name, List<Map<String, dynamic>> rows) async {
    try {
      final f = await _file(name);
      final body = jsonEncode({
        'timestamp': DateTime.now().toUtc().toIso8601String(),
        'rows': rows,
      });
      await f.writeAsString(body);
    } catch (e) {
      debugPrint('LocalCache.save($name) error: $e');
    }
  }

  /// Returns (rows, isFresh). `null` rows means no cache. `isFresh` is true if
  /// the cache is younger than the TTL — callers should still show stale
  /// cache while refreshing in the background.
  static Future<(List<Map<String, dynamic>>?, bool)> load(String name) async {
    try {
      final f = await _file(name);
      if (!await f.exists()) return (null, false);
      final raw = await f.readAsString();
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      final ts = DateTime.parse(decoded['timestamp'] as String);
      final age = DateTime.now().toUtc().difference(ts);
      final rows = (decoded['rows'] as List).cast<Map<String, dynamic>>();
      return (rows, age < _ttl);
    } catch (e) {
      debugPrint('LocalCache.load($name) error: $e');
      return (null, false);
    }
  }
}
