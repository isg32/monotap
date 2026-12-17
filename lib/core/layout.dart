import 'dart:ui' show Rect;

import '../bridge/keyboard_api.g.dart';
import 'spec.g.dart';

enum KeyboardPage { letters, symbols, moreSymbols, phoneSymbols, emoji, clipboard }

enum KeyKind {
  char, // commits [output]; shift applies when [isLetter]
  shift,
  delete,
  toLetters,
  toSymbols,
  toMoreSymbols,
  toPhoneSymbols,
  space,
  enter,
}

enum PopupKind { none, more, fullStop, settingsPaste, urlEndings }

class KeyDef {
  const KeyDef({
    required this.kind,
    required this.width,
    this.label = '',
    this.output = '',
    this.icon,
    this.fn = false,
    this.isLetter = false,
    this.fontSize = sizeLetterFont,
    this.popup = PopupKind.none,
    this.more = '',
    this.hint,
    this.sub,
    this.dots = false,
    this.end = false,
    this.semantics,
  });

  final KeyKind kind;

  /// Percent of the row width.
  final double width;
  final String label;

  /// Text typed by a [KeyKind.char] key.
  final String output;
  final String? icon;

  /// Function keys (shift, delete, page switches) sit on the darker colour.
  final bool fn;
  final bool isLetter;
  final double fontSize;
  final PopupKind popup;

  /// Extra characters offered by a long press ([PopupKind.more]).
  final String more;

  /// Corner mark: what a long press types.
  final String? hint;

  /// Small letters beside a phone digit.
  final String? sub;

  /// Three small dots: this key opens a popup.
  final bool dots;

  /// Last key of its row: no divider after it.
  final bool end;
  final String? semantics;
}

class KeyRect {
  const KeyRect(this.def, this.rect, this.row);
  final KeyDef def;
  final Rect rect;
  final int row;
}

class RowGeom {
  const RowGeom(this.top, this.height, this.keys);
  final double top;
  final double height;
  final List<KeyRect> keys;
}

/// Everything the keyboard needs to draw and hit-test one page.
class PageGeom {
  const PageGeom({
    required this.rows,
    required this.fretTops,
    required this.width,
    required this.total,
    required this.rowHeight,
  });
  final List<RowGeom> rows;

  /// Top of each fret band, one above every row.
  final List<double> fretTops;
  final double width;
  final double total;
  final double rowHeight;
}

class LayoutOptions {
  const LayoutOptions({
    required this.field,
    required this.settings,
    required this.landscape,
  });
  final FieldInfo field;
  final Settings settings;
  final bool landscape;

  bool get isPad =>
      field.kind == FieldKind.number ||
      field.kind == FieldKind.phone ||
      field.kind == FieldKind.date ||
      field.kind == FieldKind.time ||
      field.kind == FieldKind.dateTime;

  bool get numberRow =>
      !isPad &&
      (field.kind == FieldKind.password
          ? settings.numberRowPasswords
          : settings.numberRow);

  bool get hasEmoji => !isPad && field.kind != FieldKind.password;
  bool get hasClipboard => field.kind != FieldKind.password;
  bool get previewOn => settings.preview && field.kind != FieldKind.password;
}

String enterLabel(EnterAction a) => switch (a) {
      EnterAction.newline => '',
      EnterAction.go => 'Go',
      EnterAction.search => 'Search',
      EnterAction.send => 'Send',
      EnterAction.next => 'Next',
      EnterAction.done => 'Done',
    };

KeyDef _enter(double w, EnterAction a) {
  final t = enterLabel(a);
  return KeyDef(
    kind: KeyKind.enter,
    width: w,
    label: t,
    icon: t.isEmpty ? 'ret' : null,
    fn: true,
    fontSize: sizeLabelFont,
    end: true,
    semantics: t.isEmpty ? 'Enter' : t,
  );
}

KeyDef _delete(double w) => KeyDef(
    kind: KeyKind.delete,
    width: w,
    icon: 'del',
    fn: true,
    end: true,
    semantics: 'Delete');

KeyDef _space(double w, {bool fn = false, String? icon}) => KeyDef(
    kind: KeyKind.space,
    width: w,
    icon: icon ?? 'space',
    fn: fn,
    semantics: 'Space');

KeyDef _switch(KeyKind k, String label, double w) => KeyDef(
    kind: k,
    width: w,
    label: label,
    fn: true,
    fontSize: sizeLabelFont,
    semantics: label);

KeyDef _chars(String c, double w,
        {bool end = false, bool letter = false, String more = '', String? hint}) =>
    KeyDef(
      kind: KeyKind.char,
      width: w,
      label: c,
      output: c,
      isLetter: letter,
      more: more,
      popup: more.isEmpty ? PopupKind.none : PopupKind.more,
      hint: hint,
      end: end,
    );

