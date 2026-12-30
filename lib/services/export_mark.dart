/// The MeetNote mark on what is sent out: pale letters behind each page of
/// the Word and PDF files, the name line at the end of the text, and a
/// request for the same in the instructions given to an AI app.
library;

import '../brand.dart';
import '../edition.dart';
import '../settings.dart';
import 'account.dart';

/// Whether this user may turn the mark off. The personal edition has no
/// plans to buy, so everybody may; the commercial edition prints it on the
/// free plan and during the free trial (Owner, 26/12/2026: only a paid
/// version may turn it off).
bool Function() mayHideExportMark = () =>
    !isPlayEdition || Account.instance.paid;

/// Whether documents carry the mark now. It comes back by itself when a
/// subscription ends.
bool get exportMarkOn => !mayHideExportMark() || Settings.instance.exportMark;

/// The name lines closing a document; none when the mark is off.
List<String> exportMarkLines({bool credit = true}) => [
  if (exportMarkOn) ...[
    '_${Brand.name} · ${Brand.watermark}_${credit ? '  ' : ''}',
    if (credit) '_${Brand.credit}_',
  ],
];
