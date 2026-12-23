import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto_wallet_util/transaction.dart';
import 'package:crypto_wallet_util/utils.dart';
import 'package:crypto_wallet_util/wallets.dart';
import 'package:test/test.dart';

class _InvalidSecondSignature extends SiaCoin {
  int calls = 0;

  @override
  String sign(String message) => ++calls == 2 ? base64.encode(Uint8List(63)) : super.sign(message);
}

// Exercise the two-slot write path independently of WASM startup. The real bridges are covered in sc_test.dart.
class _TwoInputBridge implements ScWasmBridge {
  _TwoInputBridge({this.secondKey, this.secondAddress, this.requiredSignatures = 1, this.secondTimelock = 0, this.secondParentId});

  final String? secondKey;
  final String? secondAddress;
  final int requiredSignatures;
  final int secondTimelock;
  final String? secondParentId;
  final placeholder = ('11' * 32).padRight(128, '0');
  int calls = 0;

  @override
  Future<ScWasmResult> processUnsignedTransaction(ScUnsignedTransaction unsignedTx) async {
    calls++;
    final wallet = SiaCoin.fromPrivateKey(Uint8List.fromList(List.filled(32, 5)));
    final key = dynamicToString(wallet.publicKey);
    return ScWasmResult.fromJson({
      'siacoinInputs': [
        for (var i = 0; i < 2; i++)
          {
            'parent': {
              'id': i == 0 ? 'aa' * 32 : secondParentId ?? 'bb' * 32,
              'siacoinOutput': {'address': i == 1 ? secondAddress ?? wallet.address : wallet.address},
            },
            'satisfiedPolicy': Map<String, dynamic>.unmodifiable({
              'policy': {
                'type': 'uc',
                'policy': {
                  'publicKeys': ['ed25519:${i == 1 ? secondKey ?? key : key}'],
                  'signaturesRequired': i == 1 ? requiredSignatures : 1,
                  'timelock': i == 1 ? secondTimelock : 0,
                },
              },
              'signatures': [placeholder],
            }),
          },
      ],
    });
  }
}

Future<ScTxData> _sc() => ScTransactionBuilder(wasmBridge: _TwoInputBridge()).build(ScUnsignedTransaction(minerFee: '1'));

const _scpRecipient = '0101010101010101010101010101010101010101010101010101010101010101f40ceaf86e57';

Map<String, dynamic> _unsignedScp() {
  final key = dynamicToString(SiaCoin.fromPrivateKey(Uint8List.fromList(List.filled(32, 5))).publicKey);
  final ids = ['01' * 32, '02' * 32];
  return {
    'siacoinInputs': [
      for (final id in ids)
        <String, dynamic>{
          'parentID': id,
          'unlockConditions': <String, dynamic>{'publicKeys': ['ed25519:$key'], 'signaturesRequired': 1},
        },
    ],
    'siacoinOutputs': [
      {'value': '7', 'unlockHash': _scpRecipient},
    ],
    'minerFees': ['1'],
    'transactionSignatures': [for (final id in ids) ScpTransactionSignature(parentID: id).toJson()],
  };
}

ScpTxData _fromRaw(Map<String, dynamic> raw) => ScpTxData.fromJson({
  'transaction_scp': raw,
  'to_sign': ScpSigHash.computeDigests(ScpUnsignedTransaction.fromJson(raw)),
});

