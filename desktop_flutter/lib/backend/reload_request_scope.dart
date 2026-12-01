import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

class ReloadRequestLimitExceeded implements Exception {
  const ReloadRequestLimitExceeded(this.message);

  final String message;

  @override
  String toString() => message;
}

class ReloadRequestCancelled implements Exception {
  const ReloadRequestCancelled();
}

class ReloadCancellationSignal {
  final Completer<void> _cancelled = Completer<void>();

  bool get isCancelled => _cancelled.isCompleted;
  Future<void> get whenCancelled => _cancelled.future;

  void cancel() {
    if (!_cancelled.isCompleted) _cancelled.complete();
  }
}

class ReloadRequestScope {
  ReloadRequestScope({
    required this.totalDeadline,
    required this.requestDeadline,
    required this.maxRequests,
  }) : _clock = Stopwatch()..start();

  static final Object _zoneKey = Object();

  final Duration totalDeadline;
  final Duration requestDeadline;
  final int maxRequests;
  final Stopwatch _clock;
  final ReloadCancellationSignal _cancellation = ReloadCancellationSignal();
  int requests = 0;
  String? _failure;

  static ReloadRequestScope? get current =>
      Zone.current[_zoneKey] as ReloadRequestScope?;

  int? get _totalDeadlineAtMicros =>
      totalDeadline <= Duration.zero ? null : totalDeadline.inMicroseconds;

  Future<T> run<T>(Future<T> Function() operation) => runZoned<Future<T>>(
    () => _raceCall(
      operation,
      deadlineAtMicros: _totalDeadlineAtMicros,
      clock: _clock,
      timeoutError: const ReloadRequestLimitExceeded(
        'Catalogue refresh deadline reached',
      ),
      onTimeout: () => _expire('Catalogue refresh deadline reached'),
    ),
    zoneValues: {_zoneKey: this},
  );

  void check() {
    if (_failure != null) {
      throw ReloadRequestLimitExceeded(_failure!);
    }
    final deadline = _totalDeadlineAtMicros;
    if (deadline != null && _clock.elapsedMicroseconds >= deadline) {
      _expire('Catalogue refresh deadline reached');
      throw ReloadRequestLimitExceeded(_failure!);
    }
  }

  int? _beginRequest() {
    check();
    if (maxRequests > 0 && requests >= maxRequests) {
      _expire('Catalogue refresh request limit reached ($maxRequests)');
      throw ReloadRequestLimitExceeded(_failure!);
    }
    requests++;
    final now = _clock.elapsedMicroseconds;
    final perRequest = requestDeadline <= Duration.zero
        ? null
        : now + requestDeadline.inMicroseconds;
    final total = _totalDeadlineAtMicros;
    if (perRequest == null) return total;
    if (total == null || perRequest < total) return perRequest;
    return total;
  }

  void _expire(String message) {
    _failure ??= message;
    _cancellation.cancel();
  }
}

class ReloadHttpResponse {
  const ReloadHttpResponse({
    required this.statusCode,
    required this.headers,
    required this.body,
  });

  final int statusCode;
  final Map<String, String> headers;
  final Stream<List<int>> body;
}

class ReloadStreamResponse {
  const ReloadStreamResponse({
    required this.statusCode,
    required this.headers,
    required this.body,
    this._scope,
    this._deadlineAtMicros,
    this._clock,
    this._cancellation,
  });

  final int statusCode;
  final Map<String, String> headers;
  final Stream<List<int>> body;
  final ReloadRequestScope? _scope;
  final int? _deadlineAtMicros;
  final Stopwatch? _clock;
  final ReloadCancellationSignal? _cancellation;

  Future<Uint8List> readAllBytes() => _raceCall(
    () => _collectStream(body, _cancellation),
    deadlineAtMicros: _deadlineAtMicros,
    clock: _clock,
    cancellation: _cancellation,
    timeoutError: const HttpException(
      'Catalogue response body deadline reached',
    ),
    onTimeout: () => _scope?._expire('Catalogue request deadline reached'),
  );
}

typedef ReloadFakeTransport = Future<ReloadHttpResponse> Function(
  Uri uri,
  ReloadCancellationSignal cancellation,
);

class ReloadHttpClientContract {
  const ReloadHttpClientContract();

  static const int _maxRedirects = 5;

  Future<ReloadHttpResponse> sendRequest(
    Uri uri, {
    required ReloadFakeTransport transport,
    ReloadCancellationSignal? cancellation,
  }) async {
    final scope = ReloadRequestScope.current;
    final deadline = scope?._beginRequest();
    final token = _requestCancellation(scope, cancellation);
    try {
      final response = await _raceCall(
        () async {
          final headers = await _followRedirects(
            uri,
            transport,
            token,
            deadline,
            scope,
          );
          final bytes = await _collectStream(headers.body, token);
          return ReloadHttpResponse(
            statusCode: headers.statusCode,
            headers: headers.headers,
            body: Stream<List<int>>.value(bytes),
          );
        },
        deadlineAtMicros: deadline,
        clock: scope?._clock,
        cancellation: token,
        timeoutError: const ReloadRequestLimitExceeded(
          'Catalogue request deadline reached',
        ),
        onTimeout: () => scope?._expire('Catalogue request deadline reached'),
      );
      return response;
    } on ReloadRequestLimitExceeded {
      rethrow;
    }
  }

