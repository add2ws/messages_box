class Message {
  const Message({
    required this.id,
    required this.title,
    required this.summary,
    this.body,
    required this.sentAt,
    required this.receivedAt,
    this.read = false,
  });

  final String id;
  final String title;
  final String summary;
  final String? body;
  final DateTime sentAt;
  final DateTime receivedAt;
  final bool read;

  bool get hasBody => body != null && body!.isNotEmpty;

  Message copyWith({
    String? id,
    String? title,
    String? summary,
    String? body,
    bool clearBody = false,
    DateTime? sentAt,
    DateTime? receivedAt,
    bool? read,
  }) {
    return Message(
      id: id ?? this.id,
      title: title ?? this.title,
      summary: summary ?? this.summary,
      body: clearBody ? null : (body ?? this.body),
      sentAt: sentAt ?? this.sentAt,
      receivedAt: receivedAt ?? this.receivedAt,
      read: read ?? this.read,
    );
  }

  Map<String, Object?> toDbMap() {
    return {
      'id': id,
      'title': title,
      'summary': summary,
      'body': body,
      'sent_at': sentAt.millisecondsSinceEpoch,
      'received_at': receivedAt.millisecondsSinceEpoch,
      'read': read ? 1 : 0,
    };
  }

  factory Message.fromDbMap(Map<String, Object?> map) {
    return Message(
      id: map['id'] as String,
      title: map['title'] as String,
      summary: map['summary'] as String,
      body: map['body'] as String?,
      sentAt: DateTime.fromMillisecondsSinceEpoch(map['sent_at'] as int),
      receivedAt: DateTime.fromMillisecondsSinceEpoch(map['received_at'] as int),
      read: (map['read'] as int? ?? 0) != 0,
    );
  }

  factory Message.fromApiJson(
    Map<String, dynamic> json, {
    DateTime? receivedAt,
  }) {
    final rawId = json['id'] ?? json['messageId'];
    if (rawId is! String || rawId.trim().isEmpty) {
      throw const FormatException('Missing message id in API payload');
    }

    final rawTitle = json['title'];
    final rawSummary = json['summary'];
    final rawBody = json['body'];

    return Message(
      id: rawId.trim(),
      title: rawTitle is String && rawTitle.isNotEmpty ? rawTitle : '未命名消息',
      summary: rawSummary is String ? rawSummary : '',
      body: rawBody is String ? rawBody : null,
      sentAt: parseTimestamp(json['sentAt']),
      receivedAt: receivedAt ?? DateTime.now(),
      read: false,
    );
  }

  static DateTime parseTimestamp(Object? raw) {
    if (raw is int) {
      return DateTime.fromMillisecondsSinceEpoch(raw);
    }
    if (raw is num) {
      return DateTime.fromMillisecondsSinceEpoch(raw.toInt());
    }
    if (raw is String && raw.trim().isNotEmpty) {
      final trimmed = raw.trim();
      final asInt = int.tryParse(trimmed);
      if (asInt != null) {
        return DateTime.fromMillisecondsSinceEpoch(asInt);
      }
      final parsed = DateTime.tryParse(trimmed);
      if (parsed != null) {
        return parsed.toLocal();
      }
    }
    return DateTime.now();
  }
}
