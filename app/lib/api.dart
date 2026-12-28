import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

/// 소형 PC의 api.py와 통신
class Api {
  static const defaultUrl = 'http://100.110.2.84:8000';
  String baseUrl = defaultUrl;
  String token = '';

  static final Api instance = Api._();
  Api._();

  bool get configured => token.isNotEmpty;

  Future<void> load() async {
    final p = await SharedPreferences.getInstance();
    baseUrl = p.getString('server_url') ?? defaultUrl;
    token = p.getString('api_token') ?? '';
  }

  Future<void> save(String url, String tok) async {
    baseUrl = url.trim().replaceAll(RegExp(r'/+$'), '');
    token = tok.trim();
    final p = await SharedPreferences.getInstance();
    await p.setString('server_url', baseUrl);
    await p.setString('api_token', token);
  }

  Map<String, String> get headers => {'X-Token': token, 'Content-Type': 'application/json'};
  Uri _u(String path) => Uri.parse('$baseUrl$path');

  String _err(http.Response r) {
    try {
      final d = jsonDecode(utf8.decode(r.bodyBytes));
      if (d is Map && d['detail'] != null) return d['detail'].toString();
    } catch (_) {}
    if (r.statusCode == 401) return '토큰이 맞지 않아요. 설정에서 확인해 주세요.';
    return '서버 오류 (${r.statusCode})';
  }

  Future<dynamic> getJson(String path) async {
    final r = await http.get(_u(path), headers: headers).timeout(const Duration(seconds: 8));
    if (r.statusCode != 200) throw ApiError(_err(r));
    return jsonDecode(utf8.decode(r.bodyBytes));
  }

  Future<Uint8List> getBytes(String path) async {
    final r = await http.get(_u(path), headers: headers).timeout(const Duration(seconds: 8));
    if (r.statusCode != 200) throw ApiError(_err(r));
    return r.bodyBytes;
  }

  Future<Map<String, dynamic>> post(String path, [Map<String, dynamic>? body]) async {
    final r = await http
        .post(_u(path), headers: headers, body: jsonEncode(body ?? {}))
        .timeout(const Duration(seconds: 12));
    if (r.statusCode != 200) throw ApiError(_err(r));
    return Map<String, dynamic>.from(jsonDecode(utf8.decode(r.bodyBytes)));
  }

  /// 연결 테스트: 서버 응답 + 토큰 확인
  Future<String?> test() async {
    try {
      final r = await http.get(_u('/api/ping')).timeout(const Duration(seconds: 6));
      if (r.statusCode != 200) return '서버가 응답하지 않아요 (${r.statusCode})';
      await getJson('/api/status');
      return null;
    } on ApiError catch (e) {
      return e.message;
    } catch (_) {
      return '서버에 연결할 수 없어요. 폰의 Tailscale이 켜져 있는지, 주소가 맞는지 확인해 주세요.';
    }
  }
}

class ApiError implements Exception {
  final String message;
  ApiError(this.message);
  @override
  String toString() => message;
}

String friendlyError(Object e) {
  if (e is ApiError) return e.message;
  return '연결 실패: 폰의 Tailscale이 켜져 있는지 확인해 주세요.';
}
