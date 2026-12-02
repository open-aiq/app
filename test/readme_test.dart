// Keeps README.md a link stub to https://docs.air-iq.net (the rule is in
// test/support/readme_stub.dart). Tagged `readme`: `make test` skips it and
// `make readme:check` (inside `make verify` and `make ci`) runs it once.
@Tags(['readme'])
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'support/readme_stub.dart';

const _contributing = contributingLine;

String _stub({
  String? optional,
  String docs = '- Guide: https://docs.air-iq.net/x/',
}) {
  final lines = [
    '# Open AIQ mobile app',
    '',
    if (optional != null) ...[optional, ''],
    docs,
    _contributing,
  ];
  return '${lines.join('\n')}\n';
}

void main() {
  test('README.md is a link stub to the docs site', () {
    final file = File('README.md');
    expect(file.existsSync(), isTrue, reason: 'README.md is missing');
    expect(readmeProblems(file.readAsStringSync()), isEmpty);
  });

  group('accepts', () {
    final valid = {
      'title and the two bullets': _stub(),
      'a licence line': _stub(optional: 'License: MIT; see LICENSE.'),
      'an image line': _stub(optional: '![Proto2](renders/proto2-iso.png)'),
      'a docs URL wrapped once': _stub(
        docs: '- Guide:\n  https://docs.air-iq.net/dashboard/app/',
      ),
    };
    valid.forEach((name, source) {
      test(name, () => expect(readmeProblems(source), isEmpty));
    });
  });

  group('rejects', () {
    final invalid = {
      'an empty file': '',
      'a BOM': '﻿${_stub()}',
      'CRLF line endings': _stub().replaceAll('\n', '\r\n'),
      'no trailing newline': _stub().trimRight(),
      'trailing blank lines': '${_stub()}\n',
      'front matter': '---\ntitle: x\n---\n${_stub()}',
      'an HTML comment': '<!-- disable -->\n${_stub()}',
      'an HTML block': _stub(optional: '<details>old README</details>'),
      'a setext title':
          'Open AIQ\n========\n\n- Guide: https://docs.air-iq.net/x/\n$_contributing\n',
      'a second heading': _stub(optional: '## Setup'),
      'a prose paragraph': _stub(optional: 'Run make init, then make dev.'),
      'a licence line hiding setup': _stub(
        optional: 'License: MIT. ${'Setup: run make init. ' * 10}',
      ),
      'a two-line paragraph': _stub(optional: 'License: MIT\nmore text'),
      'a link reference definition': _stub(
        optional: '[docs]: https://evil.example/',
      ),
      'a docs URL inside another URL': _stub(
        docs: '- Guide: https://evil.example/?u=https://docs.air-iq.net/',
      ),
      'prose in the docs bullet': _stub(
        docs: '- Read the old docs, not https://docs.air-iq.net/ at all',
      ),
      'a markdown link in the docs bullet': _stub(
        docs: '- Guide: [here](https://docs.air-iq.net/x/)',
      ),
      'a docs URL with a trailing link': _stub(
        docs: '- Guide: https://docs.air-iq.net/](https://evil.example)',
      ),
      'prose under the docs bullet': _stub(
        docs: '- Guide: https://docs.air-iq.net/x/\n  Run make init.',
      ),
      'a nested list': _stub(
        docs: '- Guide: https://docs.air-iq.net/x/\n  - step one',
      ),
      'a lazy continuation line': _stub(
        docs: '- Guide: https://docs.air-iq.net/x/\nRun make init.',
      ),
      'a wrapped URL with prose': _stub(
        docs: '- Guide:\n  see https://docs.air-iq.net/x/',
      ),
      'a fake Contributing href': _stub().replaceFirst(
        _contributing,
        '- Contributing: [https://docs.air-iq.net/contributing/](https://evil.example)',
      ),
      'a different Contributing URL': _stub().replaceFirst(
        _contributing,
        '- Contributing: https://docs.air-iq.net/quick-start/',
      ),
      'a third bullet': '${_stub()}- Extra: https://docs.air-iq.net/y/\n',
      'a trailing paragraph': '${_stub()}\nMore setup notes.\n',
      'a code block': '${_stub()}\n```\nmake init\n```\n',
      'a table': '${_stub()}\n| a | b |\n|---|---|\n',
      'a blockquote': _stub(optional: '> note'),
      'only one bullet': '# Title\n\n$_contributing\n',
    };
    invalid.forEach((name, source) {
      test(name, () => expect(readmeProblems(source), isNotEmpty));
    });
  });
}
