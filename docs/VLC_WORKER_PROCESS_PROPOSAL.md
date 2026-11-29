# VLC worker process proposal

## Goal

Provide a recovery boundary for a libVLC call or native plugin that remains
wedged after the in-process lifecycle controls have timed out. A worker process
could be terminated by the desktop application without terminating the main
UIPTV JVM. This is a design proposal only; it does not replace the current VLC
integration.

## Architecture

- Keep the JavaFX application as the owner of playback UI, account resolution,
  provider URLs, playback settings and user actions.
- Start one isolated worker JVM per embedded VLC surface. The worker loads the
  existing vlcj/VLC integration and owns its native factory, media player,
  video surface and callbacks.
- Use a versioned local IPC protocol over a private named pipe on Windows or a
  Unix domain socket on macOS/Linux. If a portable pipe API proves too costly,
  use a loopback socket bound to an ephemeral port with a random one-time
  capability delivered over the child process stdin; never expose an unauthenticated
  fixed-port control service.
- Exchange bounded JSON control messages with request IDs and asynchronous
  responses. The first commands should cover initialize, play, stop, pause,
  seek, volume, track selection and shutdown. Worker events should report
  ready, playing, stopped, error, media metadata and process health.
- Keep video rendering separate from control IPC. Prototype a native child
  window handle or platform-supported embedded surface first. Do not assume a
  JavaFX `Canvas` can embed a heavyweight AWT/VLC surface owned by another JVM.

## Lifecycle and failure handling

The main process supervises worker startup, heartbeat and shutdown deadlines.
On a missed deadline, it terminates the worker process, releases the UI's
surface, records a sanitized failure and offers a bounded restart. Restarts
should use a small backoff and a per-player crash limit to avoid restart loops.
The worker must close VLC resources on orderly shutdown, while the supervisor
must still be able to reclaim the process after a native deadlock.

All provider URL resolution and database work remain in the main application.
Send a resolved playback URL only when playback begins, keep it out of logs and
IPC diagnostics, and clear retained command buffers where practical. Use the
existing proxy/source policy and process argument boundaries.

## Platform considerations

- **Windows:** named-pipe ACLs, child process tree termination, VLC DLL search
  paths, DPI and cross-process native window parenting require a prototype.
- **macOS:** app bundle signing/notarization must include the worker executable
  and VLC integration. Evaluate hardened-runtime entitlements and child-process
  launch behavior.
- **Linux:** package worker resources consistently with system VLC, and verify
  X11 and Wayland embedding paths separately.
- **All systems:** keep the current VLC 3.x system-library requirement and
  vlcj 4.x API. Do not change the player backend or switch to MPV as part of
  this proposal.

## Risks and validation gates

Cross-process video embedding, native handle ownership, audio devices,
fullscreen transitions and packaging may be less reliable than the current
in-process component. Begin with an isolated prototype that can play, stop and
recover from a deliberately hung worker on all three desktop platforms. Measure
startup and memory overhead, test repeated channel changes and verify clean
shutdown before considering integration. Until then, retain the lifecycle and
resource limits in `docs/VLC_PLAYBACK_LIFECYCLE.md`.
