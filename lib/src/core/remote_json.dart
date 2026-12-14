import 'dart:convert';

import 'package:http/http.dart' as http;

import 'url_config.dart';

const Duration remoteJsonTimeout = Duration(seconds: 5);

// Validate before accepting a mirror: HTTP 200 can also be an HTML error page.
Future<T> fetchOplFile<T>(String path, T Function(String) parse) async {
  final bases = UrlConfig.oplBases;
  for (final base in bases) {
    final client = http.Client();
    try {
      final response = await client.get(Uri.parse('$base$path')).timeout(remoteJsonTimeout);
      if (response.statusCode != 200) throw StateError('HTTP ${response.statusCode}');
      final body = utf8.decode(response.bodyBytes).trim();
      if (body.isEmpty || RegExp(r'^<(?:!doctype|html)', caseSensitive: false).hasMatch(body)) {
        throw const FormatException('Invalid OPL resource');
      }
      return parse(body);
    } catch (_) {
      if (base == bases.last) rethrow;
    } finally {
      client.close();
    }
  }
  throw StateError('No OPL source');
}

/// Reads one JSON object from the static data directory.
Future<Map<String, dynamic>> fetchJsonDocument(String url) async {
  final client = http.Client();
  try {
    final response =
        await client.get(Uri.parse(url)).timeout(remoteJsonTimeout);
    if (response.statusCode != 200) {
      throw StateError('Failed to fetch $url: HTTP ${response.statusCode}');
    }

    final decoded = jsonDecode(response.body);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('The JSON root must be an object');
    }
    return decoded;
  } finally {
    client.close();
  }
}
