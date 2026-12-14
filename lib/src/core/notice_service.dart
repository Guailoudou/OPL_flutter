import 'dart:convert';

import 'remote_json.dart';

class Notice {
  Notice({
    required this.title,
    required this.content,
    required this.time,
  });

  final String title;
  final String content;
  final String time;

  factory Notice.fromJson(Map<String, dynamic> json) {
    return Notice(
      title: json['title'] as String? ?? '',
      content: json['content'] as String? ?? '',
      time: json['time'] as String? ?? '',
    );
  }
}

class NoticeResponse {
  NoticeResponse({required this.notices});

  final List<Notice> notices;

  factory NoticeResponse.fromJson(Map<String, dynamic> json) {
    final noticesJson = json['notices'] as List? ?? [];
    return NoticeResponse(
      notices: noticesJson
          .whereType<Map>()
          .map((e) => Notice.fromJson(e.cast<String, dynamic>()))
          .toList(),
    );
  }
}

class NoticeService {
  Future<NoticeResponse?> fetchNotices() async {
    try {
      return await fetchOplFile('json/notice.json', (body) {
        final decoded = jsonDecode(body) as Map<String, dynamic>;
        if (decoded['notices'] is! List) throw const FormatException('Invalid notices');
        return NoticeResponse.fromJson(decoded);
      });
    } catch (e) {
      return null;
    }
  }
}
