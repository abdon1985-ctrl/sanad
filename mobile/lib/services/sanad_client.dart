import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';

class SanadConfig {
  final String mode; // 'local' | 'remote'
  final String serverUrl;
  final String apiKey;

  const SanadConfig({
    this.mode = 'local',
    this.serverUrl = 'http://10.0.2.2:8000',
    this.apiKey = 'dev-key-change-me',
  });

  bool get isRemote => mode == 'remote';

  SanadConfig copyWith({String? mode, String? serverUrl, String? apiKey}) {
    return SanadConfig(
      mode: mode ?? this.mode,
      serverUrl: serverUrl ?? this.serverUrl,
      apiKey: apiKey ?? this.apiKey,
    );
  }
}

class SanadException implements Exception {
  final String message;
  const SanadException(this.message);

  @override
  String toString() => message;
}

class SanadClient {
  static const MethodChannel _channel = MethodChannel('org.sanad/engine');

  SanadConfig config = const SanadConfig();
  bool _localInitialized = false;

  Future<SanadConfig> loadConfig() async {
    try {
      final raw = await _channel.invokeMapMethod<String, dynamic>('getConfig');
      if (raw != null) {
        config = SanadConfig(
          mode: (raw['mode'] as String?) ?? 'local',
          serverUrl: (raw['serverUrl'] as String?) ?? 'http://10.0.2.2:8000',
          apiKey: (raw['apiKey'] as String?) ?? 'dev-key-change-me',
        );
      }
    } catch (_) {
      // Fallback to default local config on non-Android hosts/tests.
    }
    return config;
  }

  Future<void> saveConfig(SanadConfig next) async {
    config = next;
    await _channel.invokeMethod('saveConfig', {
      'mode': next.mode,
      'serverUrl': next.serverUrl,
      'apiKey': next.apiKey,
    });
  }

  Future<void> ensureInitialized() async {
    if (config.isRemote || _localInitialized) return;
    final raw = await _channel.invokeMethod<String>('init');
    final decoded = _decodeEnvelope(raw);
    if (decoded['ok'] != true) {
      throw SanadException(decoded['error']?.toString() ?? 'فشل تشغيل محرك سند المحلي');
    }
    _localInitialized = true;
  }

  Future<Map<String, dynamic>> dashboard() => _dispatch('dashboard', method: 'GET', path: '/dashboard');

  Future<Map<String, dynamic>> ledger({int limit = 100}) =>
      _dispatch('ledger', payload: {'limit': limit}, method: 'GET', path: '/ledger?limit=$limit');

  Future<Map<String, dynamic>> verify() => _dispatch('verify', method: 'GET', path: '/verify');

  Future<Map<String, dynamic>> tamperTestCopy() =>
      _dispatch('tamper_test_copy', method: 'POST', path: '/tamper-test');

  Future<Map<String, dynamic>> sealCheckpoint() => _dispatch('seal', method: 'POST', path: '/seal');

  Future<Map<String, dynamic>> getPreAuth() =>
      _dispatch('get_pre_auth', method: 'GET', path: '/pre-auth');

  Future<Map<String, dynamic>> updatePreAuth({
    required int autoLimitMinor,
    required int dailyBudgetMinor,
    required String currency,
    required List<String> blockedCategories,
  }) =>
      _dispatch(
        'update_pre_auth',
        payload: {
          'auto_limit_minor': autoLimitMinor,
          'daily_budget_minor': dailyBudgetMinor,
          'currency': currency,
          'blocked_categories': blockedCategories,
        },
        method: 'PUT',
        path: '/pre-auth',
      );

  Future<Map<String, dynamic>> signPreAuth({String approver = 'mobile_owner'}) =>
      _dispatch(
        'sign_pre_auth',
        payload: {'approver': approver},
        method: 'POST',
        path: '/pre-auth/sign',
      );

  Future<Map<String, dynamic>> tamperPreAuth() =>
      _dispatch('tamper_pre_auth', method: 'POST', path: '/pre-auth/tamper');

  Future<Map<String, dynamic>> deriveApproval({
    required String item,
    required int amountMinor,
    required String currency,
  }) =>
      _dispatch(
        'derive',
        payload: {
          'item': item,
          'amount_minor': amountMinor,
          'currency': currency,
        },
        method: 'POST',
        path: '/approvals/derive',
      );

  Future<Map<String, dynamic>> execute({
    required String item,
    required int amountMinor,
    required String currency,
    bool dropResponse = false,
    String? humanApprover,
  }) =>
      _dispatch(
        'execute',
        payload: {
          'item': item,
          'amount_minor': amountMinor,
          'currency': currency,
          'drop_response': dropResponse,
          if (humanApprover != null && humanApprover.trim().isNotEmpty)
            'human_approver': humanApprover.trim(),
        },
        method: 'POST',
        path: '/executions',
      );

