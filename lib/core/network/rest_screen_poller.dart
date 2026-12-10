import 'dart:async';
import 'package:flutter/widgets.dart';

/// Koordinator polling REST non-overlapping yang sadar-siklus-hidup (lifecycle-aware).
/// - Menjadwalkan timer berikutnya HANYA setelah siklus polling sebelumnya selesai (`_inFlight` guard),
///   sehingga tidak pernah terjadi penumpukan request HTTP paralel meskipun server lambat/timeout.
/// - Menghentikan timer secara otomatis saat aplikasi berada di background (`paused`/`hidden`/`detached`)
///   atau ketika widget pemilik telah `dispose()` (aman untuk `flutter_test` tanpa timer bocor).
class RestScreenPoller with WidgetsBindingObserver {
  final Duration interval;
  final Future<void> Function() onPoll;
  final bool Function()? isEnabled;

  Timer? _timer;
  bool _disposed = false;
  bool _inFlight = false;
  bool _appActive = true;

  RestScreenPoller({
    required this.onPoll,
    this.interval = const Duration(seconds: 5),
    this.isEnabled,
  });

  /// Memulai penjadwalan polling periodik dan mendaftarkan observer lifecycle aplikasi.
  void start() {
    if (_disposed) return;
    WidgetsBinding.instance.addObserver(this);
    _scheduleNext();
  }

  /// Memicu satu siklus polling segera secara aman tanpa tumpang tindih dengan siklus yang sedang berjalan.
  Future<void> triggerNow() async {
    if (_disposed || _inFlight) return;
    if (isEnabled != null && !isEnabled!()) return;
    _timer?.cancel();
    _timer = null;
    await _runCycle();
  }

  void _scheduleNext() {
    _timer?.cancel();
    _timer = null;
    if (_disposed || !_appActive) return;
    if (isEnabled != null && !isEnabled!()) return;

    _timer = Timer(interval, () {
      _timer = null;
      unawaited(_runCycle());
    });
  }

  Future<void> _runCycle() async {
    if (_disposed || !_appActive || _inFlight) return;
    if (isEnabled != null && !isEnabled!()) return;

    _inFlight = true;
    try {
      await onPoll();
    } catch (_) {
      // Kesalahan jaringan sudah ditangani di masing-masing ApiService tanpa memutus jadwal polling berikutnya.
    } finally {
      _inFlight = false;
      if (!_disposed && _appActive) {
        _scheduleNext();
      }
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (_disposed) return;
    final shouldBeActive = state == AppLifecycleState.resumed ||
        state == AppLifecycleState.inactive;
    if (shouldBeActive == _appActive) return;
    _appActive = shouldBeActive;
    if (_appActive) {
      _scheduleNext();
    } else {
      _timer?.cancel();
      _timer = null;
    }
  }

  /// Membatalkan timer secara permanen dan melepas observer lifecycle saat screen `dispose()`.
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _timer?.cancel();
    _timer = null;
    WidgetsBinding.instance.removeObserver(this);
  }
}
