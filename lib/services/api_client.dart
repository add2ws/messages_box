import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import '../models/message.dart';

enum ApiErrorKind {
  invalidConfig,
  unauthorized,
  notFound,
  network,
  server,
  invalidResponse,
}

class ApiException implements Exception {
  const ApiException({
    required this.kind,
    required this.message,
    this.statusCode,
  });

  final ApiErrorKind kind;
  final String message;
  final int? statusCode;

  @override
  String toString() => 'ApiException($kind, status=$statusCode): $message';
}

class ApiClient {
  ApiClient({
    http.Client? httpClient,
    this.timeout = const Duration(seconds: 15),
  }) : _httpClient = httpClient ?? http.Client();

  final http.Client _httpClient;
  final Duration timeout;

  Uri _buildUri(String baseUrl, String path, [Map<String, String>? query]) {
    final trimmed = baseUrl.trim().replaceAll(RegExp(r'/+$'), '');
    if (trimmed.isEmpty) {
      throw const ApiException(
        kind: ApiErrorKind.invalidConfig,
        message: '尚未配置后端 API 地址，请先到设置页填写。',
      );
    }
    final parsed = Uri.tryParse(trimmed);
    if (parsed == null ||
        !(parsed.scheme == 'http' || parsed.scheme == 'https') ||
        parsed.host.isEmpty) {
      throw const ApiException(
        kind: ApiErrorKind.invalidConfig,
        message: '后端 API 地址格式无效，请以 https:// 开头。',
      );
    }
    final normalizedPath = path.startsWith('/') ? path : '/$path';
    final joinedPath = '${parsed.path.replaceAll(RegExp(r'/+$'), '')}$normalizedPath';
    return parsed.replace(
      path: joinedPath,
      queryParameters: query == null || query.isEmpty ? null : query,
    );
  }

  Map<String, String> _buildHeaders(String? apiToken) {
    final headers = <String, String>{
      'Accept': 'application/json',
    };
    final token = apiToken?.trim() ?? '';
    if (token.isNotEmpty) {
      headers['Authorization'] = 'Bearer $token';
    }
    return headers;
  }

  Future<http.Response> _get(Uri uri, Map<String, String> headers) async {
    try {
      return await _httpClient.get(uri, headers: headers).timeout(timeout);
    } on TimeoutException {
      throw const ApiException(
        kind: ApiErrorKind.network,
        message: '请求超时，请检查网络连接或后端地址。',
      );
    } on SocketException catch (e) {
      throw ApiException(
        kind: ApiErrorKind.network,
        message: '网络连接失败：${e.message}',
      );
    } on http.ClientException catch (e) {
      throw ApiException(
        kind: ApiErrorKind.network,
        message: 'HTTP 请求失败：${e.message}',
      );
    }
  }

  Future<bool> checkHealth(String baseUrl) async {
    final uri = _buildUri(baseUrl, '/health');
    final resp = await _get(uri, const {'Accept': 'application/json'});
    if (resp.statusCode != 200) {
      throw ApiException(
        kind: ApiErrorKind.server,
        statusCode: resp.statusCode,
        message: '健康检查失败（HTTP ${resp.statusCode}）',
      );
    }
    try {
      final decoded = jsonDecode(utf8.decode(resp.bodyBytes));
      return decoded is Map<String, dynamic> && decoded['ok'] == true;
    } on FormatException {
      throw const ApiException(
        kind: ApiErrorKind.invalidResponse,
        message: '健康检查响应不是有效 JSON。',
      );
    }
  }

  Future<List<Message>> fetchMessages({
    required String baseUrl,
    String? apiToken,
    int? sinceMs,
    int? beforeMs,
    int limit = 50,
  }) async {
    final query = <String, String>{
      'limit': limit.toString(),
      if (sinceMs != null) 'since': sinceMs.toString(),
      if (beforeMs != null) 'before': beforeMs.toString(),
    };
    final uri = _buildUri(baseUrl, '/api/messages', query);
    final resp = await _get(uri, _buildHeaders(apiToken));
    _throwIfHttpError(resp);

    try {
      final decoded = jsonDecode(utf8.decode(resp.bodyBytes));
      if (decoded is! Map<String, dynamic> || decoded['items'] is! List) {
        throw const ApiException(
          kind: ApiErrorKind.invalidResponse,
          message: '消息列表响应格式异常。',
        );
      }
      final items = decoded['items'] as List;
      final now = DateTime.now();
      return items
          .whereType<Map<String, dynamic>>()
          .map((item) => Message.fromApiJson(item, receivedAt: now))
          .toList(growable: false);
    } on FormatException catch (e) {
      throw ApiException(
        kind: ApiErrorKind.invalidResponse,
        message: '解析消息列表失败：${e.message}',
      );
    }
  }

  Future<Message> fetchMessageDetail({
    required String baseUrl,
    String? apiToken,
    required String id,
  }) async {
    final encodedId = Uri.encodeComponent(id);
    final uri = _buildUri(baseUrl, '/api/messages/$encodedId');
    final resp = await _get(uri, _buildHeaders(apiToken));
    _throwIfHttpError(resp);

    try {
      final decoded = jsonDecode(utf8.decode(resp.bodyBytes));
      if (decoded is! Map<String, dynamic>) {
        throw const ApiException(
          kind: ApiErrorKind.invalidResponse,
          message: '消息详情响应格式异常。',
        );
      }
      return Message.fromApiJson(decoded, receivedAt: DateTime.now());
    } on FormatException catch (e) {
      throw ApiException(
        kind: ApiErrorKind.invalidResponse,
        message: '解析消息详情失败：${e.message}',
      );
    }
  }

  void _throwIfHttpError(http.Response resp) {
    if (resp.statusCode >= 200 && resp.statusCode < 300) {
      return;
    }
    if (resp.statusCode == 401 || resp.statusCode == 403) {
      throw ApiException(
        kind: ApiErrorKind.unauthorized,
        statusCode: resp.statusCode,
        message: 'API 鉴权失败（HTTP ${resp.statusCode}），请检查设置页中的 API Token。',
      );
    }
    if (resp.statusCode == 404) {
      throw ApiException(
        kind: ApiErrorKind.notFound,
        statusCode: resp.statusCode,
        message: '消息不存在或已被服务端移除（HTTP 404）。',
      );
    }
    throw ApiException(
      kind: ApiErrorKind.server,
      statusCode: resp.statusCode,
      message: '服务端返回错误（HTTP ${resp.statusCode}）。',
    );
  }
}
