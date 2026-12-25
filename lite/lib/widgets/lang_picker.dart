import 'package:material_ui/material_ui.dart';

import '../i18n.dart';
import '../langs.dart';
import '../native.dart';
import '../packs.dart';

/// The app's packs that can transcribe [code], in the order they are
/// offered.
List<Pack> packsFor(String code) => [
      for (final p in [packVi, packDolphin, packQwen])
        if (p.languages.contains(code)) p,
    ];

/// One line saying what can transcribe [code]: the phone itself when [os]
/// shows it has the language, then the packs, naming it plainly when only
/// one pack covers the language.
String coverageLine(String code, {OsSpeech? os}) {
  final packs = packsFor(code);
  final parts = <String>[
    if (os != null && os.has(langOf(code).locale)) t('lang.phone_has'),
    if (packs.length == 1)
      t('lang.only_pack', {'pack': t('pack.${packs.first.id}.title')})
    else if (packs.isNotEmpty)
      t('lang.packs', {
        'packs': packs.map((p) => t('pack.${p.id}.title')).join(', '),
      }),
  ];
  return parts.join(' · ');
}

/// A searchable list of the meeting languages. [top] (for example the
/// user's favourites) is shown first. Returns the chosen code, or null.
Future<String?> pickMeetingLanguage(
  BuildContext context, {
  String? selected,
  List<String> top = const [],
  OsSpeech? os,
  String? header,
  String? headerHint,
}) =>
    showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (c) => SafeArea(
        child: DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.75,
          builder: (_, scroll) => _LangList(
            scroll: scroll,
            selected: selected,
            top: top,
            os: os,
            header: header,
            headerHint: headerHint,
            onPick: (code) => Navigator.pop(c, code),
          ),
        ),
      ),
    );

class _LangList extends StatefulWidget {
  const _LangList({
    required this.scroll,
    required this.onPick,
    this.selected,
    this.top = const [],
    this.os,
    this.header,
    this.headerHint,
  });
  final ScrollController scroll;
  final ValueChanged<String> onPick;
  final String? selected;
  final List<String> top;
  final OsSpeech? os;
  final String? header;
  final String? headerHint;

  @override
  State<_LangList> createState() => _LangListState();
}

class _LangListState extends State<_LangList> {
  String _q = '';

  Widget _tile(Lang l) => ListTile(
        title: Text(l.name),
        subtitle: Text(
          '${l.english} · ${coverageLine(l.code, os: widget.os)}',
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        trailing: l.code == widget.selected ? const Icon(Icons.check) : null,
        onTap: () => widget.onPick(l.code),
      );

  @override
  Widget build(BuildContext context) {
    final top = [
      for (final c in widget.top)
        if (langs.any((l) => l.code == c)) langOf(c),
    ].where((l) => l.matches(_q)).toList();
    final rest = langs
        .where((l) => !widget.top.contains(l.code) && l.matches(_q))
        .toList();
    return ListView(
      controller: widget.scroll,
      children: [
        if (widget.header != null)
          ListTile(
            title: Text(widget.header!),
            subtitle: widget.headerHint == null ? null : Text(widget.headerHint!),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: TextField(
            decoration: InputDecoration(
              prefixIcon: const Icon(Icons.search),
              hintText: t('lang.search'),
              border: const OutlineInputBorder(),
              isDense: true,
            ),
            onChanged: (v) => setState(() => _q = v),
          ),
        ),
        for (final l in top) _tile(l),
        if (top.isNotEmpty && rest.isNotEmpty) const Divider(),
        for (final l in rest) _tile(l),
        if (top.isEmpty && rest.isEmpty)
          Padding(
            padding: const EdgeInsets.all(16),
            child: Text(t('lang.none_found')),
          ),
      ],
    );
  }
}
