import 'dart:async';
import 'dart:math';
import 'dart:ui';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:libre_bm6_app/ble.dart';
import 'package:libre_bm6_app/l10n/app_localizations.dart';
import 'package:libre_bm6_app/live_session.dart';
import 'package:libre_bm6_universal_ble/libre_bm6_universal_ble.dart';

const deviceId = 'A1:B2:C3:D4:E5:F6';

LiveData frame({double voltage = 12.6}) => LiveData(
  temperature: 20,
  status: 0,
  stateOfCharge: 80,
  voltage: voltage,
  rapidAccelerations: 0,
  rapidDecelerations: 0,
);

/// A fake `liveData` that records every connection.
class FakeLink {
  FakeLink({this.cancelDelay = Duration.zero});

  final Duration cancelDelay;

  /// Thrown by every cancel once set.
  Object? cancelError;
  final streams = <StreamController<LiveData>>[];
  int active = 0;
  int maxActive = 0;
  int cancels = 0;

  StreamController<LiveData> get last => streams.last;

  Stream<LiveData> call(String id) {
    final controller = StreamController<LiveData>(
      onListen: () => maxActive = max(maxActive, ++active),
      onCancel: () async {
        cancels++;
        // A zero delay would still be a timer, which defers onDone.
        if (cancelDelay > Duration.zero) {
          await Future<void>.delayed(cancelDelay);
        }
        active--;
        if (cancelError case final error?) throw error;
      },
    );
    streams.add(controller);
    return controller.stream;
  }
}

