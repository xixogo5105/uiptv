import 'dart:async';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../api/uiptv_api_client.dart';
import '../widgets/desktop_window_dialog.dart';

class DesktopRemoteSyncDialog extends StatefulWidget {
  const DesktopRemoteSyncDialog({
    super.key,
    required this.api,
    required this.text,
    required this.importing,
    this.onImported,
  });

  final UiptvApiClient api;
  final String Function(String, String) text;
  final bool importing;
  final VoidCallback? onImported;

  @override
  State<DesktopRemoteSyncDialog> createState() =>
      _DesktopRemoteSyncDialogState();
}

class _DesktopRemoteSyncDialogState extends State<DesktopRemoteSyncDialog> {
  final _host = TextEditingController();
  final _port = TextEditingController(text: '8888');
  bool _configuration = false;
  bool _playerPaths = false;
  bool _busy = false;
  bool _retryCheck = false;
  String _status = '';
  String? _candidateFingerprint;

  @override
  void dispose() {
    _host.dispose();
    _port.dispose();
    super.dispose();
  }

  String get _title => widget.importing
      ? widget.text('configImportDatabase', 'Restore Backup')
      : widget.text('configExportDatabase', 'Create Backup');

  String _progress(Map<String, dynamic> state) {
    final (key, fallback) = switch (state['step']) {
      'CONNECTING' => ('remoteSyncConnecting', 'Connecting to remote machine…'),
      'WAITING_FOR_APPROVAL' => (
        'remoteSyncWaitingForApproval',
        'Waiting for approval. Verification code {0}',
      ),
      'CREATING_SNAPSHOT' => (
        'remoteSyncCreatingSnapshot',
        'Creating snapshot…',
      ),
      'PREPARING_DOWNLOAD' => (
        'remoteSyncPreparingDownload',
        'Preparing download…',
      ),
      'UPLOADING' => ('remoteSyncUploading', 'Uploading snapshot…'),
      'DOWNLOADING' => ('remoteSyncDownloading', 'Downloading snapshot…'),
      'APPLYING_SYNC' => ('remoteSyncApplyingSync', 'Applying database sync…'),
      'COMPLETING_REMOTE' => (
        'remoteSyncCompletingRemote',
        'Finalizing remote sync…',
      ),
      'FINISHED' => ('remoteSyncFinished', 'Remote sync finished.'),
      _ => ('configDatabaseSyncInProgress', 'Database sync in progress…'),
    };
    return widget
        .text(key, fallback)
        .replaceAll('{0}', state['detail'] as String? ?? '');
  }

