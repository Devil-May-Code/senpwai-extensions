import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:senpwai/extensions/js/extension_manifest.dart';
import 'package:senpwai/extensions/js/extension_source.dart';
import 'package:senpwai/extensions/js/js_extension.dart';
import 'package:senpwai/extensions/js/js_host_api.dart';

/// `flutter test` runs from test_harness/, one level below the extensions.
final repoRoot = Directory.current.parent;

/// Folders at the repository root that hold an extension.
List<String> extensionIds() => [
  for (final entry in repoRoot.listSync())
    if (entry is Directory && File('${entry.path}/manifest.json').existsSync())
      entry.uri.pathSegments.lastWhere((s) => s.isNotEmpty),
]..sort();

Map<String, Object?> readManifestJson(String id) =>
    jsonDecode(File('${repoRoot.path}/$id/manifest.json').readAsStringSync())
        as Map<String, Object?>;

/// Loads the extension exactly as shipped: its own manifest and index.js.
/// Without [site] requests go out to the network.
JsExtension loadExtension(String id, {FixtureSite? site}) {
  final manifest = ExtensionManifest.fromJson(readManifestJson(id));
  final bundle = File('${repoRoot.path}/$id/index.js').readAsStringSync();
  final extension = JsExtension(
    manifest: manifest,
    bundle: bundle,
    host: site == null
        ? JsHostApi(manifest, dio: liveDio)
        : FixtureHost(manifest, site),
  );
  addTearDown(extension.dispose);
  return extension;
}

/// The extension's only source.
ExtensionSourceClient sourceOf(JsExtension extension) =>
    ExtensionSourceClient(extension, extension.manifest.sources.single);

/// Matches a failure whose description contains [message], e.g. a
/// `SourceError` the extension threw.
Matcher throwsFailure(String message) => throwsA(
  predicate((Object? error) => '$error'.contains(message), 'mentions $message'),
);

final _liveDio = Dio(
  BaseOptions(
    connectTimeout: const Duration(seconds: 30),
    receiveTimeout: const Duration(seconds: 60),
    headers: {
      'User-Agent':
          'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 '
          '(KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36',
    },
  ),
);

/// A plain client for live tests. The app adds cookies, rate-limit retries
/// and WebView routing on top; none of those are available here.
Dio liveDio() => _liveDio;

/// A response a [FixtureSite] route returns besides a plain body.
class FixtureResponse {
  final int status;
  final Object? body;
  final Map<String, String> headers;

  const FixtureResponse({
    this.status = 200,
    this.body = '',
    this.headers = const {},
  });

  FixtureResponse.redirect(String location)
    : this(status: 302, headers: {'location': location});
}

typedef FixtureRoute = Object? Function(RequestOptions request);

/// Serves canned pages in place of the real sites. Routes are keyed by URL
/// without the query; a route returns a `String` (HTML), any other JSON
/// value, a [FixtureResponse], or throws to fail the request. Requests
/// nobody routed fail the test loudly.
class FixtureSite {
  final _routes = <String, FixtureRoute>{};
  final requests = <RequestOptions>[];

  /// Answers browser form submissions with the URL the form navigates to.
  String Function(Uri action, Map<String, Object?> form)? onSubmitForm;

  late final Dio _dio = Dio()
    ..interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          requests.add(options);
          final route = _routes[_key(options.uri)];
          if (route == null) {
            handler.reject(
              DioException(
                requestOptions: options,
                message: 'No fixture for ${options.uri}',
              ),
            );
            return;
          }
          try {
            handler.resolve(_response(options, route(options)));
          } on DioException catch (error) {
            handler.reject(error);
          }
        },
      ),
    );

  Dio dio() => _dio;

  void on(String url, Object? body) =>
      _routes[_key(Uri.parse(url))] = body is FixtureRoute ? body : (_) => body;

  /// Requests made to [url], ignoring the query.
  List<RequestOptions> requestsTo(String url) => [
    for (final request in requests)
      if (_key(request.uri) == _key(Uri.parse(url))) request,
  ];

  static String _key(Uri uri) =>
      '${uri.scheme}://${uri.authority}${uri.path.isEmpty ? '/' : uri.path}';

  static Response<String> _response(RequestOptions options, Object? result) {
    final response = result is FixtureResponse
        ? result
        : FixtureResponse(body: result);
    final body = response.body;
    return Response(
      requestOptions: options,
      statusCode: response.status,
      data: body is String ? body : jsonEncode(body),
      headers: Headers.fromMap({
        for (final MapEntry(:key, :value) in response.headers.entries)
          key: [value],
      }),
    );
  }

  /// A network failure, as a route's result.
  static Never fail(RequestOptions options) =>
      throw DioException.connectionError(
        requestOptions: options,
        reason: 'Fixture connection failure',
      );
}

/// The real host API with requests answered by a [FixtureSite]. Browser form
/// submissions can't run outside the app, so they are answered the way the
/// WebView does: a 302 to the captured navigation, or a failure when the
/// destination doesn't match `captureNavigation`.
class FixtureHost extends JsHostApi {
  final FixtureSite site;

  FixtureHost(super.manifest, this.site) : super(dio: site.dio);

  @override
  Future<Object?> handle(
    HtmlHandles handles,
    String op,
    Map<String, Object?> args,
  ) async {
    if (op != 'http' || args['browserMode'] != 'submitForm') {
      return super.handle(handles, op, args);
    }
    final action = Uri.parse(args['url'] as String);
    if (!manifest.browserHosts.contains(action.host)) {
      throw StateError('${action.host} is not one of the browserHosts');
    }
    final submit = site.onSubmitForm;
    if (submit == null) throw StateError('No fixture for form $action');
    final destination = submit(
      action,
      (args['form'] as Map? ?? const {}).cast<String, Object?>(),
    );
    final capture = RegExp(args['captureNavigation'] as String);
    if (!capture.hasMatch(destination)) {
      throw StateError(
        'The form navigated to $destination, which was not captured',
      );
    }
    return {
      'status': 302,
      'ok': false,
      'url': action.toString(),
      'headers': {'location': destination},
      'body': '',
    };
  }
}
