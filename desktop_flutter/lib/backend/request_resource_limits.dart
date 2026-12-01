/// A one-use permit for a long-lived HTTP request.
///
/// Closing a permit more than once is safe. The release callback is owned by
/// [DesktopRequestResourceLimits], so callers cannot return a permit to the
/// wrong pool.
class DesktopRequestPermit {
  DesktopRequestPermit._(this._release);

  final void Function() _release;
  bool _closed = false;

  void close() {
    if (_closed) return;
    _closed = true;
    _release();
  }
}

/// Bounds HTTP requests that hold a server worker for their lifetime.
///
/// These limits mirror the Java API server: four event streams and twelve
/// proxy streams. Acquisition is non-blocking; a full pool returns `null`.
class DesktopRequestResourceLimits {
  DesktopRequestResourceLimits._();

  static const int maxEventStreams = 4;
  static const int maxProxyStreams = 12;

  static int _activeEventStreams = 0;
  static int _activeProxyStreams = 0;

  static DesktopRequestPermit? tryAcquireEventStream() {
    if (_activeEventStreams >= maxEventStreams) return null;
    _activeEventStreams++;
    return DesktopRequestPermit._(() => _activeEventStreams--);
  }

  static DesktopRequestPermit? tryAcquireProxyStream() {
    if (_activeProxyStreams >= maxProxyStreams) return null;
    _activeProxyStreams++;
    return DesktopRequestPermit._(() => _activeProxyStreams--);
  }
}
