import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

class BakeryApiError implements Exception {
  const BakeryApiError(this.message, [this.status]);
  final String message;
  final int? status;
  @override
  String toString() => message;
}

String dateKey(DateTime value) =>
    '${value.year.toString().padLeft(4, '0')}-'
    '${value.month.toString().padLeft(2, '0')}-'
    '${value.day.toString().padLeft(2, '0')}';

List<Map<String, dynamic>> records(Object? input) =>
    ((input as List?) ?? []).cast<Map<String, dynamic>>();

class BakeryApi {
  BakeryApi(this.base, {http.Client? client}) : _http = client ?? http.Client();

  static const configured = String.fromEnvironment('WTTB_API_URL');
  final Uri base;
  final http.Client _http;
  String? token;
  Future<String> Function()? refreshAccessToken;

  bool get canRememberSession =>
      base.scheme == 'https' ||
      (kDebugMode &&
          base.scheme == 'http' &&
          ['127.0.0.1', 'localhost', '::1'].contains(base.host));

  static BakeryApi? fromConfiguration([String? override]) {
    if (configured.isEmpty) return null;
    final uri = Uri.tryParse(override ?? configured);
    if (uri == null ||
        uri.host.isEmpty ||
        uri.hasQuery ||
        uri.userInfo.isNotEmpty ||
        (uri.scheme != 'https' &&
            !(kDebugMode && uri.scheme == 'http' && _private(uri.host)))) {
      throw const BakeryApiError('Check the bakery server address.');
    }
    return BakeryApi(uri);
  }

  static bool _private(String host) {
    if (host == 'localhost' || host == '::1') return true;
    final parts = host.split('.').map(int.tryParse).toList();
    if (parts.length != 4 ||
        parts.any((part) => part == null || part < 0 || part > 255)) {
      return false;
    }
    return parts[0] == 127 ||
        parts[0] == 10 ||
        (parts[0] == 192 && parts[1] == 168) ||
        (parts[0] == 172 && parts[1]! >= 16 && parts[1]! <= 31);
  }

  Future<Map<String, dynamic>> request(
    String method,
    String route, {
    Map<String, dynamic>? body,
    Map<String, String> headers = const {},
  }) async {
    final access = route.startsWith('auth/') ? null : token;
    final renew = refreshAccessToken;
    try {
      return await _send(method, route, body, headers, access);
    } on BakeryApiError catch (error) {
      if (error.status != 401 ||
          access == null ||
          renew == null ||
          !identical(renew, refreshAccessToken)) {
        rethrow;
      }
      if (token == access) {
        final renewed = await renew();
        if (!identical(renew, refreshAccessToken)) rethrow;
        if (token == access) token = renewed;
      }
      if (token == null || !identical(renew, refreshAccessToken)) rethrow;
      return _send(method, route, body, headers, token);
    }
  }

  Future<Map<String, dynamic>> _send(
    String method,
    String route,
    Map<String, dynamic>? body,
    Map<String, String> headers,
    String? access,
  ) async {
    try {
      final uri = base.replace(
        path: '${base.path.replaceFirst(RegExp(r'/$'), '')}/api/$route',
      );
      final request = http.Request(method, uri)
        ..followRedirects = false
        ..headers.addAll({'Accept': 'application/json', ...headers});
      if (route == 'shop') request.headers['X-WTTB-Catalog-Version'] = '4';
      if (access != null) request.headers['Authorization'] = 'Bearer $access';
      if (body != null) {
        request.headers['Content-Type'] = 'application/json';
        request.body = jsonEncode(body);
      }
      final response = await _http
          .send(request)
          .then(http.Response.fromStream)
          .timeout(const Duration(seconds: 15));
      if (response.statusCode == 204) return {};
      final decoded = jsonDecode(response.body) as Map<String, dynamic>;
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw BakeryApiError(
          decoded['error'] as String? ?? 'The bakery server returned an error.',
          response.statusCode,
        );
      }
      return decoded;
    } on FormatException {
      throw const BakeryApiError('The bakery server sent an unexpected reply.');
    } on http.ClientException {
      throw const BakeryApiError(
        'Couldn’t reach the bakery server. Check Wi-Fi and try again.',
      );
    } on TimeoutException {
      throw const BakeryApiError('The bakery server took too long. Try again.');
    }
  }

  void close() => _http.close();
}
