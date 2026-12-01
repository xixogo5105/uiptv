import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// WebSocket keepalive that validates the exact Jetty 8-byte ping sequence.
///
/// `dart:io WebSocket.pingInterval` considers any pong a response. Remote Sync
/// requires the pong payload to match the currently outstanding sequence, so
/// this control-frame-only connection handles the framing directly.
class RemoteSyncKeepAliveConnection {
  RemoteSyncKeepAliveConnection(
    this._socket,
    this._interval,
    this._onValidPong,
  );

  static const _maximumFrameBytes = 64 * 1024;
  static const _maximumBufferedBytes = 256 * 1024;

  final Socket _socket;
  final Duration _interval;
  final void Function() _onValidPong;
  final BytesBuilder _pending = BytesBuilder(copy: false);
  StreamSubscription<List<int>>? _subscription;
  Timer? _pingTimer;
  int _sequence = 0;
  int? _awaitingPong;
  bool _closed = false;
  bool _fragmentOpen = false;

  void start() {
    if (_interval <= Duration.zero) {
      _close(1008, 'Invalid keep-alive interval');
      return;
    }
    _subscription = _socket.listen(
      _onData,
      onDone: _finish,
      onError: (Object _) => _finish(),
      cancelOnError: true,
    );
    _sendPing();
    _pingTimer = Timer.periodic(_interval, (_) => _sendPing());
  }

  void _sendPing() {
    if (_closed) return;
    if (_awaitingPong != null) {
      _close(1011, 'Guest heartbeat timed out');
      return;
    }
    final sequence = ++_sequence;
    final payload = ByteData(8)..setUint64(0, sequence, Endian.big);
    _awaitingPong = sequence;
    _writeControlFrame(0x9, payload.buffer.asUint8List());
  }

  void _onData(List<int> chunk) {
    if (_closed) return;
    if (_pending.length + chunk.length > _maximumBufferedBytes) {
      _close(1009, 'WebSocket frame is too large');
      return;
    }
    _pending.add(chunk);
    final bytes = _pending.takeBytes();
    var offset = 0;
    try {
      while (offset < bytes.length) {
        final frame = _decodeFrame(bytes, offset);
        if (frame == null) break;
        offset = frame.nextOffset;
        _handleFrame(frame);
        if (_closed) return;
      }
    } on _WebSocketProtocolError catch (error) {
      _close(error.closeCode, error.message);
      return;
    }
    if (offset < bytes.length) _pending.add(bytes.sublist(offset));
  }

  _RemoteSyncWebSocketFrame? _decodeFrame(Uint8List bytes, int offset) {
    if (bytes.length - offset < 2) return null;
    final first = bytes[offset];
    final second = bytes[offset + 1];
    final fin = (first & 0x80) != 0;
    if ((first & 0x70) != 0) {
      throw const _WebSocketProtocolError(1002, 'Unsupported WebSocket flags');
    }
    final opcode = first & 0x0f;
    final masked = (second & 0x80) != 0;
    if (!masked) {
      throw const _WebSocketProtocolError(1002, 'Client frames must be masked');
    }
    var length = second & 0x7f;
    var headerLength = 2;
    if (length == 126) {
      if (bytes.length - offset < 4) return null;
      length = (bytes[offset + 2] << 8) | bytes[offset + 3];
      headerLength = 4;
    } else if (length == 127) {
      if (bytes.length - offset < 10) return null;
      if ((bytes[offset + 2] & 0x80) != 0) {
        throw const _WebSocketProtocolError(1002, 'Invalid frame length');
      }
      length = 0;
      for (var index = 2; index < 10; index++) {
        length = (length << 8) | bytes[offset + index];
        if (length > _maximumFrameBytes) {
          throw const _WebSocketProtocolError(
            1009,
            'WebSocket frame is too large',
          );
        }
      }
      headerLength = 10;
    }
    if (length > _maximumFrameBytes) {
      throw const _WebSocketProtocolError(1009, 'WebSocket frame is too large');
    }
    final isControl = opcode >= 0x8;
    if (isControl && (!fin || length > 125)) {
      throw const _WebSocketProtocolError(1002, 'Invalid control frame');
    }
    final maskOffset = offset + headerLength;
    final payloadOffset = maskOffset + 4;
    final nextOffset = payloadOffset + length;
    if (bytes.length < nextOffset) return null;
    final payload = Uint8List(length);
    for (var index = 0; index < length; index++) {
      payload[index] =
          bytes[payloadOffset + index] ^ bytes[maskOffset + index % 4];
    }
    return _RemoteSyncWebSocketFrame(
      fin: fin,
      opcode: opcode,
      payload: payload,
      nextOffset: nextOffset,
    );
  }

