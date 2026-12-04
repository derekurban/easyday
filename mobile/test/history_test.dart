// Fixing a finished workout: the latest counts again, an older one is fixed as a record, a deleted one takes back
// what it changed, and the times move the way the past workout screen says.
import 'dart:convert';

import 'package:easyday/data/model.dart';
import 'package:easyday/logic/after.dart';
import 'package:easyday/logic/score.dart';
import 'package:easyday/logic/workout.dart';
import 'package:flutter_test/flutter_test.dart';

import 'logic_test.dart' show fresh, run, t0;

void main() {
  group('the latest workout counts again', () {
    test('a fix to its reps changes where the exercise lands next time, and back', () {
      final s = fresh();
      final a = run(s, t0, known: true);
      final i = a.exercises.indexWhere((e) => e.exercise.loaded);
      final e = a.exercises[i];
      expect(s.ex[e.exId]!.rung, e.rung + 1, reason: 'every set at the top: up next time');
      expect(recountable(s, a), isTrue);

      // the sets were really at the bottom of the range: no step up
      for (var k = 0; k < e.sets.length; k++) { fixSet(a, (ex: i, set: k), e.lo); }
      expect(recountLast(s), isTrue);
      expect(s.ex[e.exId]!.rung, e.rung, reason: 'held at the bottom of the range');
      expect(s.sessions, hasLength(1));
      expect(identical(s.sessions.last, a), isTrue);
      expect(s.ex[e.exId]!.appearances, 1 + 1, reason: 'counted once, not once per fix');

      // fixed back: up again
      for (var k = 0; k < e.sets.length; k++) { fixSet(a, (ex: i, set: k), e.target); }
      recountLast(s);
      expect(s.ex[e.exId]!.rung, e.rung + 1);
    });

    test('a level changed by hand since is kept', () {
      final s = fresh();
      final a = run(s, t0, known: true);
      final loaded = [for (var i = 0; i < a.exercises.length; i++) if (a.exercises[i].exercise.loaded) i];
      expect(loaded.length, greaterThanOrEqualTo(2));
      final handId = a.exercises[loaded[0]].exId;
      s.ex[handId]!.rung = 7;
      final j = loaded[1], e = a.exercises[j];
      for (var k = 0; k < e.sets.length; k++) { fixSet(a, (ex: j, set: k), e.lo); }
      recountLast(s);
      expect(s.ex[handId]!.rung, 7);
      expect(s.ex[e.exId]!.rung, e.rung);
      // and again: still kept
      recountLast(s);
      expect(s.ex[handId]!.rung, 7);
    });

    test('what it changed survives a save and a reload', () {
      final s = fresh();
      final a = run(s, t0, known: true);
      final i = a.exercises.indexWhere((e) => e.exercise.loaded);
      final e = a.exercises[i];
      final r = AppState.fromJson(jsonDecode(jsonEncode(s.toJson())) as Map<String, dynamic>);
      final x = r.sessions.last;
      expect(recountable(r, x), isTrue);
      for (var k = 0; k < e.sets.length; k++) { fixSet(x, (ex: i, set: k), e.lo); }
      recountLast(r);
      expect(r.ex[e.exId]!.rung, e.rung);
    });

    test('a workout under way stays under way', () {
      final s = fresh();
      run(s, t0, known: true);
      final b = s.sessions.last;
      final live = Session(id: 'x', type: 'lift', name: 'Live', locationId: 'l1', energy: Energy.normal, timeMinutes: 35, energyChosen: false, timeChosen: false, stateAtStart: PersonState.active);
      s.active = live;
      recountLast(s);
      expect(identical(s.active, live), isTrue);
      expect(identical(s.sessions.last, b), isTrue);
    });
  });

  group('older workouts and deleting', () {
    test('an older workout is not counted again, and deleting it leaves the levels alone', () {
      final s = fresh();
      final a = run(s, t0, known: true);
      run(s, t0.add(const Duration(days: 2)), known: true);
      expect(recountable(s, a), isFalse);
      final levels = jsonEncode(s.ex.map((k, v) => MapEntry(k, v.toJson())));
      deleteSession(s, a);
      expect(s.sessions, hasLength(1));
      expect(jsonEncode(s.ex.map((k, v) => MapEntry(k, v.toJson()))), levels);
    });

    test('deleting the latest takes back what it changed', () {
      final s = fresh();
      run(s, t0, known: true);
      final levels = jsonEncode(s.ex.map((k, v) => MapEntry(k, v.toJson())));
      final b = run(s, t0.add(const Duration(days: 2)));
      deleteSession(s, b);
      expect(s.sessions, hasLength(1));
      expect(s.lastFinish, isNull);
      // the exercises only the second workout did come back as never done; the rest as they were
      for (final k in s.ex.keys) {
        final was = (jsonDecode(levels) as Map)[k];
        if (was != null) expect(jsonEncode(s.ex[k]!.toJson()), jsonEncode(was), reason: k);
      }
    });
  });

  group('the times of a finished workout', () {
    test('the whole time: the end moves, never before the last set', () {
      final s = fresh();
      final a = run(s, t0, known: true);
      final last = a.exercises.expand((e) => e.sets).map((x) => x.at!).reduce((p, q) => p.isAfter(q) ? p : q);
      // left running for three hours
      setEndedAt(a, last.add(const Duration(hours: 3)));
      expect(workoutSecondsOf(a, t0), greaterThan(3 * 3600));
      setWorkoutSeconds(a, 30 * 60, t0);
      expect(workoutSecondsOf(a, t0), 30 * 60);
      setEndedAt(a, t0);
      expect(a.endedAt, last, reason: 'not before the last thing done');
    });

    test('a new start moves all of it, nothing longer or shorter', () {
      final s = fresh();
      final a = run(s, t0, known: true);
      final took = workoutSecondsOf(a, t0);
      final firstSet = a.exercises.first.sets.first.at!;
      moveWorkoutStart(a, t0.subtract(const Duration(hours: 2)));
      expect(realStartOf(a), t0.subtract(const Duration(hours: 2)));
      expect(workoutSecondsOf(a, t0), took);
      expect(a.exercises.first.sets.first.at, firstSet.subtract(const Duration(hours: 2)));
    });
  });
}
