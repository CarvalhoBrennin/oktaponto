import 'dart:convert';
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;

import '../domain/timesheet_email_sender.dart';

const _refreshTokenKey = 'oktaponto.microsoft_graph.refresh_token';
const _oauthScope = 'offline_access https://graph.microsoft.com/Mail.Send';
const _xlsxContentType =
    'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet';
const _requestTimeout = Duration(seconds: 30);

abstract interface class MicrosoftRefreshTokenStore {
  Future<String?> read();

  Future<void> write(String token);

  Future<void> clear();
}

final class SecureMicrosoftRefreshTokenStore
    implements MicrosoftRefreshTokenStore {
  SecureMicrosoftRefreshTokenStore({FlutterSecureStorage? storage})
    : _storage = storage ?? FlutterSecureStorage();

  final FlutterSecureStorage _storage;

  @override
  Future<String?> read() => _storage.read(key: _refreshTokenKey);

  @override
  Future<void> write(String token) =>
      _storage.write(key: _refreshTokenKey, value: token);

  @override
  Future<void> clear() => _storage.delete(key: _refreshTokenKey);
}

final class MicrosoftGraphTimesheetEmailSender implements TimesheetEmailSender {
  MicrosoftGraphTimesheetEmailSender({
    required MicrosoftRefreshTokenStore tokens,
    http.Client? client,
    DateTime Function()? now,
    Future<void> Function(Duration duration)? delay,
  }) : _tokens = tokens,
       _client = client ?? http.Client(),
       _ownsClient = client == null,
       _now = now ?? DateTime.now,
       _delay = delay ?? _defaultDelay;

  final MicrosoftRefreshTokenStore _tokens;
  final http.Client _client;
  final bool _ownsClient;
  final DateTime Function() _now;
  final Future<void> Function(Duration duration) _delay;

  static Future<void> _defaultDelay(Duration duration) =>
      Future<void>.delayed(duration);

  void close() {
    if (_ownsClient) _client.close();
  }

  @override
  Future<bool> hasMicrosoftAccount() async => (await _tokens.read()) != null;

  @override
  Future<void> disconnectMicrosoftAccount() => _tokens.clear();

  @override
  Future<bool> sendTimesheet({
    required String filePath,
    required String monthYear,
    required String recipient,
    required String microsoftClientId,
    required Future<bool> Function(MicrosoftDeviceCodePrompt prompt)
    authorizeMicrosoftAccount,
  }) async {
    final clientId = microsoftClientId.trim();
    final email = recipient.trim();
    if (clientId.isEmpty) {
      throw StateError(
        'Configure o Client ID do Microsoft Entra em Configurações para '
        'ativar o envio automático.',
      );
    }
    if (!_looksLikeEmail(email)) {
      throw StateError('Informe um email válido para o RH em Configurações.');
    }

    final workbook = File(filePath);
    if (!await workbook.exists()) {
      throw StateError('O XLSX não existe mais. Gere o timesheet novamente.');
    }
    if (p.extension(filePath).toLowerCase() != '.xlsx') {
      throw StateError('O anexo do timesheet precisa ser um arquivo XLSX.');
    }
    final bytes = await workbook.readAsBytes();

    var accessToken = await _refreshAccessToken(clientId);
    if (accessToken == null) {
      final prompt = await _requestDeviceCode(clientId);
      final accepted = await authorizeMicrosoftAccount(prompt);
      if (!accepted) return false;
      accessToken = await _pollForAccessToken(clientId, prompt);
    }

    final response = await _client
        .post(
          Uri.https('graph.microsoft.com', '/v1.0/me/sendMail'),
          headers: {
            HttpHeaders.authorizationHeader: 'Bearer $accessToken',
            HttpHeaders.contentTypeHeader: 'application/json',
          },
          body: jsonEncode({
            'message': {
              'subject': 'Folha de ponto - $monthYear',
              'body': {
                'contentType': 'Text',
                'content': 'Olá, segue em anexo o timesheet de $monthYear.',
              },
              'toRecipients': [
                {
                  'emailAddress': {'address': email},
                },
              ],
              'attachments': [
                {
                  '@odata.type': '#microsoft.graph.fileAttachment',
                  'name': p.basename(filePath),
                  'contentType': _xlsxContentType,
                  'contentBytes': base64Encode(bytes),
                },
              ],
            },
          }),
        )
        .timeout(_requestTimeout);
    if (response.statusCode == 202) return true;

    if (response.statusCode == 401) {
      await _tokens.clear();
      throw StateError(
        'A sessão Microsoft expirou. Toque em Enviar para RH para conectar '
        'a conta novamente.',
      );
    }
    if (response.statusCode == 403) {
      throw StateError(
        'A Microsoft bloqueou o envio. Confirme a permissão delegada '
        'Mail.Send no registro do aplicativo.',
      );
    }
    final message = _errorMessage(response.body);
    throw StateError(
      message == null
          ? 'A Microsoft recusou o email (HTTP ${response.statusCode}).'
          : 'A Microsoft recusou o email: $message',
    );
  }

