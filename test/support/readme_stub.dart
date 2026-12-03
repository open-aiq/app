// The README stub rule every Open AIQ repo enforces. README.md is a link
// stub, not documentation: the details live on https://docs.air-iq.net.
// The only accepted file is, byte for byte in shape:
//
//   # Title
//
//   ![alt](path)  or  License: <text>     (optional, one line)
//                                         (blank, only after that line)
//   - Label: https://docs.air-iq.net/<path>
//   - Contributing: https://docs.air-iq.net/contributing/
//
// with LF line endings and one trailing newline. The docs bullet may wrap
// once, as `- Label:` followed by the URL alone on a line indented two
// spaces. Anything else (HTML, front matter, extra headings, prose, link
// definitions, a second paragraph) is a problem.

import 'package:markdown/markdown.dart' as md;

const contributingLine =
    '- Contributing: https://docs.air-iq.net/contributing/';

const _maxOptionalLine = 160;

final _title = RegExp(r'^# [^\s<>#][^<>]*$');
final _image = RegExp(r'^!\[[^\[\]<>\n]{0,80}\]\([^()\s<>]+\)$');
final _licence = RegExp(r'^License: [^<>\[\]]+$');
const _docsUrl = r'https://docs\.air-iq\.net/[A-Za-z0-9._~/#?=&%-]*';
final _docsBullet = RegExp('^- [^:\\[\\]()<>\\n]+: $_docsUrl\$');
final _docsLabelOnly = RegExp(r'^- [^:\[\]()<>\n]+:$');
final _docsContinuation = RegExp('^  $_docsUrl\$');

/// Everything wrong with [source] as a README stub; empty when it's valid.
List<String> readmeProblems(String source) {
  if (source.isEmpty) return ['README.md is empty'];
  if (source.startsWith('﻿')) return ['README.md starts with a BOM'];
  if (source.contains('\r')) return ['README.md must use LF line endings'];
  if (source.contains('<')) return ['README.md must not contain HTML'];
  if (!source.endsWith('\n') || source.endsWith('\n\n')) {
    return ['README.md must end with exactly one newline'];
  }

  final lines = source.substring(0, source.length - 1).split('\n');
  var i = 0;
  String? at(int index) => index < lines.length ? lines[index] : null;

  if (!_title.hasMatch(at(i) ?? '')) {
    return ['Line 1 must be a "# Title" heading (no front matter)'];
  }
  i++;
  if (at(i) != '') return ['Line 2 must be blank'];
  i++;

  final optional = at(i);
  if (optional != null && !optional.startsWith('- ')) {
    if (optional.length > _maxOptionalLine ||
        !(_image.hasMatch(optional) || _licence.hasMatch(optional))) {
      return [
        'Line ${i + 1}: only one image or "License: …" line '
            '(at most $_maxOptionalLine characters) may sit before the bullets',
      ];
    }
    i++;
    if (at(i) != '') return ['Line ${i + 1} must be blank'];
    i++;
  }

  final bullet = at(i) ?? '';
  if (_docsBullet.hasMatch(bullet)) {
    i++;
  } else if (_docsLabelOnly.hasMatch(bullet) &&
      _docsContinuation.hasMatch(at(i + 1) ?? '')) {
    i += 2;
  } else {
    return [
      'Line ${i + 1} must be "- Label: https://docs.air-iq.net/…" '
          '(the URL may wrap once onto its own indented line)',
    ];
  }

  if (at(i) != contributingLine) {
    return ['Line ${i + 1} must be exactly "$contributingLine"'];
  }
  i++;
  if (i != lines.length) {
    return ['Nothing may follow the Contributing bullet (line ${i + 1})'];
  }
  return _structureProblems(source);
}

/// A second opinion from the Markdown parser: the rendered document must be
/// one h1, at most one paragraph, then a two-item list with plain items.
List<String> _structureProblems(String source) {
  final nodes = md.Document(
    extensionSet: md.ExtensionSet.gitHubFlavored,
    encodeHtml: false,
  ).parseLines(source.split('\n'));
  final tags = [
    for (final node in nodes) node is md.Element ? node.tag : '#text',
  ];
  final shapeOk =
      (tags.length == 2 && tags[0] == 'h1' && tags[1] == 'ul') ||
      (tags.length == 3 &&
          tags[0] == 'h1' &&
          tags[1] == 'p' &&
          tags[2] == 'ul');
  if (!shapeOk) return ['Unexpected Markdown blocks: ${tags.join(', ')}'];

  final items = (nodes.last as md.Element).children!;
  for (final item in items) {
    final blocks = (item as md.Element).children!.whereType<md.Element>();
    if (blocks.any(
      (child) => const {'p', 'ul', 'ol', 'pre'}.contains(child.tag),
    )) {
      return ['A bullet holds more than one line of plain text'];
    }
  }
  return const [];
}
