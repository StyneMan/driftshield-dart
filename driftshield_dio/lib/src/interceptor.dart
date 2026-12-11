import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:driftshield/driftshield.dart';

/// The `RequestOptions.extra` key that holds the response schema.
const String driftSchemaKey = 'driftSchema';

/// The `Response.extra` key under which the interceptor stores the issues it found.
const String driftIssuesKey = 'driftIssues';

/// Request [Options] that ask [DriftShieldInterceptor] to parse the response with [schema].
/// Pass existing [options] to keep their other settings.
Options driftOptions(DgSchema<Object?> schema, {Options? options}) {
  final base = options ?? Options();
  return base.copyWith(extra: {...?base.extra, driftSchemaKey: schema});
}

/// Reads the issues that [DriftShieldInterceptor] stored on a response.
extension DriftResponse<T> on Response<T> {
  /// Drift found while parsing this response; empty when there was none or no schema was set.
  List<DgIssue> get driftIssues {
    final issues = extra[driftIssuesKey];
    return issues is List<DgIssue> ? issues : const [];
  }
}

/// Parses each response whose request carries a schema in `extra["driftSchema"]` (see
/// [driftOptions]) and replaces `response.data` with the parsed value.
///
/// Requests without a schema pass through untouched. In safe and report-only mode drift is
/// never turned into an error: the repaired data is delivered and the issues go to the guard's
/// `onDrift` and to [DriftResponse.driftIssues]. In strict mode a response with drift other
/// than declared aliases is rejected with a [DioException] whose `error` is the
/// [DriftException].
class DriftShieldInterceptor extends Interceptor {
  DriftShieldInterceptor(this.guard);

  /// The guard used for parsing, alias lookup and reporting.
  final DriftShield guard;

  /// For requests with a schema, the interceptor decodes JSON itself, so a body that is not
  /// valid JSON becomes a reported `invalid` issue instead of a transformer error.
  @override
  void onRequest(RequestOptions options, RequestInterceptorHandler handler) {
    if (options.extra[driftSchemaKey] is DgSchema<Object?> &&
        options.responseType == ResponseType.json) {
      options.responseType = ResponseType.plain;
    }
    handler.next(options);
  }

  @override
  void onResponse(
      Response<dynamic> response, ResponseInterceptorHandler handler) {
    final schema = response.requestOptions.extra[driftSchemaKey];
    if (schema is! DgSchema<Object?>) {
      handler.next(response);
      return;
    }
    final context = DgParseContext(url: response.requestOptions.uri.toString());
    final result =
        guard.safeParse(schema, _decode(response.data), context: context);
    response
      ..data = result.data
      ..extra[driftIssuesKey] = result.issues;

    final strictFailure = guard.mode == DgMode.strict &&
        result.issues.any((i) => i.kind != DgIssueKind.aliased);
    if (!strictFailure) {
      handler.next(response);
      return;
    }
    final error = DriftException(
      result.issues,
      schemaName: DriftShield.schemaNameOf(schema, context),
    );
    handler.reject(
      DioException(
        requestOptions: response.requestOptions,
        response: response,
        type: DioExceptionType.badResponse,
        error: error,
        message: error.message,
      ),
      true,
    );
  }

  /// Dio leaves the body as a String for `ResponseType.plain` or a missing JSON content type.
  static Object? _decode(Object? data) {
    if (data is! String) return data;
    try {
      return jsonDecode(data);
    } on FormatException {
      return data;
    }
  }
}
