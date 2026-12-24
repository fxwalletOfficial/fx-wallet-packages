import 'dart:convert';

import 'package:convert/convert.dart' show hex;
import 'package:crypto_wallet_util/crypto_utils.dart';
import 'package:crypto_wallet_util/utils.dart';
import 'package:test/test.dart';

String _request(String type, List<Object> field) {
  return jsonEncode({
    'types': {
      'EIP712Domain': [],
      'Request': [
        {'name': 'field', 'type': type},
      ],
    },
    'primaryType': 'Request',
    'domain': {},
    'message': {'field': field},
  });
}

void main() {
  const version = TypedDataVersion.V4;
  final key = encodeBigIntBe(BigInt.one, length: 32);

  group('EIP-712 V4 invalid array elements', () {
    for (final (type, field) in [
      ('bool[1]', ['false']),
      ('bool[]', [true, 0]),
      (
        'bool[][1]',
        [
          ['true'],
        ],
      ),
      ('bytes3[1]', ['0x11223344']),
      ('bytes3[]', ['0x112233', '0x11223300']),
      (
        'bytes3[1][]',
        [
          ['0x11223344'],
        ],
      ),
      ('bytes32[]', ['0x${'ab' * 33}']),
    ]) {
      test('$type rejects invalid input before signing and preserves the request', () {
        final json = _request(type, field);
        final message = TypedMessage.fromJson(jsonDecode(json));
        final before = jsonEncode(message);

        expect(() => TypedDataUtil.hashMessage(jsonData: json, version: version), throwsArgumentError);
        expect(() => signTypedData(privateKey: key, jsonData: json, version: version), throwsArgumentError);
        expect(() => signTypedDataCompact(privateKey: key, jsonData: json, version: version), throwsArgumentError);
        expect(() => TypedDataUtil.hashTypedDataV4(message), throwsArgumentError);
        expect(jsonEncode(message), before);
      });
    }
  });

  group('EIP-712 V4 valid array elements', () {
    // ethers 6.15.0: TypedDataEncoder.hash({}, { Request: [{ name: 'field', type }] }, { field })
    for (final (type, field, digest) in [
      ('bool[1]', [false], '3efc1d6224b2d1ab226c923cf9b3b2edd99df6a0aaf3e4c82d85dc1024c1c4e4'),
      ('bool[1]', [true], 'd92b70600a12d1ce624a9ca4bd38c9d742d3246281075046ca56efe9e4026e7d'),
      ('bool[]', [true, false], 'd0af05cbda00b2d73e76efe5e9cf203d29296cad39024c550703e63faaf0f48f'),
      (
        'bool[][1]',
        [
          [false, true],
        ],
        '826abc0e822c48acc5a29e45cfaba0f3dc723703999f5a185bb8cb1a559613bb',
      ),
      ('bytes3[1]', ['0x112233'], '4a4cdc2146ff5878899f2a312c39fe551ca94134ce010d5dd09e2c69a8d9e4df'),
      ('bytes3[]', ['0x112233', '0x00abcd'], 'a0ca55f82a24182ef23904e405b4902ba1e1c529af573c7a3f2bc5fed6edf3fb'),
      (
        'bytes3[1][]',
        [
          ['0x112233'],
        ],
        '4cdc8fc82d8789f96e0ba9af5cd96eff2649d5284b43f175c9c0bc24dfb240d4',
      ),
      ('bytes32[]', ['0x${'ab' * 32}'], 'f75da41f5c410e38f38eee8874eedbbb06cc2d8944022fa80f5263b14a183eab'),
      ('bytes[]', ['0x11223344'], '2bf296a27ffa00218510119ba35303f7eae47c71dd20a44407843aae1fcdc1fc'),
    ]) {
      test('$type $field matches the reference digest and supports both signature formats', () {
        final json = _request(type, field);
        expect(hex.encode(TypedDataUtil.hashMessage(jsonData: json, version: version)), digest);
        expect(signTypedData(privateKey: key, jsonData: json, version: version), hasLength(132));
        expect(signTypedDataCompact(privateKey: key, jsonData: json, version: version), hasLength(130));
      });
    }
  });
}