List<KeyDef> _line(String s, double w,
    {required bool letters, required bool marks}) {
  final cs = s.runes.map(String.fromCharCode).toList();
  return [
    for (var i = 0; i < cs.length; i++)
      _chars(
        cs[i],
        w,
        end: i == cs.length - 1,
        letter: letters,
        more: letters ? (letterMore[cs[i]] ?? '') : (symbolMore[cs[i]] ?? ''),
        hint: marks && letters ? _hint(letterMore[cs[i]]) : null,
      ),
  ];
}

String? _hint(String? more) {
  if (more == null || more.isEmpty) return null;
  return String.fromCharCode(more.runes.first);
}

/// The bottom row of the letters and symbols pages.
List<KeyDef> _bottomRow(LayoutOptions o, KeyboardPage page) {
  final f = o.field.kind;
  final sw = switch (page) {
    KeyboardPage.letters => _switch(KeyKind.toSymbols, '?123', widthSymbolsKey),
    _ => _switch(KeyKind.toLetters, 'ABC', widthSymbolsKey),
  };
  final enter = _enter(widthEnter, o.field.enter);
  KeyDef comma;
  if (page == KeyboardPage.moreSymbols) {
    comma = _chars('<', widthComma, more: symbolMore['<'] ?? '');
  } else {
    final c = page == KeyboardPage.letters && f == FieldKind.email
        ? '@'
        : page == KeyboardPage.letters && f == FieldKind.url
            ? '/'
            : ',';
    comma = KeyDef(
      kind: KeyKind.char,
      width: widthComma,
      label: c,
      output: c,
      popup: PopupKind.settingsPaste,
      dots: true,
      semantics: c == ',' ? 'Comma' : c,
    );
  }
  final period = page == KeyboardPage.moreSymbols
      ? _chars('>', widthFullStop, more: symbolMore['>'] ?? '')
      : const KeyDef(
          kind: KeyKind.char,
          width: widthFullStop,
          label: '.',
          output: '.',
          popup: PopupKind.fullStop,
          dots: true,
          semantics: 'Full stop',
        );
  final dotCom = page == KeyboardPage.letters &&
      (f == FieldKind.email || f == FieldKind.url);
  if (dotCom) {
    return [
      sw,
      comma,
      const KeyDef(
        kind: KeyKind.char,
        width: widthEmailDotCom,
        label: '.com',
        output: '.com',
        fontSize: 15,
        popup: PopupKind.urlEndings,
        dots: true,
      ),
      _space(widthEmailSpace),
      period,
      enter,
    ];
  }
  return [sw, comma, _space(widthSpace), period, enter];
}

/// Rows of keys for a page. Emoji and clipboard pages have only a bottom row.
List<List<KeyDef>> buildRows(LayoutOptions o, KeyboardPage page) {
  if (page == KeyboardPage.emoji || page == KeyboardPage.clipboard) {
    return [
      [
        _switch(KeyKind.toLetters, 'ABC', widthShift),
        _space(70),
        _delete(widthDelete),
      ],
    ];
  }
  if (o.isPad) return _padRows(o, page);
  final marks = o.settings.cornerMarks && !o.numberRow;
  switch (page) {
    case KeyboardPage.letters:
      return [
        if (o.numberRow)
          _line(rowsSymbols[0], widthLetter, letters: false, marks: false),
        _line(rowsLetters[0], widthLetter, letters: true, marks: marks),
        _line(rowsLetters[1], widthSecondRowLetter, letters: true, marks: marks),
        [
          const KeyDef(
              kind: KeyKind.shift,
              width: widthShift,
              icon: 'shift',
              fn: true,
              semantics: 'Shift'),
          ..._line(rowsLetters[2], widthLetter, letters: true, marks: marks),
          _delete(widthDelete),
        ],
        _bottomRow(o, page),
      ];
    case KeyboardPage.symbols:
      return [
        _line(rowsSymbols[0], widthLetter, letters: false, marks: false),
        _line(rowsSymbols[1], widthLetter, letters: false, marks: false),
        [
          _switch(KeyKind.toMoreSymbols, '=\\<', widthSymbolsKey),
          ..._line(rowsSymbols[2], widthLetter, letters: false, marks: false),
          _delete(widthDelete),
        ],
        _bottomRow(o, page),
      ];
    default:
      return [
        _line(rowsMoreSymbols[0], widthLetter, letters: false, marks: false),
        _line(rowsMoreSymbols[1], widthLetter, letters: false, marks: false),
        [
          _switch(KeyKind.toSymbols, '?123', widthSymbolsKey),
          ..._line(rowsMoreSymbols[2], widthLetter, letters: false, marks: false),
          _delete(widthDelete),
        ],
        _bottomRow(o, page),
      ];
  }
}

const _padW = 26.7;
const _padEnd = 19.9;

KeyDef _pad(String c, {String? sub, String more = '', bool fn = false, double w = _padW, String? label}) =>
    KeyDef(
      kind: KeyKind.char,
      width: w,
      label: label ?? c,
      output: c,
      sub: sub,
      more: more,
      popup: more.isEmpty ? PopupKind.none : PopupKind.more,
      fn: fn,
    );