  Future<String?> _refreshAccessToken(String clientId) async {
    final refreshToken = await _tokens.read();
    if (refreshToken == null || refreshToken.isEmpty) return null;
    final response = await _postForm(
      Uri.https(
        'login.microsoftonline.com',
        '/organizations/oauth2/v2.0/token',
      ),
      {
        'client_id': clientId,
        'grant_type': 'refresh_token',
        'refresh_token': refreshToken,
        'scope': _oauthScope,
      },
    );
    final payload = _jsonBody(response.body);
    if (response.statusCode == 400 && payload['error'] == 'invalid_grant') {
      await _tokens.clear();
      return null;
    }
    if (response.statusCode != 200) {
      throw StateError(
        _errorMessage(response.body) ??
            'Não foi possível renovar a sessão Microsoft.',
      );
    }
    await _saveRefreshToken(payload);
    return _requiredString(payload, 'access_token');
  }

  Future<MicrosoftDeviceCodePrompt> _requestDeviceCode(String clientId) async {
    final response = await _postForm(
      Uri.https(
        'login.microsoftonline.com',
        '/organizations/oauth2/v2.0/devicecode',
      ),
      {'client_id': clientId, 'scope': _oauthScope},
    );
    final payload = _jsonBody(response.body);
    if (response.statusCode != 200) {
      throw StateError(
        _errorMessage(response.body) ??
            'Não foi possível iniciar a conexão com a Microsoft.',
      );
    }
    final verificationUri = Uri.tryParse(
      _requiredString(payload, 'verification_uri'),
    );
    if (verificationUri == null ||
        verificationUri.scheme != 'https' ||
        !_isMicrosoftHost(verificationUri.host)) {
      throw StateError(
        'A Microsoft retornou um link de autenticação inválido.',
      );
    }
    return MicrosoftDeviceCodePrompt(
      userCode: _requiredString(payload, 'user_code'),
      verificationUri: verificationUri,
      deviceCode: _requiredString(payload, 'device_code'),
      expiresInSeconds: _positiveInt(payload, 'expires_in'),
      intervalSeconds: _positiveInt(payload, 'interval', fallback: 5),
    );
  }

  Future<String> _pollForAccessToken(
    String clientId,
    MicrosoftDeviceCodePrompt prompt,
  ) async {
    final deadline = _now().add(Duration(seconds: prompt.expiresInSeconds));
    var intervalSeconds = prompt.intervalSeconds;
    while (_now().isBefore(deadline)) {
      await _delay(Duration(seconds: intervalSeconds));
      final response = await _postForm(
        Uri.https(
          'login.microsoftonline.com',
          '/organizations/oauth2/v2.0/token',
        ),
        {
          'client_id': clientId,
          'grant_type': 'urn:ietf:params:oauth:grant-type:device_code',
          'device_code': prompt.deviceCode,
        },
      );
      final payload = _jsonBody(response.body);
      if (response.statusCode == 200) {
        await _saveRefreshToken(payload);
        return _requiredString(payload, 'access_token');
      }
      switch (payload['error']) {
        case 'authorization_pending':
          continue;
        case 'slow_down':
          intervalSeconds += 5;
          continue;
        case 'authorization_declined':
          throw StateError('A autorização da conta Microsoft foi recusada.');
        case 'expired_token':
          throw StateError(
            'O código Microsoft expirou. Toque em Enviar para RH e tente de novo.',
          );
        default:
          throw StateError(
            _errorMessage(response.body) ??
                'Não foi possível autorizar a conta Microsoft.',
          );
      }
    }
    throw StateError(
      'O código Microsoft expirou. Toque em Enviar para RH e tente de novo.',
    );
  }

  Future<http.Response> _postForm(Uri uri, Map<String, String> body) => _client
      .post(
        uri,
        headers: {
          HttpHeaders.contentTypeHeader: 'application/x-www-form-urlencoded',
        },
        body: body,
      )
      .timeout(_requestTimeout);

  Future<void> _saveRefreshToken(Map<String, dynamic> payload) async {
    final refreshToken = payload['refresh_token'];
    if (refreshToken is String && refreshToken.isNotEmpty) {
      await _tokens.write(refreshToken);
    }
  }

  bool _looksLikeEmail(String value) =>
      RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(value);

  bool _isMicrosoftHost(String host) {
    final normalized = host.toLowerCase();
    return normalized == 'microsoft.com' ||
        normalized.endsWith('.microsoft.com') ||
        normalized.endsWith('.microsoftonline.com');
  }

  int _positiveInt(
    Map<String, dynamic> payload,
    String key, {
    int fallback = 0,
  }) {
    final value = payload[key];
    final parsed = value is int ? value : int.tryParse(value?.toString() ?? '');
    return parsed != null && parsed > 0 ? parsed : fallback;
  }

  Map<String, dynamic> _jsonBody(String body) {
    final decoded = jsonDecode(body);
    if (decoded is Map<String, dynamic>) return decoded;
    throw const FormatException('Resposta inesperada da Microsoft.');
  }

  String _requiredString(Map<String, dynamic> payload, String key) {
    final value = payload[key];
    if (value is String && value.isNotEmpty) return value;
    throw const FormatException('A Microsoft retornou dados incompletos.');
  }

  String? _errorMessage(String body) {
    try {
      final payload = _jsonBody(body);
      final error = payload['error_description'];
      if (error is String && error.trim().isNotEmpty) return error.trim();
      final graphError = payload['error'];
      if (graphError is Map<String, dynamic>) {
        final message = graphError['message'];
        if (message is String && message.trim().isNotEmpty) {
          return message.trim();
        }
      }
    } on FormatException {
      return null;
    }
    return null;
  }
}
