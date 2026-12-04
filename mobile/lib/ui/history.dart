// Past workouts: every finished workout to look back on, and to fix when something went wrong (a workout left running,
// a set logged wrong). The latest one counts again with each fix, so next time follows it; an older one is fixed as a
// record, and what is read from history (ranks, strain, progress) follows. The table of what was done is the one the
// check after a workout shows, with the same edit drawer behind it.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../data/model.dart';
import '../data/store.dart';
import '../integrations.dart';
import '../logic/after.dart';
import '../logic/calendar.dart';
import '../logic/heart.dart';
import '../logic/ladder.dart';
import '../logic/score.dart';
import '../logic/workout.dart';
import 'app.dart';
import 'edit_drawer.dart';
import 'entry.dart';
import 'heart_chart.dart';
import 'theme.dart';
import 'widgets.dart';

const _months = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'];
const _days = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];

/// "Tuesday 2 December", with the year when it is not this one.
String longDate(DateTime d, DateTime now) => '${_days[d.weekday - 1]} ${d.day} ${_months[d.month - 1]}${d.year == now.year ? '' : ' ${d.year}'}';

/// "Tue 2 Dec".
String shortDate(DateTime d) => '${_days[d.weekday - 1].substring(0, 3)} ${d.day} ${_months[d.month - 1].substring(0, 3)}';

/// With auto-track on, a workout that started is written to the calendar from start to end, again after a fix to its
/// times. Never one that did not start.
Future<void> trackWorkout(Store store, Session session) async {
  final s = store.state;
  final st = s.settings;
  if (!st.calendar || !st.autoTrack || session.startedAt == null || session.endedAt == null) return;
  final text = workoutEventText(s, session, (e) => e.rungLabel);
  final id = await CalendarBridge.writeEvent(calendarId: st.calendarId, eventId: session.calendarEventId, begin: realStartOf(session)!, end: session.endedAt!, title: text.title, description: text.description);
  if (id != null && id != session.calendarEventId) store.update((_) => session.calendarEventId = id);
}

/// One line on a workout for a list: the day, the time it began, how long, how many sets.
String workoutLine(BuildContext context, Session x, DateTime now) {
  final start = realStartOf(x);
  final sets = x.exercises.fold(0, (a, e) => a + e.attempted.length);
  final mins = (workoutSecondsOf(x, now) / 60).round();
  return [
    if (start != null) '${shortDate(start)} · ${clockText(context, start)}' else if (x.endedAt != null) shortDate(x.endedAt!),
    if (x.startedAt != null) '$mins min',
    if (x.type == 'lift') '$sets ${sets == 1 ? 'set' : 'sets'}',
  ].join(' · ');
}

IconData workoutIcon(Session x) => x.type == 'lift' ? LucideIcons.dumbbell : moveIcon(x.kind);

// ---- what was done, as a table ----

/// An exercise's name in a workout: a bodyweight one by the version done.
String exerciseTitle(AppState s, Session x, int i) {
  final e = x.exercises[i];
  final ex = e.exercise;
  if (ex.ladder == null) return ex.name;
  final rungs = {for (final l in e.attempted) l.rung ?? e.rung};
  return rungs.length == 1 ? rungLabel(s, ex, ensureState(s, ex), rungs.first, e.range, s.location(x.locationId)?.equipment ?? const []) : e.rungLabel;
}

