// Renders past workouts and fixing them: a workout left running for hours on the check, the list of past workouts, the
// latest and an older one, typing a time and a rep count, the delete question, and the ways in from Today and Progress,
// light and dark, to PNG files. Not part of the suite:
//   flutter test --run-skipped test/shots_history_test.dart   (SHOTS_DIR sets the folder, build/shots by default)
@Skip('Screenshots of past workouts for review, not a check.')
library;

import 'package:easyday/logic/after.dart';
import 'package:easyday/logic/score.dart';
import 'package:easyday/ui/app.dart';
import 'package:easyday/ui/edit_drawer.dart';
import 'package:easyday/ui/entry.dart';
import 'package:easyday/ui/history.dart';
import 'package:easyday/ui/session.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'shots_app_test.dart' show shoot;
import 'shots_logged_test.dart' show play;
import 'shots_test.dart' show loadFonts;

void main() {
  testWidgets('past workouts', (tester) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.runAsync(loadFonts);

    // two workouts: one two days ago, and today's, ended three hours after its last set (left running)
    final store = play((x) => [for (final e in x.exercises) List.filled(e.sets.length, e.hi)],
        before: (x) => [for (final e in x.exercises) List.filled(e.sets.length, e.hi - 2)], warmup: 5, minutes: 60);
    final x = store.state.active!;
    final now = DateTime.now();
    moveWorkoutStart(x, now.subtract(const Duration(hours: 4)));
    setEndedAt(x, now.subtract(const Duration(minutes: 5)));

    // on the check, before it counts: the whole time typed at the top of the details
    await shoot(tester, store, () => const SessionScreen(), 'w0-logged-details', then: () async {
      await tester.tap(find.text('Check or fix details'));
    });
    await shoot(tester, store, () => const SessionScreen(), 'w0b-logged-took', then: () async {
      await tester.tap(find.text('Check or fix details'));
      await tester.pump(const Duration(seconds: 1));
      await tester.tap(find.text(hms(checkSeconds(x, now))));
    });

    store.update((s) => finishSession(s, x, Finish(endRead: EndRead.done), x.endedAt!));
    final older = store.state.sessions.first;

    await shoot(tester, store, () => const Shell(), 'w1-today-done', height: 1300);
    await shoot(tester, store, () => const Shell(), 'w2-progress', height: 1300, then: () async { await tester.tap(find.text('Progress')); });
    await shoot(tester, store, () => const WorkoutsScreen(), 'w3-list');
    await shoot(tester, store, () => PastWorkoutScreen(x), 'w4-latest', height: 2300);
    await shoot(tester, store, () => PastWorkoutScreen(x), 'w5-took', then: () async { await tester.tap(find.text('Took').first); });
    await shoot(tester, store, () => PastWorkoutScreen(x), 'w5b-ended', then: () async { await tester.tap(find.text('Ended')); });

    // fixed: it took 52 minutes
    editSession(store, x, () => setWorkoutSeconds(x, 52 * 60, now));
    await shoot(tester, store, () => PastWorkoutScreen(x), 'w6-fixed', height: 2300);
    await shoot(tester, store, () => PastWorkoutScreen(x), 'w7-drawer', then: () async {
      await tester.tap(find.text('1').first);
      await tester.pump(const Duration(seconds: 1));
    });
    await shoot(tester, store, () => PastWorkoutScreen(x), 'w8-type-reps', then: () async {
      await tester.tap(find.text('1').first);
      await tester.pump(const Duration(seconds: 1));
      final reps = find.descendant(of: find.byType(BottomSheet), matching: find.text('${x.exercises[0].sets[0].reps}')).first;
      tester.widget<InkWell>(find.ancestor(of: reps, matching: find.byType(InkWell)).first).onTap!();
    });
    await shoot(tester, store, () => PastWorkoutScreen(older), 'w9-older', height: 2000);
    await shoot(tester, store, () => PastWorkoutScreen(x), 'w10-delete', then: () async { await tester.tap(find.byIcon(LucideIcons.trash2)); });
    expect(tester.takeException(), isNull);
  });
}
