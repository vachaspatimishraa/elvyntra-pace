import 'dart:async';
import 'dart:convert';
import 'package:http/http.dart' as http;

class PaceApiException implements Exception {
  PaceApiException(this.message, {this.statusCode});
  final String message;
  final int? statusCode;

  @override
  String toString() => message;
}

/// Live HTTP client with explicit 8s timeout (Production-Readiness #29).
class PaceApiClient {
  PaceApiClient({
    this.baseUrl = const String.fromEnvironment(
      'PACE_API_URL',
      defaultValue: 'http://localhost:4000',
    ),
  });

  final String baseUrl;
  String? accessToken;
  static const _timeout = Duration(seconds: 8);

  Map<String, String> _headers({String? idempotencyKey}) => {
        'Content-Type': 'application/json',
        if (accessToken != null && accessToken!.isNotEmpty) 'Authorization': 'Bearer $accessToken',
        if (idempotencyKey != null && idempotencyKey.isNotEmpty) 'Idempotency-Key': idempotencyKey,
      };

  Future<Map<String, dynamic>> _send(
    String method,
    String path, {
    Map<String, dynamic>? body,
    String? idempotencyKey,
  }) async {
    try {
      final uri = Uri.parse('$baseUrl$path');
      final headers = _headers(idempotencyKey: idempotencyKey);
      late final http.Response res;
      if (method == 'GET') {
        res = await http.get(uri, headers: headers).timeout(_timeout);
      } else if (method == 'POST') {
        res = await http.post(uri, headers: headers, body: jsonEncode(body ?? {})).timeout(_timeout);
      } else if (method == 'PATCH') {
        res = await http.patch(uri, headers: headers, body: jsonEncode(body ?? {})).timeout(_timeout);
      } else if (method == 'PUT') {
        res = await http.put(uri, headers: headers, body: jsonEncode(body ?? {})).timeout(_timeout);
      } else {
        res = await http.delete(uri, headers: headers).timeout(_timeout);
      }

      final data = res.body.isNotEmpty
          ? jsonDecode(res.body) as Map<String, dynamic>
          : <String, dynamic>{};
      if (res.statusCode >= 400) {
        throw PaceApiException(
          (data['error'] ?? 'Request failed. Please try again.') as String,
          statusCode: res.statusCode,
        );
      }
      return data;
    } on TimeoutException {
      throw PaceApiException('Request took too long — please check your connection and try again.');
    } catch (e) {
      if (e is PaceApiException) rethrow;
      throw PaceApiException('Server unreachable. You can keep working offline.');
    }
  }

  Future<Map<String, dynamic>> get(String path) => _send('GET', path);

  Future<Map<String, dynamic>> post(String path, Map<String, dynamic> body, {String? idempotencyKey}) =>
      _send('POST', path, body: body, idempotencyKey: idempotencyKey);

  Future<Map<String, dynamic>> patch(String path, Map<String, dynamic> body) =>
      _send('PATCH', path, body: body);

  Future<Map<String, dynamic>> put(String path, Map<String, dynamic> body) =>
      _send('PUT', path, body: body);

  Future<Map<String, dynamic>> delete(String path) => _send('DELETE', path);
}