void main() {
  late FakeLink link;
  late LiveSession session;
  late int changes;

  void startSession(FakeAsync async, {Duration? cancelDelay}) {
    link = FakeLink(cancelDelay: cancelDelay ?? Duration.zero);
    changes = 0;
    session = LiveSession(link.call, deviceId, onChange: () => changes++)
      ..start();
    async.flushMicrotasks();
  }

  /// Asserts that the next connection opens after exactly [delay].
  void expectReconnectAfter(FakeAsync async, Duration delay) {
    final count = link.streams.length;
    async.elapse(delay - const Duration(milliseconds: 1));
    expect(link.streams, hasLength(count), reason: 'too early for $delay');
    async.elapse(const Duration(milliseconds: 1));
    expect(link.streams, hasLength(count + 1), reason: 'late for $delay');
  }

  group('LiveSession', () {
    test('connects on start and goes live on the first frame', () {
      fakeAsync((async) {
        startSession(async);
        expect(link.streams, hasLength(1));
        expect(session.state, LinkState.connecting);

        link.last.add(frame(voltage: 12.5));
        async.flushMicrotasks();

        expect(session.state, LinkState.live);
        expect(session.latest?.voltage, 12.5);
        expect(changes, 1);
      });
    });

    test('reconnects after an error followed by done', () {
      fakeAsync((async) {
        startSession(async);
        final error = Exception('setup failed');
        link.last
          ..addError(error)
          ..close();
        async.flushMicrotasks();

        expect(session.state, LinkState.reconnecting);
        expect(session.lastError, error);
        expectReconnectAfter(async, const Duration(seconds: 2));
      });
    });

    test('reconnects after done and reports a disconnect', () {
      fakeAsync((async) {
        startSession(async);
        link.last.add(frame());
        link.last.close();
        async.flushMicrotasks();

        expect(session.state, LinkState.reconnecting);
        expect(session.lastError, LinkProblem.disconnected);
        expectReconnectAfter(async, const Duration(seconds: 2));
      });
    });

    test('treats an error event as non-fatal', () {
      fakeAsync((async) {
        startSession(async);
        link.last.add(frame());
        final error = ArgumentError('short notification');
        link.last.addError(error);
        async.elapse(const Duration(seconds: 5));

        expect(session.state, LinkState.live);
        expect(session.lastError, error);
        expect(link.streams, hasLength(1));
      });
    });

    test('doubles the delay up to 30 seconds', () {
      fakeAsync((async) {
        startSession(async);
        for (final seconds in [2, 4, 8, 16, 30, 30]) {
          link.last.close();
          async.flushMicrotasks();
          expectReconnectAfter(async, Duration(seconds: seconds));
        }
      });
    });

    test('resets the delay after a frame arrives', () {
      fakeAsync((async) {
        startSession(async);
        for (final seconds in [2, 4]) {
          link.last.close();
          async.flushMicrotasks();
          expectReconnectAfter(async, Duration(seconds: seconds));
        }
        link.last.add(frame());
        link.last.close();
        async.flushMicrotasks();

        expectReconnectAfter(async, const Duration(seconds: 2));
        expect(session.lastError, LinkProblem.disconnected);
      });
    });

    test('clears the last error on the first frame of a connection', () {
      fakeAsync((async) {
        startSession(async);
        link.last.close();
        async.elapse(const Duration(seconds: 2));
        link.last.add(frame());
        async.flushMicrotasks();

        expect(session.lastError, isNull);
      });
    });

    test('keeps an error after the first frame of a connection', () {
      fakeAsync((async) {
        startSession(async);
        final error = ArgumentError('short notification');
        link.last
          ..add(frame())
          ..addError(error)
          ..add(frame());
        async.flushMicrotasks();

        expect(session.lastError, error);
      });
    });

    test('restarts when no frame arrives for 10 seconds while live', () {
      fakeAsync((async) {
        startSession(async);
        link.last.add(frame());
        async.elapse(const Duration(seconds: 9));
        link.last.add(frame());
        async.elapse(const Duration(seconds: 9));
        expect(session.state, LinkState.live);

        async.elapse(const Duration(seconds: 1));
        expect(session.state, LinkState.reconnecting);
        expect(session.lastError, LinkProblem.stalled);
        expect(link.cancels, 1);
        expectReconnectAfter(async, const Duration(seconds: 2));
      });
    });

    test('reports not found when no first frame arrives for 40 seconds', () {
      fakeAsync((async) {
        startSession(async);
        async.elapse(const Duration(milliseconds: 39999));
        expect(session.state, LinkState.connecting);
        expect(link.cancels, 0);

        async.elapse(const Duration(milliseconds: 1));
        expect(session.state, LinkState.reconnecting);
        expect(session.lastError, LinkProblem.notFound);
        expect(link.cancels, 1);
        expectReconnectAfter(async, const Duration(seconds: 2));

        // The reconnect is silent too, so it is dropped and backs off.
        async.elapse(const Duration(seconds: 40));
        expect(link.cancels, 2);
        expectReconnectAfter(async, const Duration(seconds: 4));
      });
    });

    test('a session error before the first-frame timeout still wins', () {
      fakeAsync((async) {
        startSession(async);
        final error = Exception('setup failed');
        link.last.addError(error);
        async.elapse(const Duration(milliseconds: 39999));
        expect(session.state, LinkState.connecting);
        expect(link.cancels, 0);

        async.elapse(const Duration(milliseconds: 1));
        expect(session.state, LinkState.reconnecting);
        expect(link.cancels, 1);
        expect(session.lastError, error);
      });
    });

    test('a live link past 40 seconds is never restarted', () {
      fakeAsync((async) {
        startSession(async);
        for (var i = 0; i < 60; i++) {
          link.last.add(frame());
          async.elapse(const Duration(seconds: 1));
        }

        expect(session.state, LinkState.live);
        expect(session.lastError, isNull);
        expect(link.cancels, 0);
        expect(link.streams, hasLength(1));
      });
    });

    test('reports a stall, not not found, when frames stopped after one', () {
      fakeAsync((async) {
        startSession(async);
        link.last.add(frame());
        async.elapse(const Duration(seconds: 10));

        expect(session.lastError, LinkProblem.stalled);
      });
    });

    test('reports a disconnect when the stream ends after a frame', () {
      fakeAsync((async) {
        startSession(async);
        link.last.add(frame());
        async.elapse(const Duration(seconds: 5));
        link.last.close();
        async.flushMicrotasks();

        expect(session.lastError, LinkProblem.disconnected);
      });
    });

    test('waits for the old cancel before connecting again', () {
      fakeAsync((async) {
        startSession(async, cancelDelay: const Duration(seconds: 3));
        link.last.add(frame());
        async.elapse(const Duration(seconds: 10));
        expect(session.state, LinkState.reconnecting);

        // 3 s of cancel, then the 2 s delay.
        async.elapse(const Duration(milliseconds: 4999));
        expect(link.streams, hasLength(1));
        async.elapse(const Duration(milliseconds: 1));
        expect(link.streams, hasLength(2));
        expect(link.maxActive, 1);
      });
    });

    test('a cancel during the reconnect wait stops reconnecting', () {
      fakeAsync((async) {
        startSession(async);
        link.last.close();
        async.elapse(const Duration(seconds: 1));
        var closed = false;
        session.close().then((_) => closed = true);
        async.elapse(const Duration(minutes: 5));

        expect(closed, isTrue);
        expect(link.streams, hasLength(1));
      });
    });

    test('close disconnects and completes after the cancel', () {
      fakeAsync((async) {
        startSession(async, cancelDelay: const Duration(seconds: 2));
        link.last.add(frame());
        async.flushMicrotasks();
        var closed = false;
        session.close().then((_) => closed = true);
        async.elapse(const Duration(seconds: 1));
        expect(link.cancels, 1);
        expect(closed, isFalse);

        async.elapse(const Duration(minutes: 1));
        expect(closed, isTrue);
        expect(link.active, 0);
        expect(link.streams, hasLength(1));
      });
    });

    test('close completes when the cancel fails', () {
      fakeAsync((async) {
        startSession(async);
        link.last.add(frame());
        link.cancelError = StateError('Bluetooth is off');
        var closed = false;
        session.close().then((_) => closed = true);
        async.flushMicrotasks();

        expect(closed, isTrue);
      });
    });

    group('after another session for the same device closed', () {
      /// Closes a session whose cancel takes 30 s, then starts a new one.
      LiveSession reopen(FakeAsync async) {
        startSession(async, cancelDelay: const Duration(seconds: 30));
        session.close();
        final next = LiveSession(link.call, deviceId, onChange: () {})..start();
        async.elapse(const Duration(milliseconds: 29999));
        expect(link.streams, hasLength(1));
        return next;
      }

      void finish(FakeAsync async, LiveSession next) {
        next.close();
        async.elapse(const Duration(minutes: 2));
        expect(link.active, 0);
        expect(link.maxActive, 1);
      }

      test('waits for that close, then allows a full first-frame wait', () {
        fakeAsync((async) {
          final next = reopen(async);
          async.elapse(const Duration(milliseconds: 1));
          expect(link.streams, hasLength(2));

          async.elapse(const Duration(milliseconds: 39999));
          expect(next.state, LinkState.connecting);
          expect(next.lastError, isNull);
          async.elapse(const Duration(milliseconds: 1));
          expect(next.lastError, LinkProblem.notFound);
          finish(async, next);
        });
      });

      test('a restart during the wait connects once', () {
        fakeAsync((async) {
          final next = reopen(async)..restart();
          async.elapse(const Duration(seconds: 1));

          expect(link.streams, hasLength(2));
          finish(async, next);
        });
      });

      test('waits even if a session closed unstarted in between', () {
        fakeAsync((async) {
          startSession(async, cancelDelay: const Duration(seconds: 30));
          session.close();
          LiveSession(link.call, deviceId, onChange: () {}).close();
          async.flushMicrotasks();
          final next = LiveSession(link.call, deviceId, onChange: () {})
            ..start();
          async.elapse(const Duration(seconds: 29));
          expect(link.streams, hasLength(1));

          async.elapse(const Duration(seconds: 1));
          expect(link.streams, hasLength(2));
          finish(async, next);
        });
      });

      test('closing during the wait never connects', () {
        fakeAsync((async) {
          finish(async, reopen(async));
          expect(link.streams, hasLength(1));
        });
      });

      test('ignores frames that arrive while its own close waits', () {
        fakeAsync((async) {
          startSession(async, cancelDelay: const Duration(seconds: 2));
          // Opened before the first session closes, as when a page is reopened
          // while the old one is still animating out.
          var nextChanges = 0;
          final next = LiveSession(
            link.call,
            deviceId,
            onChange: () => nextChanges++,
          )..start();
          session.close();
          next.close();
          async.elapse(const Duration(seconds: 1));
          link.last.add(frame());
          async.elapse(const Duration(seconds: 4));

          expect(link.active, 0);
          expect(nextChanges, 0);
          expect(async.pendingTimers, isEmpty);
        });
      });

      test('another device does not wait', () {
        fakeAsync((async) {
          startSession(async, cancelDelay: const Duration(seconds: 30));
          session.close();
          final other = LiveSession(link.call, 'other', onChange: () {})
            ..start();
          expect(link.streams, hasLength(2));

          other.close();
          async.elapse(const Duration(minutes: 1));
        });
      });
    });

    test('restart while live waits for the old cancel and resets backoff', () {
      fakeAsync((async) {
        startSession(async, cancelDelay: const Duration(seconds: 2));
        // Grow the backoff first. Each end waits 2 s for its cancel.
        link.last.close();
        async.elapse(const Duration(seconds: 4));
        link.last.close();
        async.elapse(const Duration(seconds: 6));
        link.last.add(frame(voltage: 12.4));
        async.flushMicrotasks();
        expect(link.streams, hasLength(3));

        var done = false;
        session.restart().then((_) => done = true);
        async.flushMicrotasks();
        expect(session.state, LinkState.reconnecting);
        expect(session.latest?.voltage, 12.4);
        expect(link.streams, hasLength(3));

        async.elapse(const Duration(seconds: 2));
        expect(link.streams, hasLength(4));
        expect(link.maxActive, 1);
        expect(done, isFalse);

        link.last.add(frame());
        async.flushMicrotasks();
        expect(done, isTrue);
        expect(session.history, [12.4, 12.6]);

        // The backoff is back at its first value, after the 2 s cancel.
        link.last.close();
        async.elapse(const Duration(seconds: 2));
        expectReconnectAfter(async, const Duration(seconds: 2));
      });
    });

    test('restart during a backoff wait connects once, immediately', () {
      fakeAsync((async) {
        startSession(async);
        link.last.close();
        async.elapse(const Duration(seconds: 1));

        session.restart();
        async.flushMicrotasks();
        expect(link.streams, hasLength(2));

        async.elapse(const Duration(seconds: 30));
        expect(link.streams, hasLength(2));
      });
    });

    test('restart while an automatic cancel is pending connects once', () {
      fakeAsync((async) {
        startSession(async, cancelDelay: const Duration(seconds: 3));
        link.last.add(frame());
        async.elapse(const Duration(seconds: 10)); // stall, cancel pending

        session.restart();
        async.elapse(const Duration(seconds: 30));

        expect(link.streams, hasLength(2));
        expect(link.maxActive, 1);
      });
    });

    test('restart twice in a row is a single restart', () {
      fakeAsync((async) {
        startSession(async);
        link.last.add(frame());
        async.flushMicrotasks();

        final first = session.restart();
        final second = session.restart();
        async.elapse(const Duration(seconds: 1));

        expect(identical(first, second), isTrue);
        expect(link.streams, hasLength(2));
        expect(link.cancels, 1);
      });
    });

    test('restart gives up after 10 seconds and can be retried', () {
      fakeAsync((async) {
        startSession(async);
        var done = false;
        session.restart().then((_) => done = true);
        async.elapse(const Duration(milliseconds: 9999));
        expect(done, isFalse);
        async.elapse(const Duration(milliseconds: 1));
        expect(done, isTrue);
        expect(link.streams, hasLength(2));

        session.restart();
        async.flushMicrotasks();
        expect(link.streams, hasLength(3));
        expect(link.maxActive, 1);
      });
    });

    test('restarts during one slow cancel connect once', () {
      fakeAsync((async) {
        startSession(async, cancelDelay: const Duration(seconds: 25));
        async.elapse(const Duration(seconds: 5));
        session.restart();
        // The first restart gives up at 15 s, so this one starts afresh.
        async.elapse(const Duration(seconds: 11));
        session.restart();
        async.elapse(const Duration(seconds: 14));

        link.last.add(frame());
        async.flushMicrotasks();
        expect(link.streams, hasLength(2));
        expect(link.maxActive, 1);
        expect(session.history, hasLength(1));

        session.close();
        async.elapse(const Duration(seconds: 25));
        expect(link.active, 0);
      });
    });

    test('restart completes when the new connection reports an error', () {
      fakeAsync((async) {
        startSession(async);
        var done = false;
        session.restart().then((_) => done = true);
        async.flushMicrotasks();

        link.last.addError(Exception('setup failed'));
        async.flushMicrotasks();
        expect(done, isTrue);
      });
    });

    test('restart after close does nothing', () {
      fakeAsync((async) {
        startSession(async);
        session.close();
        async.flushMicrotasks();

        var done = false;
        session.restart().then((_) => done = true);
        async.elapse(const Duration(minutes: 1));

        expect(done, isTrue);
        expect(link.streams, hasLength(1));
      });
    });

    test('keeps only the most recent voltages', () {
      fakeAsync((async) {
        link = FakeLink();
        session = LiveSession(
          link.call,
          deviceId,
          onChange: () {},
          historyLength: 3,
        )..start();
        for (final voltage in [12.1, 12.2, 12.3, 12.4]) {
          link.last.add(frame(voltage: voltage));
        }
        async.flushMicrotasks();

        expect(session.history, [12.2, 12.3, 12.4]);
        session.close();
        async.flushMicrotasks();
      });
    });
  });

  group('describeError', () {
    final l = lookupAppLocalizations(const Locale('en'));

    test('describes not found as an out-of-range monitor', () {
      expect(
        describeError(l, LinkProblem.notFound),
        'The battery monitor was not found. Is it in range?',
      );
    });

    test('keeps the disconnected and stalled messages', () {
      expect(describeError(l, LinkProblem.disconnected), l.errorDisconnected);
      expect(describeError(l, LinkProblem.stalled), l.errorStalled);
    });
  });
}