void main() {
  final wallet = SiaCoin.fromPrivateKey(Uint8List.fromList(List.filled(32, 5)));
  test('SC uses one bridge result for signing and verification and handles immutable policies', () async {
    final bridge = _TwoInputBridge();
    final data = await ScTransactionBuilder(wasmBridge: bridge).build(ScUnsignedTransaction(minerFee: '1'));
    final signer = ScTxSigner(wallet, data)..sign();
    expect(signer.verify(), isTrue);
    expect(data.toBroadcast(), isNotEmpty);
    expect(bridge.calls, 1);
  });

  test('SC checks every parent ID and input policy before signing or accepting genuine external signatures', () async {
    final signer = _InvalidSecondSignature()..initFromPrivateKey(Uint8List.fromList(List.filled(32, 5)));
    final other = SiaCoin.fromPrivateKey(Uint8List.fromList(List.filled(32, 9)));
    for (final bridge in [
      _TwoInputBridge(secondKey: 'ab' * 32),
      _TwoInputBridge(requiredSignatures: 2),
      _TwoInputBridge(secondAddress: other.address),
      _TwoInputBridge(secondTimelock: 5),
      _TwoInputBridge(secondParentId: 'aa' * 32),
      _TwoInputBridge(secondParentId: '00' * 32),
    ]) {
      final tx = await ScTransactionBuilder(wasmBridge: bridge).build(ScUnsignedTransaction(minerFee: '1'));
      final signatures = tx.toSign.map((digest) => base64.decode(wallet.sign(digest))).toList();
      final original = jsonEncode(tx.toJson());
      expect(ScTxSigner(signer, tx).sign, throwsStateError);
      expect(signer.calls, 0);
      expect(() => tx.applySignatures(wallet.publicKey, signatures), throwsStateError);
      expect(jsonEncode(tx.toJson()), original);
      expect(tx.isSigned, isFalse);
      expect(tx.toBroadcast(), isEmpty);
    }
  });

  test('SCP rejects duplicate timelock aliases during normalization for every input and signature slot', () {
    for (final value in [0, 5]) {
      final input = _unsignedScp();
      input['siacoinInputs'][1]['unlockConditions'].addAll({'timelock': 0, 'timeLock': value});
      final slot = _unsignedScp();
      slot['transactionSignatures'][1].addAll({'timeLock': value, 'timelock': 0});
      for (final raw in [input, slot]) {
        expect(() => ScpUnsignedTransaction.normalizeFields(raw), throwsFormatException);
        expect(() => ScpTxData.fromUnsigned(raw), throwsFormatException);
      }
    }
  });

  test('SCP rejects input timelocks outside the unsigned 32-bit range before signing or restoring', () {
    for (final field in ['timelock', 'timeLock']) {
      for (final value in [-1, 0x100000000]) {
        final raw = _unsignedScp();
        raw['siacoinInputs'][1]['unlockConditions'][field] = value;
        expect(() => ScpTxData.fromUnsigned(raw), throwsFormatException);
        final restored = _fromRaw(_unsignedScp());
        restored.transaction['siacoinInputs'][1]['unlockConditions'][field] = value;
        final signatures = restored.toSign.map((digest) => base64.decode(wallet.sign(digest))).toList();
        expect(() => restored.applySignatures(wallet.publicKey, signatures), throwsFormatException);
        expect(restored.isSigned, isFalse);
        expect(restored.toBroadcast(), isEmpty);
      }
    }
  });

  test('SCP checks typed transaction inputs and outputs before digest computation', () {
    final tx = ScpUnsignedTransaction.fromJson(_unsignedScp());
    final original = tx.siacoinInputs.last;
    tx.siacoinInputs.last = ScpSiacoinInput(parentID: original.parentID, unlockConditions: ScpUnlockConditions(timelock: 0x100000000));
    expect(() => ScpSigHash.computeDigests(tx), throwsFormatException);
    tx.siacoinInputs.last = original;
    tx.siacoinOutputs.add(ScpSiacoinOutput(value: '1', unlockHash: 'aa' * 32));
    expect(() => ScpSigHash.computeDigests(tx), throwsFormatException);
    tx.siacoinOutputs.clear();
    expect(() => ScpSigHash.computeDigests(tx), throwsFormatException);
  });

  test('SCP preserves supported timelocks and uppercase output addresses', () {
    final standard = ScpTxData.fromUnsigned(_unsignedScp());
    for (final value in [0, 2, 0xffffffff]) {
      final raw = _unsignedScp();
      raw['siacoinInputs'][1]['unlockConditions']['timeLock'] = value;
      final tx = ScpTxData.fromUnsigned(raw);
      expect(tx.toSign, value == 0 ? equals(standard.toSign) : isNot(equals(standard.toSign)));
      expect((ScpTxSigner(wallet, tx)..sign()).verify(), isTrue);
      expect(tx.transaction['siacoinInputs'][1]['unlockConditions']['timeLock'], value);
    }
    final raw = _unsignedScp();
    raw['siacoinOutputs'][0]['unlockHash'] = wallet.address.toUpperCase();
    final tx = ScpTxData.fromUnsigned(raw);
    expect((ScpTxSigner(wallet, tx)..sign()).verify(), isTrue);
  });

  test('SCP rejects absent outputs and malformed addresses including a bad second output', () {
    final original = _unsignedScp();
    for (final raw in [
      _unsignedScp()..remove('siacoinOutputs'),
      _unsignedScp()..['siacoinOutputs'] = [],
      for (final address in ['aa' * 32, 'aa' * 39, 'gg' * 38])
        _unsignedScp()..['siacoinOutputs'] = [...original['siacoinOutputs'], {'value': '1', 'unlockhash': address}],
    ]) {
      expect(() => ScpTxData.fromUnsigned(raw), throwsFormatException);
      expect(() => ScpTxData.fromJson({'transaction_scp': raw, 'to_sign': []}), throwsFormatException);
    }
  });

  test('SCP uses the same fields for hashing, JSON restoration and signature writes', () {
    final canonical = _unsignedScp()..['arbitraryData'] = [base64.encode([1, 2, 3])];
    final expected = ScpTxData.fromUnsigned(canonical);
    final lower = {for (final entry in canonical.entries) entry.key.toLowerCase(): entry.value};
    lower['siacoinoutputs'] = [{'value': '7', 'unlockhash': _scpRecipient}];
    final original = jsonEncode(lower);
    expect(ScpSigHash.computeDigests(ScpUnsignedTransaction.fromJson(lower)), expected.toSign);
    final restored = ScpTxData.fromJson({'transaction_scp': lower, 'to_sign': expected.toSign});
    for (final tx in [ScpTxData.fromUnsigned(lower), restored]) {
      expect(tx.transaction, canonical);
      expect(tx.toSign, expected.toSign);
      final signatures = tx.toSign.map((digest) => base64.decode(wallet.sign(digest))).toList();
      tx.applySignatures(wallet.publicKey, signatures);
      expect(ScpTxSigner(wallet, tx).verify(), isTrue);
      final result = tx.toBroadcast()['data'];
      expect(result['minerFees'], canonical['minerFees']);
      expect(result['siacoinOutputs'], canonical['siacoinOutputs']);
      expect(result['arbitraryData'], canonical['arbitraryData']);
    }
    expect(jsonEncode(lower), original);
  });

  test('SCP rejects ambiguous, unknown and unsupported fields before signing', () {
    for (final invalid in [
      _unsignedScp()..['minerfees'] = ['2'],
      _unsignedScp()..['unknown'] = [],
      _unsignedScp()..['siacoinOutputs'] = [{'value': '1', 'unlockHash': _scpRecipient, 'unlockhash': wallet.address}],
    ]) {
      expect(() => ScpTxData.fromUnsigned(invalid), throwsFormatException);
      expect(() => ScpTxData.fromJson({'transaction_scp': invalid}), throwsFormatException);
    }
  });

  test('SCP rejects nested fields that would be retained on the wire but ignored by the digest', () {
    final unknownInput = _unsignedScp();
    unknownInput['siacoinInputs'][0]['parentid'] = 'ff' * 32;
    final duplicateLock = _unsignedScp();
    duplicateLock['siacoinInputs'][0]['unlockConditions'].addAll({'timelock': 0, 'timeLock': 1});
    final unknownSlot = _unsignedScp();
    unknownSlot['transactionSignatures'][0]['publickeyindex'] = 1;
    final unsupportedCoverage = _unsignedScp();
    unsupportedCoverage['transactionSignatures'][0]['coveredFields']['transactionSignatures'] = [0];
    for (final raw in [unknownInput, duplicateLock, unknownSlot, unsupportedCoverage]) {
      expect(() => ScpTxData.fromUnsigned(raw), throwsFormatException);
    }
  });

  test('SCP validates slots against inputs even when the wire and model agree', () {
    for (final scenario in ['missing parent', 'index', 'duplicate', 'missing slot', 'wrong account', 'empty inputs']) {
      final raw = _unsignedScp();
      final slots = raw['transactionSignatures'] as List;
      final inputs = raw['siacoinInputs'] as List;
      if (scenario == 'missing parent') slots.first['parentID'] = 'ff' * 32;
      if (scenario == 'index') slots.first['publicKeyIndex'] = 1;
      if (scenario == 'duplicate') slots.last = Map<String, dynamic>.from(slots.first);
      if (scenario == 'missing slot') slots.removeLast();
      if (scenario == 'wrong account') inputs.last['unlockConditions']['publicKeys'] = ['ed25519:${'ff' * 32}'];
      if (scenario == 'empty inputs') inputs.clear();
      final tx = _fromRaw(raw);
      expect(ScpTxSigner(wallet, tx).sign, throwsStateError, reason: scenario);
      expect(tx.isSigned, isFalse);
      expect(tx.transactionSignatures.every((e) => e.signature.isEmpty), isTrue);
    }
  });

  test('SCP resolves nonzero key indices and optional hex prefixes without assuming one slot per input position', () {
    final raw = _unsignedScp();
    final keys = raw['siacoinInputs'][1]['unlockConditions']['publicKeys'] as List;
    keys.insert(0, 'ed25519:${'ab' * 32}');
    keys[1] = (keys[1] as String).replaceFirst('ed25519:', 'ed25519:0x');
    final slot = raw['transactionSignatures'][1];
    slot['publicKeyIndex'] = 1;
    slot['parentID'] = '0x${slot['parentID']}';
    final tx = ScpTxData.fromUnsigned(raw, publicKey: wallet.publicKey);
    expect((ScpTxSigner(wallet, tx)..sign()).verify(), isTrue);
  });

  test('SCP rejects unsupported non-empty fields omitted from the signing digest', () {
    for (final field in ['fileContracts', 'filecontracts']) {
      final extra = _unsignedScp()..[field] = [<String, dynamic>{}];
      expect(() => ScpTxData.fromUnsigned(extra), throwsStateError);
      final restored = _fromRaw(_unsignedScp())..transaction[field] = [<String, dynamic>{}];
      expect(ScpTxSigner(wallet, restored).sign, throwsStateError);
    }
  });

  test('SCP rejects nonzero signature timelocks before digest computation and signing', () {
    final expected = ScpTxData.fromUnsigned(_unsignedScp()).toSign;
    for (final field in ['timelock', 'timeLock']) {
      final raw = _unsignedScp();
      final slot = raw['transactionSignatures'][1];
      slot[field] = 0;
      expect(ScpSigHash.computeDigests(ScpUnsignedTransaction.fromJson(raw)), expected);
      final restored = _fromRaw(raw);
      expect((ScpTxSigner(wallet, ScpTxData.fromUnsigned(raw))..sign()).verify(), isTrue);

      slot[field] = 5;
      expect(() => ScpUnsignedTransaction.normalizeFields(raw), throwsStateError);
      expect(() => ScpSigHash.computeDigests(ScpUnsignedTransaction.fromJson(raw)), throwsStateError);
      expect(() => ScpTransactionSignature.fromJson(slot), throwsStateError);
      expect(() => ScpTxData.fromUnsigned(raw), throwsStateError);
      expect(() => ScpTxData.fromJson({'transaction_scp': raw, 'to_sign': expected}), throwsStateError);

      restored.transaction['transactionSignatures'][1][field] = 5;
      expect(ScpTxSigner(wallet, restored).sign, throwsStateError);
      expect(restored.isSigned, isFalse);
    }
  });

  test('external writes verify the entire batch before replacing any SC or SCP entry', () async {
    final sc = await _sc();
    final scp = ScpTxData.fromUnsigned(_unsignedScp());
    for (final data in [sc, scp]) {
      final digests = data is ScTxData ? data.toSign : (data as ScpTxData).toSign;
      final signatures = digests.map((digest) => base64.decode(wallet.sign(digest))).toList();
      signatures.last[0] ^= 1;
      final before = jsonEncode(data.toJson());
      expect(
        () => data is ScTxData
            ? data.applySignatures(wallet.publicKey, signatures)
            : (data as ScpTxData).applySignatures(wallet.publicKey, signatures),
        throwsFormatException,
      );
      expect(jsonEncode(data.toJson()), before);
      expect(data.toBroadcast(), isEmpty);
      expect(data.isSigned, isFalse);
    }
  });

  test('SCP resolves reordered slots by parent and checks the original transaction after signing', () {
    final raw = _unsignedScp();
    raw['transactionSignatures'] = (raw['transactionSignatures'] as List).reversed.toList();
    final tx = _fromRaw(raw);
    final signer = ScpTxSigner(wallet, tx)..sign();
    expect(signer.verify(), isTrue);
    tx.transaction['minerFees'][0] = '2';
    expect(signer.verify(), isFalse);
    expect(tx.toBroadcast(), isEmpty);
  });

  test('SCP exports independent copies of the verified transaction including nested fields', () {
    final tx = ScpTxData.fromUnsigned(_unsignedScp());
    final signer = ScpTxSigner(wallet, tx)..sign();
    final first = tx.toBroadcast()['data'];
    final second = tx.toBroadcast()['data'];
    final signed = jsonEncode(tx.transaction);

    first['transactionSignatures'][1]['signature'] = '';
    first['siacoinOutputs'][0]['value'] = '9';
    expect(jsonEncode(tx.transaction), signed);
    expect(signer.verify(), isTrue);
    expect(jsonEncode(second), signed);

    tx.transaction['minerFees'][0] = '2';
    expect(jsonEncode(second), signed);
    expect(signer.verify(), isFalse);
    expect(tx.toBroadcast(), isEmpty);
  });

  test('SCP rejects a same-length replacement digest and a changed fee before signing', () {
    for (final changeFee in [false, true]) {
      final tx = _fromRaw(_unsignedScp());
      if (changeFee) {
        tx.transaction['minerFees'][0] = '2';
      } else {
        tx.toSign[1] = 'ff' * 32;
      }
      expect(ScpTxSigner(wallet, tx).sign, throwsStateError);
      expect(tx.isSigned, isFalse);
    }
  });

  test('SCP takes ownership of immutable slots and isolates a direct JSON round trip', () {
    final raw = _unsignedScp();
    final slots = raw['transactionSignatures'] as List;
    slots[1] = Map<String, dynamic>.unmodifiable(slots[1]);
    final source = _fromRaw(raw);
    final copy = ScpTxData.fromJson(source.toJson());
    final signer = ScpTxSigner(wallet, copy)..sign();
    expect(signer.verify(), isTrue);
    expect(source.transaction['transactionSignatures'][0]['signature'], isNull);
    expect(slots.first['signature'], isNull);
    expect(source.transactionSignatures.every((entry) => entry.signature.isEmpty), isTrue);
  });

  test('SCP restores both signature slots and their metadata across unsigned and signed JSON', () {
    ScpTxData roundTrip(ScpTxData data) => ScpTxData.fromJson(jsonDecode(jsonEncode(data.toJson())));
    final source = _fromRaw(_unsignedScp());
    final restored = roundTrip(source);
    expect(restored.transactionSignatures.map((e) => e.toJson()), source.transaction['transactionSignatures']);
    final signer = ScpTxSigner(wallet, restored)..sign();
    expect(signer.verify(), isTrue);
    final signed = roundTrip(restored);
    expect(signed.transactionSignatures.map((e) => e.toJson()), restored.toBroadcast()['data']['transactionSignatures']);
    expect(signed.transactionSignatures.map((e) => e.signature), restored.toSign.map(wallet.sign));
    expect(signed.isSigned, isFalse);
  });

  test('SC rejects empty inputs on signing and verification', () {
    final data = ScTxData(transaction: {'siacoinInputs': []}, toSign: []);
    final signer = ScTxSigner(wallet, data);
    expect(signer.sign, throwsStateError);
    expect(data.isSigned, isFalse);
    data.isSigned = true;
    expect(signer.verify(), isFalse);
  });

  test('SCP rejects empty inputs on signing and verification', () {
    for (final data in [
      ScpTxData(transaction: _unsignedScp()..['siacoinInputs'] = [], toSign: []),
      _fromRaw(_unsignedScp())..transaction['siacoinInputs'] = [],
      _fromRaw(_unsignedScp())..transaction['siacoinInputs'] = [null],
      _fromRaw(_unsignedScp())..transaction['siacoinInputs'] = [{}],
      _fromRaw(_unsignedScp())..transaction['siacoinInputs'] = [{'parentID': ''}],
    ]) {
      final signer = ScpTxSigner(wallet, data);
      expect(signer.sign, throwsStateError);
      expect(data.isSigned, isFalse);
      data.isSigned = true;
      expect(signer.verify(), isFalse);
    }
  });

  test('SC and SCP reject a missing digest before writing any signature', () async {
    final sc = await _sc()..toSign[1] = '';
    final scp = _fromRaw(_unsignedScp())..toSign[1] = '';
    expect(ScTxSigner(wallet, sc).sign, throwsFormatException);
    expect(ScpTxSigner(wallet, scp).sign, throwsFormatException);
    expect(sc.transaction['siacoinInputs'][0]['satisfiedPolicy']['signatures'], [_TwoInputBridge().placeholder]);
    expect(scp.transactionSignatures.first.signature, isEmpty);
    expect(scp.transaction['transactionSignatures'][0]['signature'], isNull);
  });

  test('SC and SCP do not accept a hex-signing wallet in the base64 signing path', () async {
    final wrongWallet = IcpCoin.fromPrivateKey(Uint8List.fromList(List.filled(32, 5)), null, IcpWalletType.stoic);
    final sc = await _sc();
    final scp = _fromRaw(_unsignedScp());
    expect(ScTxSigner(wrongWallet, sc).sign, throwsArgumentError);
    expect(ScpTxSigner(wrongWallet, scp).sign, throwsArgumentError);
    expect(sc.isSigned, isFalse);
    expect(scp.isSigned, isFalse);
    ScTxSigner(wallet, sc).sign();
    ScpTxSigner(wallet, scp).sign();
    expect(ScTxSigner(wrongWallet, sc).verify(), isFalse);
    expect(ScpTxSigner(wrongWallet, scp).verify(), isFalse);
  });

  test('SC and SCP reject an invalid second signature before changing the first slot', () async {
    final broken = _InvalidSecondSignature()..initFromPrivateKey(Uint8List.fromList(List.filled(32, 5)));
    final sc = await _sc();
    final scp = _fromRaw(_unsignedScp());
    expect(ScTxSigner(broken, sc).sign, throwsFormatException);
    broken.calls = 0;
    expect(ScpTxSigner(broken, scp).sign, throwsFormatException);
    expect(sc.transaction['siacoinInputs'][0]['satisfiedPolicy']['signatures'], [_TwoInputBridge().placeholder]);
    expect(scp.transactionSignatures.first.signature, isEmpty);
    expect(scp.transaction['transactionSignatures'][0]['signature'], isNull);
    expect(sc.isSigned || scp.isSigned, isFalse);
  });

  test('SC and SCP reject a malformed second slot before writing signatures', () async {
    final sc = await _sc();
    final scp = _fromRaw(_unsignedScp());
    sc.transaction['siacoinInputs'][1].remove('satisfiedPolicy');
    scp.transaction['transactionSignatures'][1]['parentID'] = '00' * 32;
    expect(ScTxSigner(wallet, sc).sign, throwsStateError);
    expect(ScpTxSigner(wallet, scp).sign, throwsStateError);
    expect(sc.transaction['siacoinInputs'][0]['satisfiedPolicy']['signatures'], [_TwoInputBridge().placeholder]);
    expect(scp.transactionSignatures.first.signature, isEmpty);
  });

  test('SC and SCP reject inconsistent first-signature summaries', () async {
    final sc = await _sc();
    final scp = _fromRaw(_unsignedScp());
    final scSigner = ScTxSigner(wallet, sc)..sign();
    final scpSigner = ScpTxSigner(wallet, scp)..sign();
    sc.message = 'ff' * 32;
    scp.signature = scp.transactionSignatures.last.signature;
    expect(scSigner.verify(), isFalse);
    expect(scpSigner.verify(), isFalse);
  });

  test('SCP rejects mismatched wire slots before writing the first signature', () {
    final data = _fromRaw(_unsignedScp());
    final slots = data.transaction['transactionSignatures'] as List;
    slots.removeLast();
    expect(ScpTxSigner(wallet, data).sign, throwsStateError);
    expect(data.isSigned, isFalse);
    expect(data.transactionSignatures.first.signature, isEmpty);
    expect(slots.first['signature'], isNull);
  });

  test('SCP verifies the exact signature and metadata sent for the second slot', () {
    final data = _fromRaw(_unsignedScp());
    final signer = ScpTxSigner(wallet, data)..sign();
    expect(signer.verify(), isTrue);
    final slots = data.transaction['transactionSignatures'] as List;
    final second = slots.last as Map;
    final signature = second['signature'];
    second['signature'] = slots.first['signature'];
    expect(signer.verify(), isFalse);
    second['signature'] = signature;
    second['publicKeyIndex'] = 1;
    expect(signer.verify(), isFalse);
  });

  test('SC verifies exactly one complete hex signature per input', () async {
    final data = await _sc();
    final signer = ScTxSigner(wallet, data)..sign();
    expect(signer.verify(), isTrue);
    final policy = data.transaction['siacoinInputs'][1]['satisfiedPolicy'] as Map;
    final signature = policy['signatures'].single as String;
    for (final invalid in [[signature, signature], ['${signature}00'], ['zz' * 64], [], [null]]) {
      policy['signatures'] = invalid;
      expect(signer.verify(), isFalse);
    }
  });

  test('SCP malformed base64 or extra signature bytes fail verification', () {
    final data = _fromRaw(_unsignedScp());
    final signer = ScpTxSigner(wallet, data)..sign();
    final entry = data.transactionSignatures.last;
    final extra = base64.encode([...base64.decode(entry.signature), 0]);
    for (final value in [extra, '%%%', entry.signature.replaceAll('=', ''), entry.signature.replaceAll('=', '%3D')]) {
      data.transaction['transactionSignatures'][1]['signature'] = value;
      data.transactionSignatures[1] = ScpTransactionSignature(
        parentID: entry.parentID,
        publicKeyIndex: entry.publicKeyIndex,
        coveredFields: entry.coveredFields,
        signature: value,
      );
      expect(signer.verify(), isFalse);
    }
  });
}
