import 'dart:convert' show jsonDecode, jsonEncode;
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:crypto_wallet_util/crypto_utils.dart';
import 'package:crypto_wallet_util/src/transaction/eth/lib/rlp.dart' as rlp;
import 'package:crypto_wallet_util/utils.dart';
import 'package:test/test.dart';

// Synthetic keys 1 and 2. Expected bytes, hashes and recovered addresses are from ethers, never this SDK.
final _key = '1'.padLeft(64, '0');
final _authority = EthCoin.fromPrivateKey(_key);
final _sponsor = EthCoin.fromPrivateKey('2'.padLeft(64, '0'));

EthTxData _decode(int type, String raw) => switch (type) {
  0 => LegacyTxData.deserialize(raw),
  2 => Eip1559TxData.deserialize(raw),
  4 => Eip7702TxData.deserialize(raw),
  _ => throw ArgumentError.value(type),
};

String _edit(Map<String, dynamic> vector, void Function(List fields) edit, {bool signed = false}) {
  final bytes = dynamicToUint8List(vector[signed ? 'signed' : 'unsigned']);
  final offset = vector['type'] == 0 ? 0 : 1;
  final fields = rlp.decode(bytes.sublist(offset)) as List;
  edit(fields);
  return Uint8List.fromList([...bytes.take(offset), ...rlp.encode(fields)]).toStr();
}