/// What was done, in the workout's order, with no words around it. A timed part (warm-up, cardio, stretching) is a line
/// with its time; an exercise is a table, a line a set. A tap opens the edit drawer, on the set when a set was tapped.
/// The ones never started are one small line at the end.
List<Widget> workoutTable(BuildContext context, Session x, WorkoutRead w) {
  final t = Theme.of(context).textTheme;
  final du = context.du;
  final store = context.store;
  final s = store.state;
  final now = store.now;
  final eq = s.location(x.locationId)?.equipment ?? const <String>[];
  final notStarted = [for (final e in x.exercises) if (e.attempted.isEmpty) e.exercise.name];
  String time(int? v) => v == null ? '' : hms(v);
  String level(SessionExercise e, SetLog l) {
    final ex = e.exercise;
    return ex.loaded ? fmtLoad(s, ex, l.kg ?? e.loadKg ?? 0, equipment: eq) : rungLabel(s, ex, ensureState(s, ex), l.rung ?? e.rung, e.range, eq);
  }
  String title(int i) => exerciseTitle(s, x, i);
  Widget cell(String text, {int flex = 1, TextAlign align = TextAlign.left, TextStyle? style}) =>
      Expanded(flex: flex, child: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: align, style: style ?? t.bodyMedium));
  final quiet = t.bodyMedium?.copyWith(color: du.inkSecondary);
  // each set's peak heart rate, when a watch was worn
  final heart = heartSummary(x, now: now);

  // a timed part: its name and how long it took
  Widget timed(WorkoutItem it, String name, IconData icon) => Padding(padding: const EdgeInsets.only(bottom: 10), child: Panel(padding: EdgeInsets.zero, child: InkWell(
    borderRadius: BorderRadius.circular(cardRadius),
    onTap: () => showItemEdit(context, x, it, name),
    child: Padding(padding: const EdgeInsets.fromLTRB(14, 14, 14, 14), child: Row(children: [
      Icon(icon, size: 18, color: du.inkSecondary),
      const SizedBox(width: 10),
      Expanded(child: Text(name, style: t.titleMedium)),
      Text(time(itemSecondsOf(x, it, now)), style: t.titleMedium?.copyWith(fontFeatures: const [FontFeature.tabularFigures()])),
      const SizedBox(width: 4),
      Icon(LucideIcons.chevronRight, size: 16, color: du.inkTertiary),
    ])),
  )));

  // an exercise: a line a set
  Widget table(int i) {
    final e = x.exercises[i];
    final ex = e.exercise;
    final sets = [for (var k = 0; k < e.sets.length; k++) if (e.sets[k].attempted) k];
    final showLevel = ex.loaded || {for (final k in sets) e.sets[k].rung ?? e.rung}.length > 1;
    return Padding(padding: const EdgeInsets.only(bottom: 10), child: Panel(padding: const EdgeInsets.fromLTRB(14, 10, 14, 8), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      InkWell(onTap: () => showExerciseEdit(context, x, i), borderRadius: BorderRadius.circular(10), child: Padding(padding: const EdgeInsets.symmetric(vertical: 4), child: Row(children: [
        Expanded(child: Text(title(i), style: t.titleMedium)),
        Icon(LucideIcons.chevronRight, size: 16, color: du.inkTertiary),
      ]))),
      const SizedBox(height: 6),
      Row(children: [
        cell('Set', style: t.labelSmall),
        cell(ex.repLabel == 'seconds' ? 'Secs' : 'Reps', align: TextAlign.right, style: t.labelSmall),
        if (showLevel) cell(ex.loaded ? 'Weight' : 'Version', flex: 3, align: TextAlign.right, style: t.labelSmall),
        cell('Took', flex: 2, align: TextAlign.right, style: t.labelSmall),
        cell('Rest', flex: 2, align: TextAlign.right, style: t.labelSmall),
        if (heart != null) cell('Peak', flex: 2, align: TextAlign.right, style: t.labelSmall),
      ]),
      for (final k in sets) InkWell(onTap: () => showExerciseEdit(context, x, i, focus: k), child: Padding(padding: const EdgeInsets.symmetric(vertical: 7), child: Row(children: [
        cell('${k + 1}', style: quiet),
        cell('${e.sets[k].reps}', align: TextAlign.right, style: t.titleMedium),
        if (showLevel) cell(level(e, e.sets[k]), flex: 3, align: TextAlign.right),
        cell(time(setSecondsOf(x, (ex: i, set: k))), flex: 2, align: TextAlign.right, style: quiet),
        cell(time(restAfterOf(x, (ex: i, set: k))), flex: 2, align: TextAlign.right, style: quiet),
        if (heart != null) cell('${setPeak(x, (ex: i, set: k), points: heart.points) ?? '–'}', flex: 2, align: TextAlign.right, style: quiet),
      ]))),
    ])));
  }

  return [
    for (final it in workoutItems(x))
      if (!it.lifting) ...[
        if (x.itemStarts[it.key] != null && (itemSecondsOf(x, it, now) ?? 0) >= 30) timed(it, switch (it.kind) { ItemKind.warmup => 'Warm-up', ItemKind.cardio => 'Cardio', _ => 'Stretching' },
            switch (it.kind) { ItemKind.warmup => LucideIcons.flame, ItemKind.cardio => LucideIcons.heartPulse, _ => LucideIcons.stretchHorizontal }),
      ] else
        for (final i in it.exercises) if (x.exercises[i].attempted.isNotEmpty) table(i),
    if (notStarted.isNotEmpty) Padding(padding: const EdgeInsets.fromLTRB(4, 0, 4, 0), child: Text('Not started: ${notStarted.join(', ')}', style: t.bodySmall)),
  ];
}

