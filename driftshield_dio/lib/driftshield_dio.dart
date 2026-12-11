/// Dio interceptor for DriftShield.
///
/// ```dart
/// final dio = Dio()..interceptors.add(DriftShieldInterceptor(guard));
/// final res = await dio.get<Object?>('/me', options: driftOptions(userSchema));
/// final user = res.data as User; // already parsed and repaired
/// ```
library;

export 'src/interceptor.dart'
    show
        DriftShieldInterceptor,
        DriftResponse,
        driftIssuesKey,
        driftOptions,
        driftSchemaKey;
