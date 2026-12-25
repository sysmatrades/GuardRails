import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import '../models/models.dart';

class ApiException implements Exception {
  ApiException(this.message, {this.statusCode});

  final String message;
  final int? statusCode;

  bool get isUnauthorized => statusCode == 401;

  @override
  String toString() => message;
}

class UnauthorizedException extends ApiException {
  UnauthorizedException([super.message = 'Your session has expired. Sign in again.'])
      : super(statusCode: 401);
}

/// Thin client for the GuardRails `/api/mobile` API.
class ApiClient {
  ApiClient({
    required String baseUrl,
    http.Client? httpClient,
    this.timeout = const Duration(seconds: 25),
  })  : baseUrl = baseUrl.replaceAll(RegExp(r'/+$'), ''),
        _http = httpClient ?? http.Client();

  String baseUrl;
  String? token;
  final Duration timeout;
  final http.Client _http;

  void close() => _http.close();

  Map<String, String> _headers({bool json = true}) {
    final headers = <String, String>{'Accept': 'application/json'};
    if (json) headers['Content-Type'] = 'application/json';
    final t = token;
    if (t != null && t.isNotEmpty) headers['Authorization'] = 'Bearer $t';
    return headers;
  }

  Uri _uri(String path, [Map<String, String>? query]) {
    final uri = Uri.parse('$baseUrl$path');
    if (query == null || query.isEmpty) return uri;
    return uri.replace(queryParameters: {...uri.queryParameters, ...query});
  }

  Future<http.Response> _send(
    Future<http.Response> Function() request, {
    Set<int> ok = const {200},
  }) async {
    late http.Response response;
    try {
      response = await request().timeout(timeout);
    } on TimeoutException {
      throw ApiException('GuardRails did not respond in time. Check your connection and retry.');
    } on SocketException catch (e) {
      throw ApiException('Could not reach GuardRails (${e.message}). Check your connection.');
    } on HandshakeException {
      throw ApiException('Secure connection to GuardRails failed.');
    } on http.ClientException catch (e) {
      throw ApiException('Network error: ${e.message}');
    } on IOException catch (e) {
      throw ApiException('Network error: $e');
    }

    if (!ok.contains(response.statusCode)) {
      _throwFor(response);
    }
    return response;
  }

  Never _throwFor(http.Response response) {
    final status = response.statusCode;
    String message = 'Request failed ($status).';
    try {
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (decoded is Map<String, dynamic>) {
        final detail = decoded['detail'] ?? decoded['error'] ?? decoded['message'];
        if (detail is String && detail.trim().isNotEmpty) {
          message = detail.trim();
        } else if (detail is List) {
          final parts = detail
              .whereType<Map>()
              .map((e) => e['msg']?.toString() ?? '')
              .where((e) => e.isNotEmpty)
              .toList();
          if (parts.isNotEmpty) message = parts.join(', ');
        }
      }
    } catch (_) {
      // Non-JSON error bodies (proxy pages, HTML) keep the generic message.
    }
    if (status == 401) throw UnauthorizedException(message);
    if (status == 403) {
      throw ApiException(message == 'Request failed ($status).' ? 'Not allowed.' : message, statusCode: status);
    }
    if (status >= 500) {
      throw ApiException(
        message == 'Request failed ($status).' ? 'GuardRails is having trouble ($status). Try again shortly.' : message,
        statusCode: status,
      );
    }
    throw ApiException(message, statusCode: status);
  }

  Map<String, dynamic> _decode(http.Response response) {
    if (response.bodyBytes.isEmpty) return const {};
    try {
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (decoded is Map<String, dynamic>) return decoded;
      return {'data': decoded};
    } catch (_) {
      throw ApiException('GuardRails returned an unexpected response.');
    }
  }

  Future<Map<String, dynamic>> _get(
    String path, [
    Map<String, String>? query,
    Set<int> ok = const {200},
  ]) async {
    final res = await _send(
      () => _http.get(_uri(path, query), headers: _headers(json: false)),
      ok: ok,
    );
    return _decode(res);
  }