// ---- every workout ----

/// Every finished workout, newest first, by month. A tap opens it.
class WorkoutsScreen extends StatelessWidget {
  const WorkoutsScreen({super.key});
  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final s = store.state;
    final now = store.now;
    final list = s.sessions.reversed.toList();
    final rows = <Widget>[];
    String? month;
    var group = <Widget>[];
    void close() {
      if (group.isEmpty) return;
      rows.add(Panel(padding: EdgeInsets.zero, clip: true, child: Column(children: group)));
      rows.add(const SizedBox(height: 20));
      group = [];
    }
    for (final x in list) {
      final d = realStartOf(x) ?? x.endedAt;
      final m = d == null ? 'Undated' : '${_months[d.month - 1]}${d.year == now.year ? '' : ' ${d.year}'}';
      if (m != month) {
        close();
        month = m;
        rows.add(SectionHeader(m));
      }
      if (group.isNotEmpty) group.add(const Divider(height: 1));
      group.add(Row1(
        icon: workoutIcon(x),
        title: Text(x.name, overflow: TextOverflow.ellipsis),
        subtitle: workoutLine(context, x, now),
        onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => PastWorkoutScreen(x))),
      ));
    }
    close();
    return Scaffold(
      appBar: AppBar(title: const Text('Past workouts')),
      body: list.isEmpty
          ? const Padding(padding: EdgeInsets.all(16), child: QuietLine('Your workouts show here once you finish one.', icon: LucideIcons.history))
          : ListView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 24), children: rows),
    );
  }
}

// ---- one workout ----

/// One finished workout: when it was and how long it took, then what was done. Every time and every set changes on a
/// tap, typed or stepped.
class PastWorkoutScreen extends StatefulWidget {
  const PastWorkoutScreen(this.session, {super.key});
  final Session session;
  @override
  State<PastWorkoutScreen> createState() => _PastWorkoutScreenState();
}