  Future<Map<String, dynamic>> executeExisting({
    required String approvalId,
    required String item,
    required int amountMinor,
    required String currency,
    bool dropResponse = false,
  }) =>
      _dispatch(
        'execute_existing',
        payload: {
          'approval_id': approvalId,
          'item': item,
          'amount_minor': amountMinor,
          'currency': currency,
          'drop_response': dropResponse,
        },
        method: 'POST',
        path: '/executions/existing',
      );

  Future<Map<String, dynamic>> pendingApprovals() =>
      _dispatch('pending_approvals', method: 'GET', path: '/pending-approvals');

  Future<Map<String, dynamic>> reconcile() =>
      _dispatch('reconcile', method: 'POST', path: '/reconcile');

  Future<Map<String, dynamic>> wakeelHandle({
    required String ticketId,
    required String text,
    required int amountMinor,
    required int ageDays,
    required String chargeStatus,
    required String currency,
    String? humanApprover,
  }) =>
      _dispatch(
        'wakeel',
        payload: {
          'ticket_id': ticketId,
          'text': text,
          'amount_minor': amountMinor,
          'age_days': ageDays,
          'charge_status': chargeStatus,
          'currency': currency,
          if (humanApprover != null && humanApprover.trim().isNotEmpty)
            'human_approver': humanApprover.trim(),
        },
        method: 'POST',
        path: '/wakeel/handle',
      );

  Future<Map<String, dynamic>> exportJsonl() =>
      _dispatch('export_jsonl', method: 'GET', path: '/export/jsonl');

  Future<Map<String, dynamic>> resetDemo() =>
      _dispatch('reset', payload: {'re_sign': true}, method: 'POST', path: '/reset');

  Future<void> shareText(String text, {String subject = 'ledger.jsonl'}) async {
    await _channel.invokeMethod('shareText', {'text': text, 'subject': subject});
  }

  Future<Map<String, dynamic>> testRemoteHealth(String url, String token) async {
    final clean = url.trim().replaceAll(RegExp(r'/+$'), '');
    if (clean.isEmpty) throw const SanadException('أدخل عنوان الخادم أولاً');
    return _httpJson('GET', '$clean/health', token: token);
  }

  Future<Map<String, dynamic>> _dispatch(
    String action, {
    Map<String, dynamic>? payload,
    required String method,
    required String path,
  }) async {
    if (config.isRemote) {
      final base = config.serverUrl.trim().replaceAll(RegExp(r'/+$'), '');
      if (base.isEmpty) {
        throw const SanadException('عنوان خادم Sanad غير مضبوط في الإعدادات.');
      }
      return _httpJson(method, '$base$path', body: payload, token: config.apiKey);
    }

    await ensureInitialized();
    final raw = await _channel.invokeMethod<String>('call', {
      'action': action,
      'payload': jsonEncode(payload ?? const {}),
    });
    final envelope = _decodeEnvelope(raw);
    if (envelope['ok'] != true) {
      throw SanadException(envelope['error']?.toString() ?? 'خطأ غير معروف من محرك سند');
    }
    return Map<String, dynamic>.from(envelope['data'] as Map);
  }

  Map<String, dynamic> _decodeEnvelope(String? raw) {
    if (raw == null || raw.isEmpty) {
      throw const SanadException('استجابة فارغة من محرك سند المحلي');
    }
    return Map<String, dynamic>.from(jsonDecode(raw) as Map);
  }

  Future<Map<String, dynamic>> _httpJson(
    String method,
    String fullUrl, {
    Map<String, dynamic>? body,
    String? token,
  }) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    try {
      final uri = Uri.parse(fullUrl);
      final req = await client.openUrl(method, uri);
      req.headers.set(HttpHeaders.acceptHeader, 'application/json');
      if (token != null && token.isNotEmpty) {
        req.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
      }
      if (body != null && method != 'GET') {
        req.headers.contentType = ContentType.json;
        req.add(utf8.encode(jsonEncode(body)));
      }
      final resp = await req.close();
      final text = await resp.transform(utf8.decoder).join();
      if (resp.statusCode >= 400) {
        throw SanadException('HTTP ${resp.statusCode}: $text');
      }
      final decoded = jsonDecode(text);
      if (decoded is Map<String, dynamic>) return decoded;
      return {'value': decoded};
    } finally {
      client.close(force: true);
    }
  }
}