List<List<KeyDef>> _padRows(LayoutOptions o, KeyboardPage page) {
  final f = o.field.kind;
  final enter = _enter(_padEnd, o.field.enter);
  KeyDef end(KeyDef k) => KeyDef(
      kind: k.kind,
      width: k.width,
      label: k.label,
      output: k.output,
      icon: k.icon,
      fn: k.fn,
      fontSize: k.fontSize,
      more: k.more,
      popup: k.popup,
      sub: k.sub,
      end: true,
      semantics: k.semantics);
  if (f == FieldKind.phone) {
    if (page == KeyboardPage.phoneSymbols) {
      return [
        [
          _pad('('),
          _pad('/'),
          _pad(')'),
          end(_pad('-', more: '+', fn: true, w: _padEnd)),
        ],
        [
          _pad('N'),
          _pad(',', label: 'Pause'),
          _pad(';', label: 'Wait'),
          end(_pad('.', fn: true, w: _padEnd)),
        ],
        [_pad('*'), _pad('#'), _pad('+'), _delete(_padEnd)],
        [
          _switch(KeyKind.toLetters, '123', _padW),
          _pad(','),
          _space(_padW),
          enter,
        ],
      ];
    }
    String? s(String d) => phoneLetters[d];
    return [
      [
        _pad('1'),
        _pad('2', sub: s('2')),
        _pad('3', sub: s('3')),
        end(_pad('-', more: '+', fn: true, w: _padEnd)),
      ],
      [
        _pad('4', sub: s('4')),
        _pad('5', sub: s('5')),
        _pad('6', sub: s('6')),
        end(_pad('.', fn: true, w: _padEnd)),
      ],
      [
        _pad('7', sub: s('7')),
        _pad('8', sub: s('8')),
        _pad('9', sub: s('9')),
        _delete(_padEnd),
      ],
      [
        KeyDef(
            kind: KeyKind.toPhoneSymbols,
            width: _padW,
            label: '* # (',
            fn: true,
            fontSize: sizeLabelFont,
            semantics: 'Phone symbols'),
        _pad('0', sub: '+', more: '+'),
        _space(_padW),
        enter,
      ],
    ];
  }
  // Number, date, time.
  final left = switch (f) {
    FieldKind.date || FieldKind.dateTime => '/',
    FieldKind.time => ':',
    _ => ',',
  };
  final right = f == FieldKind.dateTime ? ':' : '.';
  return [
    [
      _pad('1'),
      _pad('2'),
      _pad('3'),
      end(_pad('-', more: '+', fn: true, w: _padEnd)),
    ],
    [
      _pad('4'),
      _pad('5'),
      _pad('6'),
      end(_space(_padEnd, fn: true)),
    ],
    [_pad('7'), _pad('8'), _pad('9'), _delete(_padEnd)],
    [_pad(left), _pad('0'), _pad(right), enter],
  ];
}

/// Total height of the keyboard for the given options (letters-sized pages).
double totalHeight(LayoutOptions o, {int? rowCount}) {
  final n = rowCount ?? buildRows(o, KeyboardPage.letters).length;
  final scale = o.settings.heightPercent / 100.0;
  if (o.landscape) {
    // 224 dp in all at 100%.
    return 224.0 * scale;
  }
  final h = (n == 5 ? sizeRowWithNumberRow : sizeRow) * scale;
  return sizeStrip + n * sizeFret + n * h;
}

PageGeom layoutPage(
  LayoutOptions o,
  KeyboardPage page,
  double width, {
  required int baseRowCount,
}) {
  final total = totalHeight(o, rowCount: baseRowCount);
  final rowH = (total - sizeStrip - baseRowCount * sizeFret) / baseRowCount;
  final rows = buildRows(o, page);
  final geoms = <RowGeom>[];
  final frets = <double>[];
  if (page == KeyboardPage.emoji || page == KeyboardPage.clipboard) {
    // strip, fret, content, fret, bottom row.
    frets.add(sizeStrip);
    final bottomTop = total - rowH;
    frets.add(bottomTop - sizeFret);
    geoms.add(RowGeom(bottomTop, rowH, _place(rows[0], width, bottomTop, rowH, 0)));
  } else {
    var y = sizeStrip;
    for (var i = 0; i < rows.length; i++) {
      frets.add(y);
      y += sizeFret;
      geoms.add(RowGeom(y, rowH, _place(rows[i], width, y, rowH, i)));
      y += rowH;
    }
  }
  return PageGeom(
    rows: geoms,
    fretTops: frets,
    width: width,
    total: total,
    rowHeight: rowH,
  );
}

List<KeyRect> _place(List<KeyDef> keys, double width, double top, double h, int row) {
  final sum = keys.fold<double>(0, (a, k) => a + k.width);
  var x = 0.0;
  final out = <KeyRect>[];
  for (var i = 0; i < keys.length; i++) {
    final w = i == keys.length - 1 ? width - x : width * keys[i].width / sum;
    out.add(KeyRect(keys[i], Rect.fromLTWH(x, top, w, h), row));
    x += w;
  }
  return out;
}