  Future<void> _run({required bool check}) async {
    final host = _host.text.trim();
    final port = int.tryParse(_port.text.trim());
    if (host.isEmpty || port == null || port < 1 || port > 65535) {
      setState(
        () => _status = host.isEmpty
            ? widget.text(
                'configDatabaseSyncRemoteHostRequired',
                'Enter a remote host or IP address.',
              )
            : widget.text(
                'configDatabaseSyncRemotePortInvalid',
                'Enter a valid remote port.',
              ),
      );
      return;
    }
    setState(() {
      _busy = true;
      _status = _progress({'step': 'CONNECTING'});
    });
    try {
      var state = await widget.api.remoteSyncAction({
        'action': check
            ? 'check'
            : widget.importing
            ? 'import'
            : 'export',
        'host': host,
        'port': port,
        'syncConfiguration': _configuration,
        'syncExternalPlayerPaths': _configuration && _playerPaths,
      });
      if (!mounted) return;
      if (check) {
        setState(() => _candidateFingerprint = null);
        setState(
          () => _status = widget.text(
            'configDatabaseSyncConnectionSuccess',
            'Connection successful.',
          ),
        );
        return;
      }
      while (mounted && state['done'] != true) {
        setState(() => _status = _progress(state));
        await Future<void>.delayed(const Duration(seconds: 1));
        if (!mounted) return;
        state = await widget.api.remoteSyncStatus();
      }
      if (!mounted) return;
      final success = state['success'] == true;
      _candidateFingerprint = null;
      setState(
        () => _status = success
            ? widget.text('remoteSyncFinished', 'Remote sync finished.')
            : state['message'] as String? ??
                  widget.text(
                    'remoteSyncRemoteFailedMessage',
                    'Remote database sync failed.',
                  ),
      );
      if (success && widget.importing) widget.onImported?.call();
    } catch (error) {
      final fingerprint = await _observedFingerprint(host, port);
      if (mounted) {
        setState(() {
          _status = error.toString();
          _candidateFingerprint = fingerprint;
          _retryCheck = check;
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _certificateKey(String host, int port) {
    var normalized = host.trim().toLowerCase().replaceFirst(
      RegExp(r'^https?://', caseSensitive: false),
      '',
    );
    if (normalized.startsWith('[') && normalized.endsWith(']')) {
      normalized = normalized.substring(1, normalized.length - 1);
    }
    return '$normalized:$port';
  }

  Future<String?> _observedFingerprint(String host, int port) async {
    try {
      final status = await widget.api.remoteSyncStatus();
      final fingerprints = status['untrustedCertificates'];
      if (fingerprints is! Map) return null;
      final value = fingerprints[_certificateKey(host, port)];
      return value is String ? value : null;
    } on Object {
      return null;
    }
  }

  Future<void> _trustAndRetry() async {
    final fingerprint = _candidateFingerprint;
    final host = _host.text.trim();
    final port = int.tryParse(_port.text.trim());
    if (fingerprint == null || host.isEmpty || port == null) return;
    setState(() => _busy = true);
    try {
      await widget.api.trustRemoteSyncCertificate(
        host: host,
        port: port,
        fingerprint: fingerprint,
      );
      if (!mounted) return;
      setState(() {
        _candidateFingerprint = null;
        _status = widget.text(
          'remoteSyncCertificateTrusted',
          'Certificate trusted. Retrying the connection…',
        );
        _busy = false;
      });
      await _run(check: _retryCheck);
    } catch (error) {
      if (mounted) {
        setState(() {
          _status = error.toString();
          _busy = false;
        });
      }
    }
  }

  Future<void> _forgetCertificate() async {
    final host = _host.text.trim();
    final port = int.tryParse(_port.text.trim());
    if (host.isEmpty || port == null || port < 1 || port > 65535) return;
    setState(() => _busy = true);
    try {
      await widget.api.removeRemoteSyncCertificatePin(host: host, port: port);
      if (mounted) {
        setState(
          () => _status = widget.text(
            'remoteSyncCertificateTrustCleared',
            'Saved certificate trust cleared, if present.',
          ),
        );
      }
    } catch (error) {
      if (mounted) setState(() => _status = error.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_busy,
    child: DesktopWindowAlertDialog(
      title: Text(_title),
      content: SizedBox(
        width: 450,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: _host,
                enabled: !_busy,
                decoration: InputDecoration(
                  labelText: widget.text(
                    'configDatabaseSyncRemoteHost',
                    'Host/IP',
                  ),
                ),
              ),
              TextField(
                controller: _port,
                enabled: !_busy,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(
                  labelText: widget.text(
                    'configDatabaseSyncRemotePort',
                    'Port',
                  ),
                ),
              ),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  onPressed: _busy ? null : _forgetCertificate,
                  child: Text(
                    widget.text(
                      'remoteSyncForgetCertificate',
                      'Forget saved certificate',
                    ),
                  ),
                ),
              ),
              CheckboxListTile(
                title: Text(
                  widget.text('configSyncConfiguration', 'Sync configuration'),
                ),
                value: _configuration,
                onChanged: _busy
                    ? null
                    : (value) =>
                          setState(() => _configuration = value ?? false),
              ),
              CheckboxListTile(
                title: Text(
                  widget.text(
                    'configSyncExternalPlayerPaths',
                    'Sync external player paths',
                  ),
                ),
                value: _configuration && _playerPaths,
                onChanged: _busy || !_configuration
                    ? null
                    : (value) => setState(() => _playerPaths = value ?? false),
              ),
              if (_busy) const LinearProgressIndicator(),
              if (_status.isNotEmpty) SelectableText(_status),
              if (_candidateFingerprint != null) ...[
                const SizedBox(height: 12),
                Text(
                  widget.text(
                    'remoteSyncCertificateFingerprint',
                    'Peer certificate SHA-256 fingerprint',
                  ),
                  style: Theme.of(context).textTheme.titleSmall,
                ),
                const SizedBox(height: 4),
                SelectableText(_candidateFingerprint!),
                const SizedBox(height: 4),
                Text(
                  widget.text(
                    'remoteSyncCertificateCompareBeforeTrust',
                    'Compare this fingerprint with the remote device through a separate trusted channel before trusting the certificate.',
                  ),
                ),
                Align(
                  alignment: Alignment.centerLeft,
                  child: FilledButton(
                    onPressed: _busy ? null : _trustAndRetry,
                    child: Text(
                      widget.text(
                        'remoteSyncTrustCertificate',
                        'Trust certificate and retry',
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.pop(context),
          child: Text(widget.text('commonClose', 'Close')),
        ),
        OutlinedButton(
          onPressed: _busy ? null : () => _run(check: true),
          child: Text(
            widget.text('configDatabaseSyncTestConnection', 'Test connection'),
          ),
        ),
        FilledButton(
          onPressed: _busy ? null : () => _run(check: false),
          child: Text(_title),
        ),
      ],
    ),
  );
}
