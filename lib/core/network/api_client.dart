import 'dart:async';
import 'dart:typed_data';

import 'package:dio/dio.dart';

import '../language/language.dart';

/// Supplies the signed-in user's access token to the API client.
abstract interface class AccessTokenSource {
  String? get accessToken;

  /// Gets a fresh access token, or null if the session cannot be renewed.
  Future<String?> refreshAccessToken();
}

enum ApiErrorKind {
  network,
  timeout,
  unauthorized,
  forbidden,
  invalidInput,
  server,
  unknown,
}

class ApiException implements Exception {
  const ApiException(
    this.kind,
    this._message, {
    this.status,
    this.code,
    this._fieldErrors = const {},
  });

  final ApiErrorKind kind;
  final String _message;

  /// What to tell the member, in the app's language.
  String get message => tr(_message);
  final int? status;
  final String? code;

  /// Field name → message, from the API's validation details.
  Map<String, String> get fieldErrors =>
      _fieldErrors.map((field, message) => MapEntry(field, tr(message)));
  final Map<String, String> _fieldErrors;

  /// True when retrying later may work (no connection, slow server).
  bool get isConnectionProblem =>
      kind == ApiErrorKind.network ||
      kind == ApiErrorKind.timeout ||
      kind == ApiErrorKind.server;

  @override
  String toString() => 'ApiException($kind, $status, $code): $message';
}

/// REST client for the LinguaLink API. Adds the access token to every
/// request, renews it once on a 401, and turns failures into [ApiException]s
/// with messages that can be shown to users.
class ApiClient {
  ApiClient({required String baseUrl, required this._tokens, Dio? dio})
    : _dio = dio ?? Dio() {
    _dio.options = _dio.options.copyWith(
      baseUrl: baseUrl.endsWith('/') ? baseUrl : '$baseUrl/',
      // A free server can take up to a minute to wake up.
      connectTimeout: const Duration(seconds: 30),
      receiveTimeout: const Duration(seconds: 60),
      sendTimeout: const Duration(seconds: 60),
    );
    _dio.interceptors.add(
      InterceptorsWrapper(onRequest: _addToken, onError: _retryAfterRefresh),
    );
  }

  final Dio _dio;
  final AccessTokenSource _tokens;
  Future<String?>? _refreshing;

  static const _retriedKey = 'lingualink.retried';

  void _addToken(RequestOptions options, RequestInterceptorHandler handler) {
    final token = _tokens.accessToken;
    if (token != null) options.headers['Authorization'] = 'Bearer $token';
    handler.next(options);
  }

  Future<void> _retryAfterRefresh(
    DioException error,
    ErrorInterceptorHandler handler,
  ) async {
    final options = error.requestOptions;
    if (error.response?.statusCode != 401 ||
        options.extra[_retriedKey] == true) {
      return handler.next(error);
    }
    // One refresh at a time, shared by every request that got a 401.
    final token = await (_refreshing ??= _tokens
        .refreshAccessToken()
        .whenComplete(() => _refreshing = null));
    if (token == null) return handler.next(error);
    try {
      options.extra[_retriedKey] = true;
      options.headers['Authorization'] = 'Bearer $token';
      handler.resolve(await _dio.fetch<dynamic>(options));
    } on DioException catch (retryError) {
      handler.next(retryError);
    }
  }

  Future<dynamic> get(String path) => _send(() => _dio.get<dynamic>(path));

  Future<dynamic> put(String path, Object? body) =>
      _send(() => _dio.put<dynamic>(path, data: body));

  Future<dynamic> post(String path, Object? body) =>
      _send(() => _dio.post<dynamic>(path, data: body));

  Future<dynamic> delete(String path, [Object? body]) =>
      _send(() => _dio.delete<dynamic>(path, data: body));

  Future<dynamic> uploadImage(
    String path, {
    required String field,
    required Uint8List bytes,
    required String filename,
    required String mimeSubtype,
  }) => _send(
    () => _dio.post<dynamic>(
      path,
      data: FormData.fromMap({
        field: MultipartFile.fromBytes(
          bytes,
          filename: filename,
          contentType: DioMediaType('image', mimeSubtype),
        ),
      }),
    ),
  );

  Future<dynamic> _send(Future<Response<dynamic>> Function() request) async {
    try {
      return (await request()).data;
    } on DioException catch (e) {
      throw describeDioError(e);
    }
  }
}

ApiException describeDioError(DioException e) {
  switch (e.type) {
    case DioExceptionType.connectionTimeout:
    case DioExceptionType.sendTimeout:
    case DioExceptionType.receiveTimeout:
    case DioExceptionType.transformTimeout:
      return const ApiException(
        ApiErrorKind.timeout,
        'LinguaLink is taking too long to respond. Try again.',
      );
    case DioExceptionType.connectionError:
      return const ApiException(
        ApiErrorKind.network,
        "Can't reach LinguaLink. Check your internet connection.",
      );
    case DioExceptionType.badResponse:
      return _fromResponse(e.response!);
    case DioExceptionType.cancel:
    case DioExceptionType.badCertificate:
    case DioExceptionType.unknown:
      return const ApiException(
        ApiErrorKind.network,
        "Can't reach LinguaLink. Check your internet connection.",
      );
  }
}

ApiException _fromResponse(Response<dynamic> response) {
  final status = response.statusCode ?? 0;
  final body = response.data;
  final error = body is Map && body['error'] is Map
      ? body['error'] as Map
      : null;
  final code = error?['code'] as String?;
  final serverMessage = error?['message'] as String?;
  final fields = <String, String>{};
  final details = error?['details'];
  if (details is List) {
    for (final d in details.whereType<Map>()) {
      final field = d['field'], message = d['message'];
      if (field is String && message is String) {
        fields.putIfAbsent(field, () => message);
      }
    }
  }
  final kind = switch (status) {
    401 => ApiErrorKind.unauthorized,
    403 => ApiErrorKind.forbidden,
    400 || 413 || 415 || 422 => ApiErrorKind.invalidInput,
    >= 500 => ApiErrorKind.server,
    _ => ApiErrorKind.unknown,
  };
  final message =
      serverMessage ??
      switch (kind) {
        ApiErrorKind.server =>
          'LinguaLink had a problem. Try again in a moment.',
        ApiErrorKind.unauthorized => 'Your session has expired. Log in again.',
        _ => 'Something went wrong. Try again.',
      };
  return ApiException(
    kind,
    kind == ApiErrorKind.server
        ? 'LinguaLink had a problem. Try again in a moment.'
        : message,
    status: status,
    code: code,
    fieldErrors: fields,
  );
}
