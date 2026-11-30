import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:taxi_logbook/main.dart';
import 'package:taxi_logbook/pauses.dart';
import 'package:taxi_logbook/shifts.dart';
import 'package:taxi_logbook/store.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('Actual work clips and merges breaks, while short-shift credit is separate', () {
    final start = DateTime(2026, 10, 6, 8);
    final shifts = [ShiftRecord(id: '1', start: start, end: start.add(const Duration(hours: 5)))];
    final pauses = [PauseRecord(id: '1', start: start.add(const Duration(hours: 1)),
      end: start.add(const Duration(hours: 1, minutes: 30))),
      PauseRecord(id: 'outside', start: start.subtract(const Duration(hours: 1)), end: start),
      PauseRecord(id: 'overlap', start: start.add(const Duration(hours: 1, minutes: 10)),
        end: start.add(const Duration(hours: 1, minutes: 20)))];
    final totals = workTotalsForDay(shifts, pauses, start, DateTime(2026, 10, 7));
    expect(totals.gross, const Duration(hours: 5));
    expect(totals.breaks, const Duration(minutes: 30));
    expect(totals.net, const Duration(hours: 4, minutes: 30));
    expect(totals.credited, const Duration(hours: 5));
    expect(requiredRecordedBreak(const Duration(hours: 6)), Duration.zero);
    expect(requiredRecordedBreak(const Duration(hours: 6, seconds: 1)), const Duration(minutes: 30));
    expect(requiredRecordedBreak(const Duration(hours: 9, seconds: 1)), const Duration(minutes: 45));
  });
  test('Night shifts split by local day and monthly hours include days without fares', () {
    final start = DateTime(2026, 10, 31, 22);
    final end = DateTime(2026, 11, 1, 6);
    final shifts = [ShiftRecord(id: 'night', start: start, end: end)];
    final pauses = [PauseRecord(id: 'cross', start: DateTime(2026, 10, 31, 23, 45),
      end: DateTime(2026, 11, 1, 0, 15))];
    final october = workTotals(shifts, pauses, DateTime(2026, 10), DateTime(2026, 11), end);
    final november = workTotalsForDay(shifts, pauses, DateTime(2026, 11, 1), end);
    expect(october.net, const Duration(hours: 1, minutes: 45));
    expect(november.net, const Duration(hours: 5, minutes: 45));
    expect(october.credited, october.net);
    expect(november.credited, november.net);
    expect(() => validateShift(shifts, ShiftRecord(id: 'overlap', start: start, end: end)), throwsFormatException);
    validateShift(shifts, ShiftRecord(id: 'next', start: end));
  });
  test('Shift end persists and atomically closes an active pause', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final store = LogbookStore(prefs)..load();
    final start = DateTime.utc(2026, 10, 6, 8);
    final shift = ShiftRecord(id: 'work', start: start, origin: ShiftOrigin.timer);
    await store.saveShift(shift);
    await store.savePause(PauseRecord(id: 'rest', start: start.add(const Duration(hours: 3))));
    final restored = LogbookStore(prefs)..load();
    expect(restored.shifts.single.running, true);
    await restored.finishShift(restored.shifts.single, start.add(const Duration(hours: 4)));
    final finished = LogbookStore(prefs)..load();
    expect(finished.shifts.single.running, false);
    expect(finished.pauses.single.end, finished.shifts.single.end);
    expect((jsonDecode(finished.exportJson()) as Map)['shifts'], hasLength(1));
    expect(workWarning(const WorkTotals(Duration(hours: 12), Duration(hours: 3), Duration.zero)), contains('12-Stunden'));
    expect(workWarning(const WorkTotals(Duration(hours: 10), Duration.zero, Duration.zero)), contains('10 Stunden'));
    expect(workWarning(const WorkTotals(Duration(hours: 8, minutes: 1), Duration.zero, Duration.zero)), contains('8 Stunden'));
  });
  testWidgets('Phone driver starts/ends a shift and enters one manually; no working hours are shown', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    SharedPreferences.setMockInitialValues({});
    final store = LogbookStore(await SharedPreferences.getInstance())..load();
    await tester.pumpWidget(LogbookApp(store: store));
    await tester.pumpAndSettle();
    // Shift bar at the top of Fahrten.
    await tester.tap(find.byKey(const Key('bar-start-shift')));
    await tester.pumpAndSettle();
    expect(store.shifts.single.running, true);
    expect(find.textContaining('Ende bis'), findsOneWidget);
    await tester.tap(find.byKey(const Key('bar-end-shift')));
    await tester.pumpAndSettle();
    expect(store.shifts.single.running, false);
    // Manual entry: Profil > Weitere Einstellungen > Schichten verwalten.
    await tester.tap(find.text('Profil'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('more-settings')));
    await tester.tap(find.byKey(const Key('more-settings')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('manage-shifts')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('manual-shift')));
    await tester.tap(find.byKey(const Key('manual-shift')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('save-manual-pause')));
    await tester.pumpAndSettle();
    expect(store.shifts, hasLength(2));
    // Back to the main tabs (two pushed pages).
    tester.state<NavigatorState>(find.byType(Navigator).first).pop();
    await tester.pumpAndSettle();
    tester.state<NavigatorState>(find.byType(Navigator).first).pop();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Monat'));
    await tester.pumpAndSettle();
    expect(find.text('Arbeitszeiten im Monat'), findsNothing);
    expect(find.textContaining('Arbeitszeit'), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets('Long shifts show no working-time warnings', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final store = LogbookStore(await SharedPreferences.getInstance())..load();
    await store.saveShift(ShiftRecord(id: 'long', start: DateTime.now().subtract(const Duration(hours: 11))));
    await tester.pumpWidget(LogbookApp(store: store));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('work-warning')), findsNothing);
    expect(find.byKey(const Key('shift-bar')), findsOneWidget);
    expect(find.textContaining('Arbeitszeit'), findsNothing);
    expect(find.textContaining('Stunden'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });
}