class _PastWorkoutScreenState extends State<PastWorkoutScreen> {
  late Store _store;
  late final DateTime? _start = widget.session.startedAt, _end = widget.session.endedAt;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _store = context.store;
  }

  @override
  void dispose() {
    // the times moved: the calendar's event moves with them
    final x = widget.session;
    if (_store.state.sessions.contains(x) && (x.startedAt != _start || x.endedAt != _end)) trackWorkout(_store, x);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final store = context.store;
    final s = store.state;
    final now = store.now;
    final x = widget.session;
    if (!s.sessions.contains(x)) return const Scaffold(); // deleted, on its way out
    final lift = x.type == 'lift';
    final start = realStartOf(x), end = x.endedAt;
    final latest = recountable(s, x);
    final sets = x.exercises.fold(0, (a, e) => a + e.attempted.length);
    final done = x.exercises.where((e) => e.attempted.isNotEmpty).length;
    final heart = heartSummary(x, now: now);
    void edit(void Function() change) => editSession(store, x, change);

    Widget timeRow(String label, String value, IconData icon, VoidCallback? onTap) => Row1(
          icon: icon,
          title: Text(label),
          trailing: Text(value, style: t.titleMedium?.copyWith(fontFeatures: const [FontFeature.tabularFigures()])),
          onTap: onTap,
        );

    return Scaffold(
      appBar: AppBar(actions: [
        IconButton(tooltip: 'Delete workout', icon: const Icon(LucideIcons.trash2), onPressed: () => _delete(context, latest)),
      ]),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 32), children: [
        Text(start != null ? longDate(start, now) : end != null ? longDate(end, now) : 'Undated', style: t.headlineSmall),
        const SizedBox(height: 2),
        Text(x.name, style: t.titleMedium?.copyWith(color: context.du.inkSecondary)),
        const SizedBox(height: 8),
        Facts([
          if (lift) Fact('$done ${done == 1 ? 'exercise' : 'exercises'}', icon: LucideIcons.dumbbell),
          if (lift) Fact('$sets ${sets == 1 ? 'set' : 'sets'}', icon: LucideIcons.repeat),
          Fact(energyLabel[x.energy]!.toLowerCase(), icon: energyIcon(x.energy)),
          if (heart != null) Fact(heartLine(heart), icon: LucideIcons.heartPulse),
        ]),
        if (x.note.isNotEmpty) ...[const SizedBox(height: 12), QuietLine(x.note, icon: LucideIcons.messageCircle)],
        const SizedBox(height: 24),
        const SectionHeader('Time', icon: LucideIcons.clock),
        Panel(padding: EdgeInsets.zero, clip: true, child: Column(children: [
          timeRow('Started', start == null ? '–' : clockText(context, start), LucideIcons.play, start == null ? null : () async {
            final v = await enterClock(context, title: 'Started at', at: start);
            if (v != null) edit(() => moveWorkoutStart(x, v));
          }),
          const Divider(height: 1),
          timeRow('Ended', end == null ? '–' : clockText(context, end), LucideIcons.flag, end == null || start == null ? null : () async {
            var v = await enterClock(context, title: 'Ended at', at: end);
            if (v == null) return;
            // a time before the start is the day after: a workout left running past midnight
            if (v.isBefore(start)) v = v.add(const Duration(days: 1));
            edit(() => setEndedAt(x, v!));
          }),
          const Divider(height: 1),
          timeRow('Took', hms(workoutSecondsOf(x, now)), LucideIcons.timer, end == null || start == null ? null : () async {
            final v = await enterDuration(context, title: 'The workout took', seconds: workoutSecondsOf(x, now), hours: true);
            if (v != null) edit(() => setWorkoutSeconds(x, v, now));
          }),
          if (x.cardioDone != null) ...[
            const Divider(height: 1),
            timeRow('Cardio logged', '${x.cardioDone} min', LucideIcons.heartPulse, () async {
              final v = await enterNumber(context, title: 'Cardio logged', value: x.cardioDone!, unit: 'min');
              if (v != null) edit(() => x.cardioDone = v);
            }),
          ],
        ])),
        const SizedBox(height: 10),
        QuietLine(latest
            ? 'Your latest workout. Tap anything to fix it: next time follows what you change here.'
            : 'Tap anything to fix it. Levels stay where they are; ranks and history follow the fix.',
            icon: LucideIcons.pencil),
        if (lift && x.exercises.any((e) => e.attempted.isNotEmpty)) ...[
          const SizedBox(height: 24),
          const SectionHeader('What you did', icon: LucideIcons.listChecks),
          ...workoutTable(context, x, readWorkout(s, x, now)),
        ],
        if (heart != null) ...[
          const SizedBox(height: 14),
          HeartPanel(session: x, summary: heart),
        ],
      ]),
    );
  }

  Future<void> _delete(BuildContext context, bool latest) async {
    final ok = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
      title: const Text('Delete this workout?'),
      content: Text(latest
          ? 'It leaves your history, and the levels it changed go back to where they were before it.'
          : 'It leaves your history, ranks and strain. Levels stay where they are.'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), style: TextButton.styleFrom(foregroundColor: ctx.du.inkSecondary), child: const Text('Keep')),
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Delete')),
      ],
    ));
    if (ok != true || !context.mounted) return;
    HapticFeedback.mediumImpact();
    final store = context.store;
    Navigator.pop(context);
    store.update((s) => deleteSession(s, widget.session));
  }
}
