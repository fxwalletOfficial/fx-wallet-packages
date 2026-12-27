import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:test/test.dart';

void main() {
  final license = File(
    'LICENSE',
  ).readAsStringSync().replaceAll(RegExp(r'\s+'), ' ');

  // Pin the upstream LICENSE texts, independently of the SDK and Flutter bundle.
  // On upgrades, hash the upstream file as UTF-8 after trimming and collapsing
  // whitespace to single spaces. Keep each notice intact, including any riders.
  void checkNotice(String source, String start, String end, String digest) {
    test('includes the complete $source notice', () {
      final first = license.indexOf(start);
      expect(first, isNonNegative, reason: 'Missing "$start"');
      final last = license.indexOf(end, first);
      expect(last, isNonNegative, reason: 'Missing "$end"');
      final notice = license.substring(first, last + end.length);
      expect(sha256.convert(utf8.encode(notice)).toString(), digest);
    });
  }

  checkNotice(
    'coconut_lib 0.6.2 MIT and Commons Clause v1.0',
    'Copyright 2024 Nonce Lab',
    'Licensor: Nonce Lab',
    '7781465611e49f9f363d1f495c6b21a7f21cf5bc65ebd1b17bb02bf318f0cc56',
  );
  checkNotice(
    'go.sia.tech/core v0.13.1',
    'The MIT License (MIT) Copyright (c) 2021 The Sia Foundation',
    'OTHER DEALINGS IN THE SOFTWARE.',
    'e9782b0db88abf6cd2d04be473265acd40e4a40a36f7867b633bd8bcb6d1d09d',
  );
  checkNotice(
    'lukechampine.com/frand v1.5.1',
    'The MIT License (MIT) Copyright (c) 2019 Luke Champine',
    'OTHER DEALINGS IN THE SOFTWARE.',
    'd97e307a40cedfd3ed43c2c03362aec9c76fcaa383601b69686d74153a5123e3',
  );
  checkNotice(
    'Go 1.24.4, x/crypto v0.38.0 and x/sys v0.33.0',
    'Copyright 2009 The Go Authors.',
    'THE POSSIBILITY OF SUCH DAMAGE.',
    '08c323783124ef61bfe5407c92aaf2a743a401593ea8d30acb2d215ee5b11777',
  );
}
