// Typing a value instead of stepping to it: reps, a weight, a length of time, a time of day. Every value with steps
// beside it in the edit drawer, and every time on a past workout, opens one of these on a tap.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../logic/ladder.dart' show lbPerKg;
import 'theme.dart';

/// Type a whole number: reps, or seconds held. Null when cancelled.
Future<int?> enterNumber(BuildContext context, {required String title, required int value, String unit = ''}) async {
  final v = await _enter(context, title: title, fields: [_Field(unit, '$value', digits: 3)]);
  return v == null ? null : int.tryParse(v[0]);
}

/// Type a weight in the user's units ([units] 'kg' or 'lb'). Returns kilograms; null when cancelled.
Future<double?> enterWeight(BuildContext context, {required String title, required double kg, required String units}) async {
  final shown = units == 'lb' ? kg * lbPerKg : kg;
  final v = await _enter(context, title: title, fields: [_Field(units, _trim(shown), digits: 4, decimal: true)]);
  final n = v == null ? null : double.tryParse(v[0].replaceAll(',', '.'));
  if (n == null) return null;
  return units == 'lb' ? n / lbPerKg : n;
}

/// Type a length of time as hours, minutes and seconds; hours only when it is or could be that long ([hours]). Returns
/// seconds; null when cancelled.
Future<int?> enterDuration(BuildContext context, {required String title, required int seconds, bool hours = false}) async {
  final h = hours || seconds >= 3600;
  final v = await _enter(context, title: title, fields: [
    if (h) _Field('h', '${seconds ~/ 3600}', digits: 2),
    _Field('min', h ? _two(seconds % 3600 ~/ 60) : '${seconds ~/ 60}', digits: h ? 2 : 3),
    _Field('sec', _two(seconds % 60), digits: 2),
  ]);
  if (v == null) return null;
  final n = [for (final s in v) int.tryParse(s) ?? 0];
  return h ? n[0] * 3600 + n[1] * 60 + n[2] : n[0] * 60 + n[1];
}

/// Type a time of day, on the day of [at]: the clock's own picker, opened on the keyboard. Null when cancelled.
Future<DateTime?> enterClock(BuildContext context, {required String title, required DateTime at}) async {
  final t = await showTimePicker(
    context: context,
    initialTime: TimeOfDay.fromDateTime(at),
    initialEntryMode: TimePickerEntryMode.input,
    helpText: title,
  );
  return t == null ? null : DateTime(at.year, at.month, at.day, t.hour, t.minute);
}

/// A time of day as the phone writes it, 24 hours or not.
String clockText(BuildContext context, DateTime t) =>
    MaterialLocalizations.of(context).formatTimeOfDay(TimeOfDay.fromDateTime(t), alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context));

/// A length of time: 0:45, 12:30, 1:05:00.
String hms(int seconds) {
  final s = seconds.abs();
  final h = s ~/ 3600, m = s % 3600 ~/ 60, r = s % 60;
  String two(int v) => v.toString().padLeft(2, '0');
  return h > 0 ? '$h:${two(m)}:${two(r)}' : '$m:${two(r)}';
}

String _two(int v) => v.toString().padLeft(2, '0');

String _trim(double v) => v == v.roundToDouble() ? v.round().toString() : v.toStringAsFixed(2).replaceFirst(RegExp(r'0+$'), '');

class _Field {
  const _Field(this.unit, this.text, {this.digits = 3, this.decimal = false});
  final String unit;
  final String text;
  final int digits;
  final bool decimal;
}

Future<List<String>?> _enter(BuildContext context, {required String title, required List<_Field> fields}) =>
    showDialog<List<String>>(context: context, builder: (_) => _EntryDialog(title: title, fields: fields));

class _EntryDialog extends StatefulWidget {
  const _EntryDialog({required this.title, required this.fields});
  final String title;
  final List<_Field> fields;
  @override
  State<_EntryDialog> createState() => _EntryDialogState();
}

class _EntryDialogState extends State<_EntryDialog> {
  late final _c = [for (final f in widget.fields) TextEditingController(text: f.text)];
  late final _focus = [for (final _ in widget.fields) FocusNode()];

  @override
  void initState() {
    super.initState();
    // a field selects all of itself when it gets the focus, so typing replaces the value
    for (var i = 0; i < _focus.length; i++) {
      _focus[i].addListener(() {
        if (_focus[i].hasFocus) _c[i].selection = TextSelection(baseOffset: 0, extentOffset: _c[i].text.length);
      });
    }
  }

  @override
  void dispose() {
    for (final c in _c) { c.dispose(); }
    for (final f in _focus) { f.dispose(); }
    super.dispose();
  }

  void _save() => Navigator.pop(context, [for (final c in _c) c.text.trim()]);

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final du = context.du;
    final n = widget.fields.length;
    return AlertDialog(
      title: Text(widget.title),
      content: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        for (var i = 0; i < n; i++) ...[
          if (i > 0) Padding(padding: const EdgeInsets.fromLTRB(6, 14, 6, 0), child: Text(':', style: t.headlineSmall?.copyWith(color: du.inkTertiary))),
          Expanded(child: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(
              controller: _c[i],
              focusNode: _focus[i],
              autofocus: i == 0,
              textAlign: TextAlign.center,
              style: t.headlineSmall?.copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
              keyboardType: TextInputType.numberWithOptions(decimal: widget.fields[i].decimal),
              inputFormatters: [
                widget.fields[i].decimal ? FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')) : FilteringTextInputFormatter.digitsOnly,
                LengthLimitingTextInputFormatter(widget.fields[i].digits + (widget.fields[i].decimal ? 3 : 0)),
              ],
              textInputAction: i == n - 1 ? TextInputAction.done : TextInputAction.next,
              onSubmitted: (_) => i == n - 1 ? _save() : _focus[i + 1].requestFocus(),
              decoration: const InputDecoration(isDense: true, contentPadding: EdgeInsets.symmetric(horizontal: 8, vertical: 12)),
            ),
            if (widget.fields[i].unit.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 6), child: Text(widget.fields[i].unit, style: t.labelMedium?.copyWith(color: du.inkSecondary))),
          ])),
        ],
      ]),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), style: TextButton.styleFrom(foregroundColor: du.inkSecondary), child: const Text('Cancel')),
        FilledButton(onPressed: _save, child: const Text('Save')),
      ],
    );
  }
}
