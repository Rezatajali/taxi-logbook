import 'package:intl/intl.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:taxi_logbook/logbook.dart';
import 'package:taxi_logbook/main.dart';
import 'package:taxi_logbook/shift_rules.dart';
import 'package:taxi_logbook/shifts.dart';
import 'package:taxi_logbook/store.dart';

Future<LogbookStore> freshStore([Map<String, Object> values = const {}]) async {
  SharedPreferences.setMockInitialValues(values);
  return LogbookStore(await SharedPreferences.getInstance())..load();
}

void phone(WidgetTester tester) {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

void main() {
  test('Week revenue uses Monday-based weeks', () {
    expect(weekStart(DateTime(2026, 11, 20)), DateTime(2026, 11, 16)); // Friday -> Monday
    final trips = [
      Trip(id: 'a', at: DateTime(2026, 11, 16, 10), cents: 1000, source: 'Taxi', payment: PaymentMethod.cash),
      Trip(id: 'b', at: DateTime(2026, 11, 22, 23), cents: 500, source: 'Taxi', payment: PaymentMethod.cash),
      Trip(id: 'c', at: DateTime(2026, 11, 23, 9), cents: 700, source: 'Taxi', payment: PaymentMethod.cash),
    ];
    expect(weekRevenue(trips, DateTime(2026, 11, 16)), 1500);
    expect(weekRevenue(trips, DateTime(2026, 11, 23)), 700);
  });

  testWidgets('Daily goal shows progress once set', (tester) async {
    phone(tester);
    final store = await freshStore({LogbookStore.dailyGoalKey: 20000});
    await store.saveTrip(Trip(id: 'a', at: DateTime.now(), cents: 5000, source: 'Taxi', payment: PaymentMethod.cash));
    await tester.pumpWidget(LogbookApp(store: store));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('daily-goal')), findsOneWidget);
    await tester.tap(find.text('Monat'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('week-compare')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('A new fare without a shift starts one automatically', (tester) async {
    phone(tester);
    final store = await freshStore();
    await tester.pumpWidget(LogbookApp(store: store));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Fahrt erfassen'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('amount')), '1500');
    await tester.ensureVisible(find.text('Fahrt speichern'));
    await tester.tap(find.text('Fahrt speichern'));
    await tester.pumpAndSettle();
    expect(store.shifts.single.running, isTrue);
    expect(find.byKey(const Key('shift-auto-started')), findsOneWidget);
  });

  test('12 h + 1 h limit and 11 h rest', () {
    final start = DateTime(2026, 11, 26, 8);
    final shift = ShiftRecord(id: 's', start: start);
    Trip fare(DateTime at) => Trip(id: at.toString(), at: at, cents: 1000, source: 'Taxi', payment: PaymentMethod.cash);
    expect(shiftLatestEnd(shift), DateTime(2026, 11, 26, 20));
    // Still within 13 h: no automatic end.
    expect(automaticShiftEnd(shift, [], DateTime(2026, 11, 26, 20, 30)), isNull);
    // After 13 h: end at the last fare inside the shift ...
    expect(automaticShiftEnd(shift, [fare(DateTime(2026, 11, 26, 20, 40)), fare(DateTime(2026, 11, 27, 9))],
        DateTime(2026, 11, 26, 22)), DateTime(2026, 11, 26, 20, 40));
    // ... or at start + 12 h without fares.
    expect(automaticShiftEnd(shift, [], DateTime(2026, 11, 26, 22)), DateTime(2026, 11, 26, 20));
    final ended = shift.finish(DateTime(2026, 11, 26, 20));
    expect(restUntil([ended], DateTime(2026, 11, 26, 23)), DateTime(2026, 11, 27, 7));
    expect(restUntil([ended], DateTime(2026, 11, 27, 7, 1)), isNull);
  });

  testWidgets('A fare during the 11 h rest warns and starts no shift', (tester) async {
    phone(tester);
    final store = await freshStore();
    final now = DateTime.now();
    await store.saveShift(ShiftRecord(id: 'old', start: now.subtract(const Duration(hours: 10)),
        end: now.subtract(const Duration(hours: 2))));
    await tester.pumpWidget(LogbookApp(store: store));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Fahrt erfassen'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('amount')), '1500');
    await tester.ensureVisible(find.text('Fahrt speichern'));
    await tester.tap(find.text('Fahrt speichern'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('rest-warning')), findsOneWidget);
    expect(store.shifts, hasLength(1));
  });

  testWidgets('A shift running longer than 13 h is closed at its last fare', (tester) async {
    phone(tester);
    final store = await freshStore();
    final now = DateTime.now();
    final start = now.subtract(const Duration(hours: 14));
    final lastFare = DateTime(start.year, start.month, start.day, start.hour + 11, start.minute);
    await store.saveShift(ShiftRecord(id: 'long', start: start));
    await store.saveTrip(Trip(id: 'f', at: lastFare, cents: 2000, source: 'Taxi', payment: PaymentMethod.cash));
    await tester.pumpWidget(LogbookApp(store: store));
    await tester.pumpAndSettle();
    expect(store.shifts.single.running, isFalse);
    expect(store.shifts.single.end!.toLocal(), lastFare);
    expect(find.byKey(const Key('shift-auto-ended')), findsOneWidget);
  });

  testWidgets('After 12 h a dialog says stop; OK ends the shift', (tester) async {
    phone(tester);
    final store = await freshStore();
    final start = DateTime.now().subtract(const Duration(hours: 12, minutes: 20));
    await store.saveShift(ShiftRecord(id: 'twelve', start: start));
    await tester.pumpWidget(LogbookApp(store: store));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('shift-limit-dialog')), findsOneWidget);
    expect(store.shifts.single.running, isTrue);
    await tester.tap(find.byKey(const Key('shift-limit-ok')));
    await tester.pumpAndSettle();
    expect(store.shifts.single.running, isFalse);
    expect(find.byKey(const Key('shift-limit-dialog')), findsNothing);
    expect(find.byKey(const Key('shift-ended-ok')), findsOneWidget);
  });

  test('Goal streak and insights', () {
    final today = DateTime(2026, 11, 27); // Friday
    Trip on(DateTime at, int cents) => Trip(id: '$at', at: at, cents: cents, source: 'Taxi', payment: PaymentMethod.cash);
    final trips = [
      on(DateTime(2026, 11, 24, 19), 15000), on(DateTime(2026, 11, 25, 19), 16000),
      on(DateTime(2026, 11, 26, 19), 15500), on(DateTime(2026, 11, 27, 9), 5000),
    ];
    // Today (50 €) is below 150 €, so the streak counts Tue–Thu.
    expect(goalStreak(trips, const [], 15000, today), 3);
    expect(goalStreak(trips, const [], 0, today), 0);
    final more = [...trips,
      on(DateTime(2026, 11, 20, 20), 30000), on(DateTime(2026, 11, 13, 20), 28000)]; // Fridays
    final insight = revenueInsights(more, const [], today)!;
    expect(insight.weekday, DateTime.friday);
    expect(insight.fromHour, 18); // 18–21 covers 19:00 and 20:00
    expect(revenueInsights(trips, const [], today), isNull); // fewer than 5 days
  });

  testWidgets('Fahrten shows daily and weekly goals; Monat shows insights', (tester) async {
    phone(tester);
    final store = await freshStore({LogbookStore.dailyGoalKey: 10000, LogbookStore.weeklyGoalKey: 60000});
    final now = DateTime.now();
    for (var d = 0; d < 6; d++) {
      await store.saveTrip(Trip(id: 't$d', at: DateTime(now.year, now.month, now.day - d, 9),
        cents: 12000, source: 'Taxi', payment: PaymentMethod.cash));
    }
    await tester.pumpWidget(LogbookApp(store: store));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('daily-goal')), findsOneWidget);
    expect(find.byKey(const Key('weekly-goal')), findsOneWidget);
    expect(find.byKey(const Key('goal-streak')), findsOneWidget);
    expect(find.byKey(const Key('shift-bar')), findsOneWidget);
    await tester.tap(find.text('Monat'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('insights')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Uber total includes Uber Bar; regular fares show no "Taxi"', (tester) async {
    phone(tester);
    final store = await freshStore();
    final now = DateTime.now();
    await store.saveTrip(Trip(id: 'p', at: now, cents: 9000, source: 'Uber', payment: PaymentMethod.platform));
    await store.saveTrip(Trip(id: 'c', at: now, cents: 1000, source: 'Uber', payment: PaymentMethod.cash));
    await store.saveTrip(Trip(id: 'n', at: now, cents: 2000, source: 'Taxi', payment: PaymentMethod.cash));
    final summary = TripSummary(store.trips);
    expect(summary.uberCents, 10000);
    expect(summary.uberCashCents, 1000);
    await tester.pumpWidget(LogbookApp(store: store));
    await tester.pumpAndSettle();
    expect(find.text(money(10000)), findsWidgets);
    expect(find.textContaining('davon Uber Bar'), findsOneWidget);
    expect(find.textContaining('Taxi ·'), findsNothing);
    await tester.tap(find.text('Monat'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Umsatz nach Quelle'));
    await tester.pumpAndSettle();
    expect(find.text('Normal'), findsOneWidget);
    expect(find.text('Taxi'), findsNothing);
  });

  test('Working days count days with fares or shifts in the month', () {
    Trip on(DateTime at) => Trip(id: '$at', at: at, cents: 1000, source: 'Taxi', payment: PaymentMethod.cash);
    final shifts = [
      // Night shift 30.11. 20:00 -> 01.12. 03:00: the 01:00 fare belongs to November.
      ShiftRecord(id: 'n', start: DateTime(2026, 11, 30, 20), end: DateTime(2026, 12, 1, 3)),
      ShiftRecord(id: 'e', start: DateTime(2026, 12, 5, 8), end: DateTime(2026, 12, 5, 9)), // shift without fares
    ];
    final trips = [on(DateTime(2026, 12, 1, 1)), on(DateTime(2026, 12, 2, 10)), on(DateTime(2026, 12, 2, 12)),
      on(DateTime(2026, 12, 3, 10))];
    expect(workDaysInMonth(trips, shifts, DateTime(2026, 12)), 3); // 2., 3., 5.
    expect(workDaysInMonth(trips, shifts, DateTime(2026, 11)), 1); // 30.
  });

  testWidgets('Car is set once in Profil; fares get it and the day shows it', (tester) async {
    phone(tester);
    final store = await freshStore();
    await store.setCurrentCar('5678', 'B-AB 5678'); // a known older car
    await store.setCurrentCar('', '');
    await tester.pumpWidget(LogbookApp(store: store));
    await tester.pumpAndSettle();
    expect(find.textContaining('Kein Fahrzeug gewählt'), findsOneWidget);
    await tester.tap(find.text('Profil'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('car-setting')));
    await tester.pumpAndSettle();
    // Typing a known Konzession fills in its plate.
    await tester.enterText(find.byKey(const Key('car-konzession')), '5678');
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(find.byKey(const Key('car-plate'))).controller!.text, 'B-AB 5678');
    await tester.enterText(find.byKey(const Key('car-konzession')), '1234');
    await tester.enterText(find.byKey(const Key('car-plate')), 'b-tx 1234');
    await tester.tap(find.byKey(const Key('car-save')));
    await tester.pumpAndSettle();
    expect(store.currentKonzession, '1234');
    expect(store.currentKennzeichen, 'B-TX 1234');
    await tester.tap(find.text('Fahrten'));
    await tester.pumpAndSettle();
    expect(find.text('K 1234 · B-TX 1234'), findsOneWidget);
    await tester.tap(find.text('Fahrt erfassen'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('konzession')), findsNothing); // not in the fare form
    await tester.enterText(find.byKey(const Key('amount')), '1500');
    await tester.ensureVisible(find.text('Fahrt speichern'));
    await tester.tap(find.text('Fahrt speichern'));
    await tester.pumpAndSettle();
    expect(store.trips.single.konzession, '1234');
    expect(store.trips.single.kennzeichen, 'B-TX 1234');
    expect(find.textContaining('K 1234 ·'), findsOneWidget); // only in the car line, not per fare
  });

  testWidgets('Month lists working days; tapping one opens it in Fahrten', (tester) async {
    phone(tester);
    final store = await freshStore();
    final now = DateTime.now();
    final first = DateTime(now.year, now.month, 1, 10);
    await store.saveTrip(Trip(id: 'x', at: first, cents: 4200, source: 'Taxi',
      payment: PaymentMethod.cash, konzession: '777'));
    await tester.pumpWidget(LogbookApp(store: store));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Monat'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const ValueKey('work-day-1')));
    expect(find.textContaining('K 777'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('work-day-1')));
    await tester.pumpAndSettle();
    expect(find.text('Deine Fahrten'), findsOneWidget);
    expect(find.text(DateFormat('dd.MM.yyyy').format(first)), findsOneWidget);
  });
}
