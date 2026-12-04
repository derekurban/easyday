// The edit drawer: one exercise of a workout, every set laid out to change, from the check after a workout or from a
// past workout. Each set has its reps, its weight or version, how long it took and the rest after it, each on a stepper
// whose value can also be tapped and typed. Every change counts at once: on the latest finished workout it is counted
// again, so next time follows the fix (after.dart, recountLast).
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../data/model.dart';
import '../data/store.dart';
import '../logic/after.dart';
import '../logic/ladder.dart';
import '../logic/score.dart';
import '../logic/workout.dart';
import 'app.dart';
import 'entry.dart';
import 'theme.dart';

/// Change workout [x]: on the latest finished one, finishing it is counted again with the change.
void editSession(Store store, Session x, void Function() change) => store.update((s) {
      change();
      if (recountable(s, x)) recountLast(s);
    });

/// Open the drawer on a timed part of [x] (warm-up, cardio, stretching): how long it took, on one stepper.
Future<void> showItemEdit(BuildContext context, Session x, WorkoutItem it, String name) => showSheet<void>(context, Builder(builder: (context) {
      final store = context.store;
      final secs = itemSecondsOf(x, it, store.now) ?? 0;
      void set(int v) => editSession(store, x, () => setItemSeconds(x, it, max(0, v), store.now));
      return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const SizedBox(height: 4),
        SheetHeader(name, subtitle: 'How long it took. Tap the time to type it. What came after moves with it.', icon: LucideIcons.pencil),
        Padding(padding: const EdgeInsets.symmetric(horizontal: 20), child: _Stepper(label: 'Took', value: hms(secs),
            onStep: (d) => set(secs + 30 * d),
            onEdit: () async {
              final v = await enterDuration(context, title: '$name took', seconds: secs);
              if (v != null) set(v);
            })),
        Padding(padding: EdgeInsets.fromLTRB(20, 16, 20, 16 + MediaQuery.of(context).padding.bottom), child: SizedBox(height: 56, child: FilledButton(
            onPressed: () => Navigator.pop(context), child: const Text('Done')))),
      ]);
    }));

/// Open the drawer on exercise [i] of [x], with set [focus] marked when the user tapped one.
Future<void> showExerciseEdit(BuildContext context, Session x, int i, {int? focus}) =>
    showSheet<void>(context, _EditDrawer(session: x, index: i, focus: focus));

class _EditDrawer extends StatefulWidget {
  const _EditDrawer({required this.session, required this.index, this.focus});
  final Session session;
  final int index;
  final int? focus;
  @override
  State<_EditDrawer> createState() => _EditDrawerState();
}

