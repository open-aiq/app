// README.md is a link stub, not documentation: the details live on
// https://docs.air-iq.net. This test keeps it that way. The only shape
// allowed is
//
//   # Title
//
//   One optional paragraph (an image or a licence note).
//
//   - A line with a link to https://docs.air-iq.net/…
//   - Contributing: https://docs.air-iq.net/contributing/
//
// Run it alone with `make ci:readme`.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:markdown/markdown.dart' as md;

const docsSite = 'https://docs.air-iq.net/';
const contributing = 'Contributing: https://docs.air-iq.net/contributing/';

void main() {
  test('README.md is a link stub to the docs site', () {
    final source = File('README.md').readAsStringSync();
    final nodes = md.Document(extensionSet: md.ExtensionSet.gitHubFlavored)
        .parseLines(source.split('\n'));
    final blocks = nodes.whereType<md.Element>().toList();

    expect(blocks, isNotEmpty, reason: 'README.md is empty');
    expect(
      blocks.first.tag,
      'h1',
      reason: 'README.md must start with a # title',
    );

    final rest = blocks.skip(1).toList();
    expect(
      rest.length,
      inInclusiveRange(1, 2),
      reason:
          'After the title: at most one paragraph (image or licence line), '
          'then the two-item list. Nothing else; details go on $docsSite',
    );
    if (rest.length == 2) {
      expect(
        rest.first.tag,
        'p',
        reason: 'Only one paragraph may sit between the title and the list',
      );
    }

    final list = rest.last;
    expect(list.tag, 'ul', reason: 'README.md must end with a bullet list');
    final items = list.children!.whereType<md.Element>().toList();
    expect(items.length, 2, reason: 'The list has exactly two bullets');

    final links = _links(items.first);
    expect(
      links.any((href) => href.startsWith(docsSite)),
      isTrue,
      reason: 'The first bullet links to a page on $docsSite',
    );
    expect(
      items.last.textContent.trim(),
      contributing,
      reason: 'The second bullet is exactly "$contributing"',
    );
  });
}

/// Every link target inside [element].
List<String> _links(md.Element element) => [
  if (element.tag == 'a') element.attributes['href'] ?? '',
  for (final child in element.children ?? const <md.Node>[])
    if (child is md.Element) ..._links(child),
];
