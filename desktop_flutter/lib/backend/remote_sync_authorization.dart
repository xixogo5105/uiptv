typedef RemoteSyncAccessDecision = ({
  bool allowed,
  int? statusCode,
  bool cacheControlNoStore,
});

/// Applies the remote-sync session capability check to protected operations.
class RemoteSyncSessionAuthorization {
  const RemoteSyncSessionAuthorization({required this.isSessionSecretValid});

  static const Set<String> _protectedPaths = {
    '/remote-sync/status',
    '/remote-sync/upload',
    '/remote-sync/download',
    '/remote-sync/complete',
    '/remote-sync/keepalive',
  };

  final bool Function(String? sessionId, String? transferSecret)
  isSessionSecretValid;

  RemoteSyncAccessDecision authorize({
    required String path,
    required String? sessionId,
    required String? transferSecret,
  }) {
    final noStore = path.startsWith('/remote-sync/');
    if (!_protectedPaths.contains(path)) {
      return (allowed: true, statusCode: null, cacheControlNoStore: noStore);
    }

    if (!isSessionSecretValid(sessionId, transferSecret)) {
      return (allowed: false, statusCode: 401, cacheControlNoStore: true);
    }
    return (allowed: true, statusCode: null, cacheControlNoStore: true);
  }
}
