import 'dart:convert';
import 'package:http/browser_client.dart';
import 'package:web/web.dart' as web;

typedef JsonMap = Map<String, dynamic>;

class ApiFailure implements Exception {
  final String message;
  final List<String> details;
  final int status;
  ApiFailure(this.message, this.status, [this.details = const []]);
  @override
  String toString() => [message, ...details].join('\n');
}

class Api {
  final BrowserClient client = BrowserClient()..withCredentials = true;
  static const base = String.fromEnvironment('API_BASE', defaultValue: '');
  String csrf = '';
  Future<JsonMap> request(String method, String path, [JsonMap? data]) async {
    final uri = Uri.parse('$base/api/$path');
    final headers = {'Content-Type': 'application/json', if (csrf.isNotEmpty) 'X-CSRF-Token': csrf};
    try {
      final response = await (switch (method) {
        'POST' => client.post(uri, headers: headers, body: jsonEncode(data ?? {})),
        'PUT' => client.put(uri, headers: headers, body: jsonEncode(data ?? {})),
        'DELETE' => client.delete(uri, headers: headers),
        _ => client.get(uri, headers: headers),
      }).timeout(const Duration(seconds: 25));
      final result = jsonDecode(response.body) as JsonMap;
      if (response.statusCode >= 400) {
        throw ApiFailure(result['error'] as String? ?? 'Request failed.', response.statusCode, (result['details'] as List? ?? []).map((e) => e.toString()).toList());
      }
      if (result['csrf'] != null) csrf = result['csrf'] as String;
      return result;
    } on ApiFailure { rethrow; }
    catch (_) { throw ApiFailure('Could not reach T4C. Check the server connection, then try again.', 0); }
  }

  void report(String kind, JsonMap filters, {bool pdf = false}) {
    final params = {'kind': kind, if (pdf) 'format': 'pdf', for (final e in filters.entries) if (e.value.toString().isNotEmpty) e.key: e.value.toString()};
    final url = Uri.parse('$base/api/report').replace(queryParameters: params).toString();
    web.window.open(url, '_blank', 'noopener');
  }
}