  Future<Map<String, dynamic>> _post(
    String path,
    Map<String, dynamic> body, {
    Set<int> ok = const {200},
  }) async {
    final res = await _send(
      () => _http.post(_uri(path), headers: _headers(), body: jsonEncode(body)),
      ok: ok,
    );
    return _decode(res);
  }

  // -------------------------------------------------------------------------
  // Auth
  // -------------------------------------------------------------------------

  Future<AuthConfig> authConfig() async {
    return AuthConfig.fromJson(await _get('/api/mobile/auth/config'));
  }

  Future<AuthSession> exchangeTicket(String ticket) async {
    final json = await _post('/api/mobile/auth/exchange', {'ticket': ticket});
    return AuthSession.fromJson(json);
  }

  Future<MobileMe> me() async {
    return MobileMe.fromJson(await _get('/api/mobile/me'));
  }

  Future<void> logout() async {
    try {
      await _post('/api/mobile/logout', const {});
    } catch (_) {
      // Stateless sessions: the device clears the token regardless.
    }
  }

  // -------------------------------------------------------------------------
  // Accounts / trading data
  // -------------------------------------------------------------------------

  Future<AccountsResponse> accounts() async {
    return AccountsResponse.fromJson(await _get('/api/mobile/accounts'));
  }

  Future<CopyStatus> copy() async {
    return CopyStatus.fromJson(await _get('/api/mobile/copy'));
  }

  Future<CopyStatus> updateCopy({
    required String master,
    required List<String> slaves,
    required bool enabled,
  }) async {
    return CopyStatus.fromJson(await _post('/api/mobile/copy', {
      'master': master,
      'slaves': slaves,
      'enabled': enabled,
    }));
  }

  Future<PositionsResponse> positions(String account) async {
    final json = await _get('/api/mobile/positions', {'account': account});
    return PositionsResponse.fromJson(json);
  }

  Future<HistoryResponse> history(String account, {int limit = 100}) async {
    final json = await _get('/api/mobile/history', {
      'account': account,
      'limit': '$limit',
    });
    return HistoryResponse.fromJson(json);
  }

  Future<CandlesResponse> candles(
    String account,
    String symbol,
    String timeframe, {
    int count = 300,
  }) async {
    final json = await _get('/api/mobile/candles', {
      'account': account,
      'symbol': symbol,
      'timeframe': timeframe,
      'count': '$count',
    });
    return CandlesResponse.fromJson(json);
  }

  Future<QuotesResponse> quotes(String account, String symbol) async {
    final json = await _get('/api/mobile/quotes', {
      'account': account,
      'symbol': symbol,
    });
    return QuotesResponse.fromJson(json);
  }

  Future<TradeResult> trade({
    required String account,
    required String symbol,
    required String side,
    required String kind,
    double? price,
    double? sl,
    double? tp,
  }) async {
    final json = await _post(
      '/api/mobile/trade',
      {
        'account': account,
        'symbol': symbol,
        'side': side,
        'kind': kind,
        'price': price,
        'sl': sl,
        'tp': tp,
      },
      ok: const {200, 202},
    );
    return TradeResult.fromJson(json);
  }

  Future<TradeResult> closePosition(String account, String ticket) async {
    final json = await _post('/api/mobile/trade/close', {
      'account': account,
      'ticket': ticket,
    });
    return TradeResult.fromJson({
      ...json,
      'confirmed': true,
      'ok': json['ok'] ?? true,
    });
  }

  Future<TradeResult> breakevenPosition(String account, String ticket) async {
    final json = await _post('/api/mobile/trade/breakeven', {
      'account': account,
      'ticket': ticket,
    });
    return TradeResult.fromJson({
      ...json,
      'confirmed': true,
      'ok': json['ok'] ?? true,
    });
  }

  Future<TradeResult> cancelPending(String account, String ticket) async {
    final json = await _post('/api/mobile/trade/cancel', {
      'account': account,
      'ticket': ticket,
    });
    return TradeResult.fromJson({
      ...json,
      'confirmed': true,
      'ok': json['ok'] ?? true,
    });
  }
}