class _EditDrawerState extends State<_EditDrawer> {
  final _focusKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    // opened on a set: bring it into view
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final c = _focusKey.currentContext;
      if (c != null) Scrollable.ensureVisible(c, duration: const Duration(milliseconds: 250), alignment: 0.1);
    });
  }

  @override
  Widget build(BuildContext context) {
    final session = widget.session, index = widget.index, focus = widget.focus;
    final t = Theme.of(context).textTheme;
    final du = context.du;
    final store = context.store; // depends on the store: every change redraws the drawer
    final s = store.state;
    final x = session;
    final e = x.exercises[index];
    final ex = e.exercise;
    final done = [for (var k = 0; k < e.sets.length; k++) if (e.sets[k].attempted) k];
    final choices = levelChoices(s, x, index);
    final eq = s.location(x.locationId)?.equipment ?? const <String>[];
    final unit = ex.repLabel == 'seconds' ? 'Seconds' : 'Reps';
    void edit(void Function() change) => editSession(store, x, change);

    int levelAt(SetLog l) {
      if (!ex.loaded) return max(0, choices.indexWhere((c) => c.rung == (l.rung ?? e.rung)));
      // a typed weight can sit between the plate steps: the nearest one
      final kg = l.kg ?? e.loadKg ?? 0;
      var best = 0;
      for (var i = 0; i < choices.length; i++) {
        if (((choices[i].kg ?? 0) - kg).abs() <((choices[best].kg ?? 0) - kg).abs()) best = i;
      }
      return best;
    }

    Widget setCard(int k) {
      final ref = (ex: index, set: k);
      final l = e.sets[k];
      final at = levelAt(l);
      final took = setSecondsOf(x, ref), rest = restAfterOf(x, ref);
      final kg = l.kg ?? e.loadKg ?? 0;
      // the weight as written everywhere, which may sit between the wheel's plate steps once typed
      final level = ex.loaded ? fmtLoad(s, ex, kg, equipment: eq) : choices.isEmpty ? rungLabel(s, ex, ensureState(s, ex), l.rung ?? e.rung, e.range, eq) : choices[at].label;
      return Container(
        key: k == focus ? _focusKey : null,
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
        decoration: BoxDecoration(
          color: du.surface,
          borderRadius: BorderRadius.circular(cardRadius),
          border: Border.all(color: k == focus ? du.accentStrong : du.line, width: k == focus ? 1.5 : 0.6),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('Set ${k + 1}', style: t.titleMedium),
          const SizedBox(height: 10),
          Row(children: [
            Expanded(child: _Stepper(label: unit, value: '${l.reps}',
                onStep: (d) => edit(() => fixSet(x, ref, max(0, l.reps! + d))),
                onEdit: () async {
                  final v = await enterNumber(context, title: 'Set ${k + 1}, ${unit.toLowerCase()}', value: l.reps!, unit: unit.toLowerCase());
                  if (v != null) edit(() => fixSet(x, ref, v));
                })),
            const SizedBox(width: 10),
            Expanded(flex: ex.loaded ? 1 : 2, child: _Stepper(label: ex.loaded ? 'Weight' : 'Version', value: level,
                onStep: choices.length < 2 ? null : (d) {
                  final c = choices[(at + d).clamp(0, choices.length - 1)];
                  edit(() => fixSetLevel(s, x, ref, kg: c.kg, rung: c.rung));
                },
                onEdit: ex.loaded
                    ? () async {
                        final v = await enterWeight(context, title: 'Set ${k + 1}, weight', kg: kg, units: s.units);
                        if (v != null) edit(() => fixSetLevel(s, x, ref, kg: max(0, v)));
                      }
                    : choices.length < 2 ? null : () async {
                        final c = await _pickVersion(context, choices, at);
                        if (c != null) edit(() => fixSetLevel(s, x, ref, rung: c.rung));
                      })),
          ]),
          if (took != null || rest != null) ...[
            const SizedBox(height: 10),
            Row(children: [
              Expanded(child: took == null ? const SizedBox() : _Stepper(label: 'Set took', value: hms(took),
                  onStep: (d) => edit(() => setSetSeconds(x, ref, max(5, took + 5 * d))),
                  onEdit: () async {
                    final v = await enterDuration(context, title: 'Set ${k + 1} took', seconds: took);
                    if (v != null) edit(() => setSetSeconds(x, ref, max(1, v)));
                  })),
              const SizedBox(width: 10),
              Expanded(child: rest == null ? const SizedBox() : _Stepper(label: 'Rest after', value: hms(rest),
                  onStep: (d) => edit(() => setRestAfter(x, ref, max(0, rest + 15 * d))),
                  onEdit: () async {
                    final v = await enterDuration(context, title: 'Rest after set ${k + 1}', seconds: rest);
                    if (v != null) edit(() => setRestAfter(x, ref, v));
                  })),
            ]),
          ],
        ]),
      );
    }

    final height = MediaQuery.of(context).size.height * 0.85;
    return ConstrainedBox(constraints: BoxConstraints(maxHeight: height), child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const SizedBox(height: 4),
      SheetHeader(ex.ladder != null ? e.rungLabel : ex.name, subtitle: 'What you did. Tap a value to type it. Changes count as you make them.', icon: LucideIcons.pencil),
      Flexible(child: ListView(shrinkWrap: true, padding: const EdgeInsets.fromLTRB(20, 0, 20, 8), children: [
        for (final k in done) setCard(k),
      ])),
      Padding(padding: EdgeInsets.fromLTRB(20, 4, 20, 16 + MediaQuery.of(context).padding.bottom), child: SizedBox(height: 56, child: FilledButton(
          onPressed: () => Navigator.pop(context), child: const Text('Done')))),
    ]));
  }
}

/// The versions of a bodyweight exercise, as a list to pick from: the one done ticked.
Future<LevelChoice?> _pickVersion(BuildContext context, List<LevelChoice> choices, int at) => showSheet<LevelChoice>(context, Builder(builder: (context) {
      final du = context.du;
      return ConstrainedBox(constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.7), child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const SheetHeader('Version', icon: LucideIcons.layers),
        Flexible(child: ListView(shrinkWrap: true, padding: const EdgeInsets.only(bottom: 16), children: [
          for (var i = 0; i < choices.length; i++)
            ListTile(
              title: Text(choices[i].label),
              trailing: i == at ? Icon(LucideIcons.check, color: du.ink) : null,
              onTap: () => Navigator.pop(context, choices[i]),
            ),
        ])),
      ]));
    }));

/// A labelled value with a step down and a step up on either side. A tap on the value types it ([onEdit]). No steps
/// when [onStep] is null.
class _Stepper extends StatelessWidget {
  const _Stepper({required this.label, required this.value, this.onStep, this.onEdit});
  final String label;
  final String value;
  final ValueChanged<int>? onStep;
  final VoidCallback? onEdit;
  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final du = context.du;
    Widget step(IconData icon, int d) => IconButton(
          visualDensity: VisualDensity.compact,
          onPressed: onStep == null ? null : () { HapticFeedback.selectionClick(); onStep!(d); },
          icon: Icon(icon, size: 18),
        );
    final text = Text(value, maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center,
        style: t.titleMedium?.copyWith(fontFeatures: const [FontFeature.tabularFigures()],
            // dotted, like everything else that changes on a tap
            decoration: onEdit == null ? null : TextDecoration.underline, decorationStyle: TextDecorationStyle.dotted,
            decorationColor: du.inkTertiary, decorationThickness: 2));
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(label, style: t.labelSmall),
      const SizedBox(height: 4),
      Container(
        decoration: BoxDecoration(color: du.sunk, borderRadius: BorderRadius.circular(12)),
        child: Row(children: [
          step(LucideIcons.minus, -1),
          Expanded(child: onEdit == null ? text : Semantics(button: true, label: 'Type $label', child: InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: () { HapticFeedback.selectionClick(); onEdit!(); },
            child: Padding(padding: const EdgeInsets.symmetric(vertical: 10), child: text),
          ))),
          step(LucideIcons.plus, 1),
        ]),
      ),
    ]);
  }
}