  void _handleFrame(_RemoteSyncWebSocketFrame frame) {
    switch (frame.opcode) {
      case 0x0: // Continuation
        if (!_fragmentOpen) {
          throw const _WebSocketProtocolError(
            1002,
            'Unexpected continuation frame',
          );
        }
        if (frame.fin) _fragmentOpen = false;
      case 0x1: // Text
      case 0x2: // Binary
        if (_fragmentOpen) {
          throw const _WebSocketProtocolError(1002, 'Unexpected data frame');
        }
        _fragmentOpen = !frame.fin;
      case 0x8: // Close
        if (frame.payload.length == 1) {
          throw const _WebSocketProtocolError(1002, 'Invalid close frame');
        }
        _close(1000, '', echoPayload: frame.payload);
      case 0x9: // Ping
        _writeControlFrame(0xA, frame.payload);
      case 0xA: // Pong
        if (frame.payload.length == 8) {
          final sequence = ByteData.sublistView(frame.payload)
              .getUint64(0, Endian.big);
          if (sequence == _awaitingPong) {
            _awaitingPong = null;
            try {
              _onValidPong();
            } on ArgumentError {
              _close(1008, 'Remote sync session is no longer active');
            } on StateError {
              _close(1008, 'Remote sync session is no longer active');
            }
          }
        }
      default:
        throw const _WebSocketProtocolError(1002, 'Unknown WebSocket opcode');
    }
  }

  void _writeControlFrame(int opcode, List<int> payload) {
    if (_closed || payload.length > 125) return;
    _socket.add([0x80 | opcode, payload.length, ...payload]);
  }

  void _close(int statusCode, String reason, {Uint8List? echoPayload}) {
    if (_closed) return;
    _closed = true;
    _pingTimer?.cancel();
    unawaited(_subscription?.cancel());
    if (echoPayload != null && echoPayload.length <= 125) {
      _socket.add([0x88, echoPayload.length, ...echoPayload]);
    } else {
      final reasonBytes = utf8.encode(reason);
      final safeReason = reasonBytes.length > 123
          ? reasonBytes.sublist(0, 123)
          : reasonBytes;
      final payload = ByteData(2)..setUint16(0, statusCode, Endian.big);
      _socket.add([
        0x88,
        safeReason.length + 2,
        ...payload.buffer.asUint8List(),
        ...safeReason,
      ]);
    }
    unawaited(() async {
      try {
        await _socket.flush();
        await _socket.close();
      } on SocketException {
        _socket.destroy();
      }
    }());
  }

  void _finish() {
    if (_closed) return;
    _closed = true;
    _pingTimer?.cancel();
  }
}

class _RemoteSyncWebSocketFrame {
  const _RemoteSyncWebSocketFrame({
    required this.fin,
    required this.opcode,
    required this.payload,
    required this.nextOffset,
  });

  final bool fin;
  final int opcode;
  final Uint8List payload;
  final int nextOffset;
}

class _WebSocketProtocolError implements Exception {
  const _WebSocketProtocolError(this.closeCode, this.message);

  final int closeCode;
  final String message;
}
