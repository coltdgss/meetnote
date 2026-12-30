/// The terms of use and privacy policy the user accepts on first launch.
///
/// The texts are in assets/legal/ (terms_xx.md, privacy_xx.md) in
/// Vietnamese, Japanese and English; other interface languages show the
/// English text. tool/legal_pages.py turns them into the public pages
/// linked from Google Play and the Google sign-in consent screen
/// (.github/workflows/pages.yml publishes them at [legalSite]).
///
/// When either text changes in a way users must know about, raise
/// [legalVersion], update the version line at the top of every file and
/// write what changed in the 'legal_changed' string: the app then asks
/// everyone to accept again before going on.
///
/// The commercial edition has its own texts in assets/legal/play/ (a
/// server, a subscription), in English and Vietnamese, published by its
/// server. Customers in Vietnam need the Vietnamese one: keep both the same.
library;

import 'edition.dart';
import 'services/account.dart';
import 'settings.dart';

/// Version of the terms of use and privacy policy in assets/legal/.
const legalVersion = 1;

/// Where the legal pages are published: GitHub Pages, or the server of the
/// commercial edition.
const legalSite = isPlayEdition
    ? accountServer
    : 'https://coltdgss.github.io/meetnote';

/// The legal documents the app shows.
enum LegalDoc {
  terms,
  privacy;

  /// The asset in [lang] (an interface language code), English when that
  /// language has no translation.
  String asset(String lang) {
    final code = switch (lang) {
      'vi' || 'both' => 'vi',
      'ja' when !isPlayEdition => 'ja',
      _ => 'en',
    };
    final folder = isPlayEdition ? 'assets/legal/play' : 'assets/legal';
    return '$folder/${name}_$code.md';
  }

  /// Public web page of the text in [lang], English when that language has
  /// no translation.
  String url([String lang = 'en']) {
    final code = asset(lang).split('_').last.split('.').first;
    return '$legalSite/${code == 'en' ? name : '$name-$code'}.html';
  }
}

/// Whether the user accepted the current terms (else the first-run
/// screen is shown instead of the app).
bool legalAccepted([Settings? s]) =>
    (s ?? Settings.instance).legalAccepted >= legalVersion;

/// The pieces of a legal text in the small Markdown subset the files use:
/// `#`/`##` headings, `- ` bullets, paragraphs and **bold**.
sealed class LegalBlock {
  const LegalBlock(this.text);
  final String text;
}

class LegalTitle extends LegalBlock {
  const LegalTitle(super.text);
}

class LegalHeading extends LegalBlock {
  const LegalHeading(super.text);
}

class LegalBullet extends LegalBlock {
  const LegalBullet(super.text);
}

class LegalParagraph extends LegalBlock {
  const LegalParagraph(super.text);
}

List<LegalBlock> parseLegal(String md) {
  final out = <LegalBlock>[];
  final para = <String>[];
  void flush() {
    if (para.isNotEmpty) out.add(LegalParagraph(para.join(' ')));
    para.clear();
  }

  for (final raw in md.split('\n')) {
    final line = raw.trimRight();
    if (line.trim().isEmpty) {
      flush();
    } else if (line.startsWith('# ')) {
      flush();
      out.add(LegalTitle(line.substring(2).trim()));
    } else if (line.startsWith('## ')) {
      flush();
      out.add(LegalHeading(line.substring(3).trim()));
    } else if (line.startsWith('- ')) {
      flush();
      out.add(LegalBullet(line.substring(2).trim()));
    } else {
      para.add(line.trim());
    }
  }
  flush();
  return out;
}
