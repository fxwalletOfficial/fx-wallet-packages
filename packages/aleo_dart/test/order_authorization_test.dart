import 'dart:convert';

import 'package:aleo_dart/src/order_authorization.dart';
import 'package:test/test.dart';

void main() {
  final first = {'program': 'token.aleo', 'function': 'transfer', 'tcm': '1field'};
  final second = {...first, 'tcm': '2field'};
  String envelope(Object? requests, Object? transitions) =>
      jsonEncode({'requests': requests, 'transitions': transitions});

  test('pairs repeated calls by commitment while preserving request order and payloads', () {
    final requests = [
      {...first, 'inputs': ['1u64']},
      {...second, 'inputs': ['2u64']},
    ];
    final t1 = {...first, 'id': 'transition-1'};
    final t2 = {...second, 'id': 'transition-2'};
    expect(jsonDecode(orderAuthorization(envelope(requests, [t2, t1]))),
        {'requests': requests, 'transitions': [t1, t2]});
  });

  test('a single public fee authorization retains its entries', () {
    final fee = {...first, 'program': 'credits.aleo', 'function': 'fee_public'};
    final input = envelope([fee], [fee]);
    expect(orderAuthorization(input), input);
  });

  test('rejects empty, missing, non-list and unequal authorization arrays', () {
    for (final input in ['', '{}', '[]', envelope([], []), envelope([first], []),
      envelope([], [first]), envelope(null, [first]), envelope([first], {})]) {
      expect(() => orderAuthorization(input), throwsFormatException);
    }
  });

  test('rejects missing, duplicate and mismatched commitments or call identities', () {
    for (final input in [
      envelope([first, second], [first, first]),
      envelope([first, first], [first, second]),
      envelope([first], [second]),
      envelope([first], [{...first, 'function': 'other'}]),
      envelope([first], [{...first, 'program': 'other.aleo'}]),
      envelope([{...first, 'tcm': null}], [first]),
      envelope([first], [{...first, 'tcm': ''}]),
    ]) {
      expect(() => orderAuthorization(input), throwsFormatException);
    }
  });

  test('malformed JSON and invalid envelopes keep input out of exceptions', () {
    const marker = 'synthetic-sensitive-marker';
    for (final input in ['{"$marker":', jsonEncode({'requests': [marker]})]) {
      expect(() => orderAuthorization(input), throwsA(isA<FormatException>()
          .having((e) => e.source, 'source', isNull)
          .having((e) => e.toString(), 'error text', isNot(contains(marker)))));
    }
  });
}
