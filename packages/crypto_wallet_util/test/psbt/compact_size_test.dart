import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto_wallet_util/src/forked_lib/bitcoin_flutter/bitcoin_flutter.dart' as btc;
import 'package:crypto_wallet_util/src/forked_lib/bitcoin_flutter/src/utils/push_data.dart' as push;
import 'package:crypto_wallet_util/src/forked_lib/bitcoin_flutter/src/utils/varuint.dart' as hot;
import 'package:crypto_wallet_util/src/forked_lib/psbt/psbt.dart';
import 'package:crypto_wallet_util/src/forked_lib/psbt/transaction/script.dart';
import 'package:crypto_wallet_util/src/forked_lib/psbt/transaction/transaction.dart';
import 'package:crypto_wallet_util/src/forked_lib/psbt/utils/varints.dart';
import 'package:hex/hex.dart';
import 'package:test/test.dart';

const _input = '1111111111111111111111111111111111111111111111111111111111111111010000000002000000';
const _output = '01000000000000000151';
const _tx = '0200000001${_input}01${_output}05000000';
const _psbt = '70736274ff01003d${_tx}000000';

Uint8List _bytes(String hex) => Uint8List.fromList(HEX.decode(hex));

void main() {
  test('unpadded Base64 without slash and upper-case hex round-trip to canonical bytes', () {
    final bytes = _bytes(_psbt);
    final encoded = base64Encode(bytes);
    expect(encoded, isNot(contains('/')));
    expect(encoded, isNot(contains('=')));
    for (final value in [encoded, _psbt.toUpperCase(), _psbt.replaceFirst('70736274', '70 73 62 74 ')]) {
      expect(PSBT.psbtToBytes(value), bytes);
      expect(PSBT.parse(value).serialize(), _psbt);
    }
  });

  test('only the single legacy zero after all maps is compatible', () {
    expect(PSBT.parse('${_psbt}00').serialize(), _psbt);
  });

  test('unrecognized trailers and missing map terminators fail', () {
    for (final tail in ['01', '0000', '00ab']) {
      expect(() => PSBT.parse('$_psbt$tail'), throwsFormatException);
    }
    expect(() => PSBT.parse(_psbt.substring(0, _psbt.length - 2)), throwsA(anything));
  });

  test('truncated PSBT keys and values fail', () {
    final prefix = _psbt.substring(0, _psbt.length - 2);
    for (final tail in ['fd', '02aa', '01aafe01', '01aa02bb']) {
      expect(() => PSBT.parse('$prefix$tail'), throwsA(anything));
    }
  });

  test('the existing map and transaction parsers retain their input compatibility', () {
    final prefix = _psbt.substring(0, _psbt.length - 2);
    expect(PSBT.parse('${prefix}01aa010101aa010200').psbtMap['outputs'].single['aa'], '02');
    expect(Transaction.parse('${_tx}ee').serialize(), '${_tx}ee');
  });

  test('Base64 with optional padding has the same decoded maps', () {
    final packet = '${_psbt.substring(0, _psbt.length - 2)}01aa01bb00';
    final padded = base64Encode(_bytes(packet));
    expect(padded, endsWith('='));
    for (final text in [padded, padded.replaceAll('=', '')]) {
      expect(PSBT.parse(text).serialize(), packet);
    }
  });

  for (final entry in const {252: 'fc', 253: 'fdfd00', 254: 'fdfe00', 65535: 'fdffff', 65536: 'fe00000100'}.entries) {
    final size = entry.key;
    final encoded = _bytes(entry.value);
    test('CompactSize $size uses the view bounds for reads and writes', () {
      final storage = Uint8List(encoded.length + 4)..fillRange(0, encoded.length + 4, 0xaa);
      final view = Uint8List.sublistView(storage, 1, storage.length - 1);
      hot.encode(size, view, 1);
      expect(storage, [0xaa, 0xaa, ...encoded, 0xaa, 0xaa]);
      expect(Varints.encode(size), encoded);
      for (final buffer in [view, Uint8List.fromList(view)]) {
        expect(hot.decode(buffer, 1), size);
        expect(Varints.read(buffer, 1), size);
        final reader = BufferReader(buffer, 1);
        expect(reader.readVarInt(), size);
        expect(reader.readUInt8(), 0xaa);
      }
    });

    test('truncated $size cannot read or write beyond the view', () {
      final storage = Uint8List.fromList([...encoded, 0xab]);
      final short = Uint8List.sublistView(storage, 0, encoded.length - 1);
      expect(() => hot.decode(short), throwsRangeError);
      expect(() => Varints.read(short, 0), throwsRangeError);
      expect(() => hot.encode(size, short), throwsRangeError);
      expect(storage, [...encoded, 0xab]);
    });

    test('PSBT map, script and witness length $size consume the actual prefix', () {
      final script = '${entry.value}${'51' * size}';
      expect(Script.parse(_bytes('${script}bb')), hasLength(size));
      final packet = '${_psbt.substring(0, _psbt.length - 2)}01aa${script}00';
      expect(PSBT.parse(packet).serialize(), packet);
      final longKey = '${_psbt.substring(0, _psbt.length - 2)}${script}01aa00';
      expect(PSBT.parse(longKey).serialize(), longKey);
      final witnessTx = '02000000000101${_input}01${_output}01${script}05000000';
      expect(Transaction.parse(witnessTx).serialize(), witnessTx);
    });
  }

  test('a wider CompactSize consumes the original prefix and writes the shortest encoding', () {
    for (final entry in const {'fdfc00': 252, 'fefeff0000': 65534, 'ff0000010000000000': 65536}.entries) {
      final bytes = _bytes('${entry.key}ab');
      expect(hot.decode(bytes), entry.value);
      expect(Varints.read(bytes, 0), entry.value);
      final reader = BufferReader(bytes);
      expect(reader.readVarInt(), entry.value);
      expect(reader.readUInt8(), 0xab);
    }
    final wide = _tx.replaceFirst('0200000001', '02000000fd0100');
    expect(Transaction.parse(wide).serialize(), _tx);
    expect(btc.Transaction.fromHex(wide).toHex(), _tx);
    expect(PSBT.parse(_psbt.replaceFirst('ff0100', 'fffd010000')).serialize(), _psbt);
  });

  test('truncated and out-of-range CompactSize fail without partial writes', () {
    for (final hex in ['fd', 'fe0000', 'ff00000000']) {
      final reader = BufferReader(_bytes(hex));
      expect(reader.readVarInt, throwsRangeError);
      expect(reader.offset, 0);
    }
    final dest = _bytes('eeeeeeee');
    expect(() => hot.encode(65536, dest), throwsRangeError);
    expect(() => hot.encode(-1, dest), throwsArgumentError);
    expect(dest, _bytes('eeeeeeee'));
    expect(Varints.encode(0x100000000), _bytes('ff0000000001000000'));
    expect(Varints.read(_bytes('ff0000000001000000'), 0), 0x100000000);
  });

  test('witness count, empty items and a multi-byte item prefix preserve the locktime and weight', () {
    final stack = 'fdfd00${'00' * 252}fdfe00${'aa' * 254}';
    final raw = '02000000000101${_input}01$_output${stack}05000000';
    final tx = Transaction.parse(raw);
    expect(tx.inputs.single.witness, hasLength(253));
    expect(tx.witnessLength, stack.length ~/ 2);
    expect(tx.getVirtualByte(), _tx.length ~/ 2 + (2 + stack.length ~/ 2) / 4);
    expect(tx.serialize(), raw);
    expect(() => Transaction.parse(raw.substring(0, raw.length - 2)), throwsA(anything));
  });

  test('253 inputs and outputs keep their counts, sequence and locktime', () {
    final raw = '02000000fdfd00${_input * 253}fdfd00${_output * 253}05000000';
    for (final tx in [Transaction.parse(raw), Transaction.parsePsbtTransaction(raw), Transaction.parseUnsignedTransaction(raw)]) {
      expect(tx.inputs, hasLength(253));
      expect(tx.outputs, hasLength(253));
      expect(tx.serialize(), raw);
    }
  });

  test('script push prefixes respect byte views and do not overwrite adjacent bytes', () {
    for (final size in [20, 252, 253, 254, 65535, 65536]) {
      final length = push.encodingLength(size);
      final framed = Uint8List(length + 2)..fillRange(0, length + 2, 0xaa);
      final view = Uint8List.sublistView(framed, 1, framed.length - 1);
      push.encode(view, size, 0);
      expect(framed.first, 0xaa);
      expect(framed.last, 0xaa);
      expect(push.decode(view, 0)!.number, size);
      expect(push.decode(Uint8List.fromList(view), 0)!.number, size);
    }
  });

  test('transaction views with nonzero offset match copies without touching neighbours', () {
    final bytes = _bytes(_tx);
    final framed = Uint8List.fromList([0xab, ...bytes, 0xcd]);
    final view = Uint8List.sublistView(framed, 1, framed.length - 1);
    final tx = btc.Transaction.fromBuffer(view);
    expect(tx.toHex(), btc.Transaction.fromBuffer(Uint8List.fromList(view)).toHex());
    view.fillRange(0, view.length, 0);
    tx.toBuffer(view, 0);
    expect(framed, [0xab, ...bytes, 0xcd]);
  });
}