Future<void> main() async {
  // Dart suites share Directory.current with WASM tests. Flutter runs in a separate process
  // and doesn't implement Isolate.resolvePackageUri.
  const path = 'test/eth/evm_transactions.json';
  final library = const bool.fromEnvironment('dart.library.ui')
      ? null
      : await Isolate.resolvePackageUri(Uri.parse('package:crypto_wallet_util/crypto_utils.dart'));
  final file = library == null ? File(path) : File.fromUri(library.resolve('../$path'));
  final vectors = (jsonDecode(await file.readAsString())['transactions'] as List).cast<Map<String, dynamic>>();

  for (final vector in vectors) {
    final int type = vector['type'];
    final String unsigned = vector['unsigned'];
    final String signed = vector['signed'];
    final payer = vector['sender'].toLowerCase() == _authority.address.toLowerCase() ? _authority : _sponsor;

    group(vector['name'], () {
      final preview = vector['preview'];
      if (preview != null) {
        test('confirmation matches ethers and leaves the original signing payload intact', () {
          final tx = _decode(type, unsigned);
          final decoder = switch (preview['abi']) {
            'mesonBridge' => EthDataDecoder.mesonBridge,
            'relayBridge' => EthDataDecoder.relayBridge,
            'paraSwap' => EthDataDecoder.paraSwap,
            _ => throw StateError('Missing preview decoder'),
          };
          final result = decoder.decodeParameters(tx.data.data)!;
          expect(result['error'], isNull);
          expect(result['signature'], preview['signature']);
          final parameters = EthDataDecoder.formatParameters(result['parameters']);
          final json = jsonEncode(parameters, toEncodable: (value) => (value as BigInt).toString());
          expect(jsonDecode(json), preview['parameters']);
          expect(tx.serialize(sig: false).toHex(), unsigned);
          expect(tx.getMessageToSign().toHex(), vector['digest']);
          expect(EthTxSigner(payer, tx).sign().serialize().toHex(), signed);
        });
      }

      test('unsigned bytes, digest, deterministic signature and sender', () {
        final tx = _decode(type, unsigned);
        expect(tx.network.chainId, 1);
        expect(tx.data.v, isNull);
        expect(tx.serialize(sig: false).toHex(), unsigned);
        expect(tx.getMessageToSign().toHex(), vector['digest']);
        expect(payer.address.toLowerCase(), vector['sender'].toLowerCase());
        final signer = EthTxSigner(payer, tx);
        expect(signer.sign().serialize().toHex(), signed);
        expect(signer.verify(), isTrue);
      });

      test('signed bytes round-trip and verify independently after decode', () {
        final tx = _decode(type, strip0xHex(signed));
        expect(tx.serialize().toHex(), signed);
        expect(tx.serialize(sig: false).toHex(), unsigned);
        expect(tx.getMessageToSign().toHex(), vector['digest']);
        expect(EthTxSigner(payer, tx).verify(), isTrue);
        expect(EthTxSigner(payer == _authority ? _sponsor : _authority, tx).verify(), isFalse);
        final altered = _edit(vector, (f) => f[type == 0 ? 0 : 1] = 19, signed: true);
        expect(EthTxSigner(payer, _decode(type, altered)).verify(), isFalse);
        tx.signature = '';
        expect(EthTxSigner(payer, tx).verify(), isFalse);
      });

      test('rejects extra fields, non-canonical integers and values that would saturate Dart int', () {
        final index = type == 0 ? 0 : 1;
        expect(() => _decode(type, _edit(vector, (f) => f.add(0))), throwsFormatException);
        expect(() => _decode(type, _edit(vector, (f) => f[index] = Uint8List(1))), throwsFormatException);
        expect(() => _decode(type, _edit(vector, (f) => f[index] = BigInt.one << 63)), throwsFormatException);
      });

      test('incomplete outer signatures cannot be serialized', () {
        final tx = _decode(type, unsigned);
        tx.data.r = BigInt.one;
        expect(() => tx.serialize(), throwsStateError);
        tx.data.v = 0;
        expect(() => tx.serialize(), throwsStateError);
      });

      if (type != 0) {
        test('rejects wrong type, non-list or nonempty access list, and invalid parity', () {
          expect(() => _decode(type, '03${unsigned.substring(4)}'), throwsFormatException);
          expect(() => _decode(type, _edit(vector, (f) => f[8] = Uint8List(0))), throwsFormatException);
          for (final signed in [false, true]) {
            final input = _edit(vector, (f) => f[8] = [[_authority.address, []]], signed: signed);
            expect(() => _decode(type, input), throwsFormatException);
          }
          expect(() => _decode(type, _edit(vector, (f) => f[f.length - 3] = 2, signed: true)), throwsFormatException);
        });
      }

      if (type == 4) {
        final a = vector['authorization'];
        test('uses the authority nonce and encodes short r/s as minimal RLP integers', () {
          final tx = Eip7702TxData.deserialize(strip0xHex(unsigned));
          final self = payer == _authority;
          final auth = Eip7702Authorization(
            chainId: a['chainId'],
            address: a['address'],
            signerAddress: a['authority'],
            gasPayerAddress: strip0xHex(payer.address.toLowerCase()),
            signerNonce: self ? tx.data.nonce : a['nonce'],
          ).sign(_key);
          expect(auth.signingPayload().toHex(), a['preimage']);
          expect(getKeccakDigest(auth.signingPayload()).toHex(), a['digest']);
          expect(auth.recoverAuthority(), a['authority'].toLowerCase());
          expect(tx.authorization.recoverAuthority(), a['authority'].toLowerCase());
          expect(auth.signerNonce, a['nonce']);
          expect(auth.v, a['parity']);
          expect(auth.r, a['r']);
          expect(auth.s, a['s']);
          tx.authorization = auth;
          expect(tx.serialize(sig: false).toHex(), unsigned);
          expect(EthTxSigner(payer, tx).sign().serialize().toHex(), signed);
        });

        test('rejects absent, multiple and incomplete authorizations', () {
          for (final signed in [true, false]) {
            expect(() => _decode(4, _edit(vector, (f) => f[9] = [], signed: signed)), throwsFormatException);
            expect(() => _decode(4, _edit(vector, (f) => f[9].add(f[9][0]), signed: signed)), throwsFormatException);
          }
          expect(() => _decode(4, _edit(vector, (f) => f[9][0].removeLast())), throwsFormatException);
          expect(() => _decode(4, _edit(vector, (f) => f[9][0][4] = [])), throwsFormatException);
          expect(() => _decode(4, _edit(vector, (f) => f[9][0][4] = '0x0001')), throwsFormatException);
          expect(() => _decode(4, _edit(vector, (f) => f[9][0][5] = 0)), throwsFormatException);
          expect(() => _decode(4, _edit(vector, (f) => f[9][0][2] = BigInt.one << 63)), throwsFormatException);
          final signedPlaceholder = _edit(vector, (f) => f[9][0].replaceRange(3, 6, [[], [], []]), signed: true);
          expect(() => _decode(4, signedPlaceholder), throwsFormatException);
          expect(() => _decode(4, _edit(vector, (f) => f[9][0][3] = 27)), throwsFormatException);
          expect(() => _decode(4, _edit(vector, (f) => f[9][0][0] = 2)), throwsFormatException);
          expect(() => _decode(4, _edit(vector, (f) => f[9][0][1] = Uint8List(19))), throwsFormatException);
          expect(() => _decode(4, _edit(vector, (f) => f[5] = Uint8List(0))), throwsFormatException);
        });
      }
    });
  }

  test('truncated or non-minimal RLP cannot be decoded and re-signed', () {
    expect(() => Eip1559TxData.deserialize('02f80180'), throwsFormatException);
    expect(() => Eip1559TxData.deserialize('02c381'), throwsFormatException);
    expect(() => LegacyTxData.deserialize('0x123'), throwsFormatException);
    expect(() => rlp.decode(dynamicToUint8List('b801ff')), throwsFormatException);
    expect(() => rlp.decode(dynamicToUint8List('f80180')), throwsFormatException);
  });

  final legacy = vectors.singleWhere((vector) => vector['type'] == 0);
  test('six-field Legacy without a chain ID preserves the original bytes and cannot be signed', () {
    final tx = LegacyTxData.deserialize(legacy['sixFieldUnsigned']);
    expect(tx.network.chainId, 0);
    expect(tx.serialize(sig: false).toHex(), legacy['sixFieldUnsigned']);
    expect(tx.getMessageToSign().toHex(), legacy['sixFieldDigest']);
    expect(() => EthTxSigner(_authority, tx).sign(), throwsArgumentError);
    expect(tx.isSigned, isFalse);
    expect(tx.serialize().toHex(), legacy['sixFieldUnsigned']);
  });

  test('six-field Legacy uses the supplied chain ID for the EIP-155 payload and signature', () {
    final String raw = legacy['sixFieldUnsigned'];
    final tx = LegacyTxData.deserialize(raw, chainId: 1);
    expect(tx.serialize(sig: false).toHex(), legacy['unsigned']);
    expect(tx.getMessageToSign().toHex(), legacy['digest']);
    expect(EthTxSigner(_authority, tx).sign().serialize().toHex(), legacy['signed']);

    final alternate = legacy['alternateChain'];
    final other = LegacyTxData.deserialize(raw, chainId: alternate['chainId']);
    expect(other.serialize(sig: false).toHex(), alternate['unsigned']);
    expect(other.getMessageToSign().toHex(), alternate['digest']);
    expect(EthTxSigner(_authority, other).sign().serialize().toHex(), alternate['signed']);
  });

  test('Legacy rejects conflicting chain IDs and accepts hardware v in either form', () {
    final vector = vectors.first;
    for (final field in ['unsigned', 'signed']) {
      expect(() => LegacyTxData.deserialize(vector[field], chainId: 2), throwsFormatException);
    }
    final tx = LegacyTxData.deserialize(vector['signed']);
    for (final v in [0, 27, 37]) {
      expect(tx.txsMsg(v, tx.data.r!, tx.data.s!).toHex(), vector['signed']);
    }
    expect(() => tx.txsMsg(39, tx.data.r!, tx.data.s!), throwsArgumentError);
  });

  test('signer-only input preserves the effective nonce supplied by the app', () {
    final a = vectors[2]['authorization'];
    final auth = Eip7702Authorization(chainId: 1, address: a['address'], signerNonce: 128, signerAddress: a['authority']).sign(_key);
    expect(auth.signerNonce, 128);
    expect(auth.r, a['r']);
    expect(auth.s, a['s']);
  });

  test('a self-paid preview uses the same authorization nonce as the signed tuple', () {
    final tx = Eip7702TxData.deserialize(vectors[2]['unsigned']);
    final draft = Eip7702Authorization(
      chainId: 1,
      address: tx.authorization.address,
      signerNonce: tx.data.nonce,
      signerAddress: _authority.address,
      gasPayerAddress: _authority.address,
    );
    tx.authorization = draft;
    final preview = Eip7702TxData.deserialize(tx.serialize(sig: false).toHex());
    expect(preview.authorization.signerNonce, 128);
    expect(draft.signingPayload(), draft.sign(_key).signingPayload());
    expect(draft.signerNonce, 127);
  });

  test('self-paid nonce is checked against the outer transaction, and signing twice is refused', () {
    final tx = Eip7702TxData.deserialize(vectors[2]['unsigned']);
    expect(() => tx.authorization.sign(_key), throwsStateError);
    tx.data.nonce++;
    expect(() => EthTxSigner(_authority, tx).sign(), throwsArgumentError);
    expect(() => tx.signIng(_key), throwsArgumentError);
    expect(tx.isSigned, isFalse);
  });

  test('authorization signer and designated payer remain bound when signing and verifying', () {
    final tx = Eip7702TxData.deserialize(vectors[3]['unsigned']);
    tx.authorization.signerAddress = _authority.address;
    tx.authorization.gasPayerAddress = _sponsor.address;
    expect(() => EthTxSigner(_authority, tx).sign(), throwsArgumentError);
    final signer = EthTxSigner(_sponsor, tx);
    signer.sign();
    expect(signer.verify(), isTrue);
    tx.authorization.signerAddress = _sponsor.address;
    expect(signer.verify(), isFalse);
    expect(() => signer.sign(), throwsArgumentError);
    tx.authorization.signerAddress = _authority.address;
    tx.authorization.s = null;
    expect(signer.verify(), isFalse);
  });

  test('ambiguous or invalid signing context must not produce a signature', () {
    Eip7702Authorization draft({String? signer, String? payer, int nonce = 1}) => Eip7702Authorization(
      chainId: 1, address: _authority.address, signerNonce: nonce, signerAddress: signer, gasPayerAddress: payer,
    );
    for (final auth in [
      draft(),
      draft(payer: _sponsor.address),
      draft(signer: _authority.address, payer: ''),
      draft(signer: _sponsor.address),
      draft(signer: _authority.address, nonce: -1),
      draft(signer: _authority.address, payer: _authority.address, nonce: 0x7fffffffffffffff),
    ]) {
      expect(() => auth.sign(_key), throwsArgumentError);
    }
  });

  test('unsigned authorization placeholders can be previewed but never signed as an outer transaction', () {
    final input = _edit(vectors[2], (f) => f[9][0].replaceRange(3, 6, [[], [], []]));
    final tx = Eip7702TxData.deserialize(input);
    expect(tx.serialize(sig: false).toStr(), input);
    expect(tx.authorization.v, isNull);
    expect(() => EthTxSigner(_authority, tx).sign(), throwsStateError);
    expect(tx.isSigned, isFalse);
    expect(() => tx.signIng(_key), throwsStateError);
    expect(() => tx.txsMsg(0, BigInt.one, BigInt.two), throwsStateError);
  });
}