  Future<ReloadStreamResponse> openStream(
    Uri uri, {
    required ReloadFakeTransport transport,
    ReloadCancellationSignal? cancellation,
  }) async {
    final scope = ReloadRequestScope.current;
    final deadline = scope?._beginRequest();
    final token = _requestCancellation(scope, cancellation);
    final response = await _raceCall(
      () => _followRedirects(uri, transport, token, deadline, scope),
      deadlineAtMicros: deadline,
      clock: scope?._clock,
      cancellation: token,
      timeoutError: const ReloadRequestLimitExceeded(
        'Catalogue request deadline reached',
      ),
      onTimeout: () => scope?._expire('Catalogue request deadline reached'),
    );
    return ReloadStreamResponse(
      statusCode: response.statusCode,
      headers: response.headers,
      body: response.body,
      scope: scope,
      deadlineAtMicros: deadline,
      clock: scope?._clock,
      cancellation: token,
    );
  }

  Future<ReloadHttpResponse> _followRedirects(
    Uri initialUri,
    ReloadFakeTransport transport,
    ReloadCancellationSignal cancellation,
    int? deadlineAtMicros,
    ReloadRequestScope? scope,
  ) async {
    var uri = initialUri;
    var redirects = 0;
    while (true) {
      scope?.check();
      final response = await transport(uri, cancellation);
      final location = _header(response.headers, 'location');
      if (!_isRedirect(response.statusCode) || location == null) {
        return response;
      }
      if (redirects >= _maxRedirects) {
        throw const HttpException('Maximum redirects exceeded');
      }
      redirects++;
      uri = uri.resolve(location);
      if (deadlineAtMicros != null &&
          scope != null &&
          scope._clock.elapsedMicroseconds >= deadlineAtMicros) {
        scope._expire('Catalogue request deadline reached');
        scope.check();
      }
    }
  }
}

ReloadCancellationSignal _requestCancellation(
  ReloadRequestScope? scope,
  ReloadCancellationSignal? external,
) {
  final token = ReloadCancellationSignal();
  scope?._cancellation.whenCancelled.then((_) => token.cancel());
  external?.whenCancelled.then((_) => token.cancel());
  return token;
}

bool _isRedirect(int statusCode) =>
    statusCode == 301 ||
    statusCode == 302 ||
    statusCode == 303 ||
    statusCode == 307 ||
    statusCode == 308;

String? _header(Map<String, String> headers, String name) {
  for (final entry in headers.entries) {
    if (entry.key.toLowerCase() == name) return entry.value;
  }
  return null;
}

Future<Uint8List> _collectStream(
  Stream<List<int>> stream,
  ReloadCancellationSignal? cancellation,
) {
  final completer = Completer<Uint8List>();
  final bytes = BytesBuilder(copy: false);
  late StreamSubscription<List<int>> subscription;
  subscription = stream.listen(
    bytes.add,
    onError: (Object error, StackTrace stackTrace) {
      if (!completer.isCompleted) completer.completeError(error, stackTrace);
    },
    onDone: () {
      if (!completer.isCompleted) completer.complete(bytes.takeBytes());
    },
    cancelOnError: true,
  );
  cancellation?.whenCancelled.then((_) {
    if (completer.isCompleted) return;
    subscription.cancel();
    completer.completeError(const ReloadRequestCancelled());
  });
  return completer.future;
}

Future<T> _raceCall<T>(
  Future<T> Function() operation, {
  required int? deadlineAtMicros,
  required Stopwatch? clock,
  ReloadCancellationSignal? cancellation,
  required Object timeoutError,
  void Function()? onTimeout,
}) {
  if (cancellation?.isCancelled ?? false) {
    return Future<T>.error(const ReloadRequestCancelled());
  }
  final remaining = deadlineAtMicros == null || clock == null
      ? null
      : deadlineAtMicros - clock.elapsedMicroseconds;
  if (remaining != null && remaining <= 0) {
    onTimeout?.call();
    return Future<T>.error(timeoutError);
  }

  final futures = <Future<T>>[Future<T>.sync(operation)];
  Timer? timer;
  if (remaining != null) {
    final timedOut = Completer<T>();
    timer = Timer(Duration(microseconds: remaining), () {
      if (timedOut.isCompleted) return;
      timedOut.completeError(timeoutError);
      onTimeout?.call();
    });
    futures.add(timedOut.future);
  }
  if (cancellation != null) {
    futures.add(
      cancellation.whenCancelled.then<T>(
        (_) => throw const ReloadRequestCancelled(),
      ),
    );
  }
  return Future.any<T>(futures).whenComplete(() => timer?.cancel());
}
