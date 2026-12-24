import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:bs58check/bs58check.dart' show base58;
import 'package:crypto_wallet_util/crypto_utils.dart';
import 'package:test/test.dart';

class _InvalidAlphReply extends AlphCoin {
  @override
  String sign(String message) => '11' * 64;
}

class _DuringAlphSign extends AlphCoin {
  _DuringAlphSign(this.onSign);
  final void Function() onSign;

  @override
  String sign(String message) {
    onSign();
    return super.sign(message);
  }
}

void main() {
  final fixture = jsonDecode(File('test/transaction/data/alph.json').readAsStringSync());
  final wallet = AlphCoin.fromPrivateKey(List<int>.filled(32, 1));

  // Synthetic public key and output. Expected ID and addresses computed with Python hashlib and Base58.
  const publicKey = '0279be667ef9dcbbac55a06295ce870b07029bfcdb2dce28d959f2815b16f81798';
  const sender = '13nr2XuF1VYfEgBLsXBQFrZcfzNvACP8cDz5CdAwk6BUz';
  const recipient = '14Ss5JMkXAD9Z7cktFEdrqeMuT6jGMF1pVozTyPHZ6zT4';
  final payment = AlphTxData(
    unsignedTx: '00000080007530c1174876e80001ae31075b${'42' * 32}00${publicKey}01c40de0b6b3a764000000${'33' * 32}${'00' * 10}',
    txId: '11af4e7d654ff6cf8f4c70be17bfdd2b7aa5b5bf592e02af7db49d6973fcd2a4',
  );

  group('AlphTxSigner.forTransfer', () {
    final owner = AlphCoin.fromPrivateKey([...List.filled(31, 0), 1]);
    final amount = BigInt.from(10).pow(18);
    final fee = BigInt.from(3000000000000000);
    AlphTxData fresh() => AlphTxData(unsignedTx: payment.unsignedTx, txId: payment.txId);
    AlphTransfer approval({int network = 0, String? from, String? to, BigInt? value, BigInt? cost, BigInt? limit, String? token}) =>
        AlphTransfer(
          networkId: network, sender: from ?? sender, recipient: to ?? recipient,
          amount: value ?? amount, fee: cost ?? fee, maximumDebit: limit, tokenId: token,
        );

    test('ordinary and sweep payments keep the original signature and exact approved amount', () {
      final original = AlphTxSigner(owner, fresh()).sign().toBroadcast();
      for (final limit in [null, amount + fee, amount + fee + BigInt.one]) {
        final signer = AlphTxSigner.forTransfer(owner, fresh(), transfer: approval(limit: limit));
        expect(signer.checkTxData(), isTrue);
        expect(signer.sign().toBroadcast(), original);
        expect(signer.verify(), isTrue);
        expect(AlphTxSigner.forTransfer(owner, signer.txData, transfer: approval(to: sender)).verify(), isFalse);
      }
    });

    test('rejects mismatched payment facts before signing, including a sweep below the cap', () {
      for (final context in [
        approval(network: 1), approval(from: recipient), approval(to: sender), approval(value: amount + BigInt.one),
        approval(cost: fee + BigInt.one), approval(token: '11' * 32), approval(limit: amount + fee - BigInt.one),
        approval(limit: amount + fee, value: amount - BigInt.one), approval(limit: amount + fee, token: '11' * 32),
      ]) {
        final tx = fresh();
        final signer = AlphTxSigner.forTransfer(owner, tx, transfer: context);
        expect(signer.checkTxData(), isFalse);
        expect(signer.sign, throwsFormatException);
        expect(tx.isSigned, isFalse);
        expect(tx.toBroadcast(), isEmpty);
      }
      expect(AlphTxSigner.forTransfer(wallet, fresh(), transfer: approval()).sign, throwsFormatException);
    });

    test('a token payment requires the confirmed token ID and quantity', () {
      // One token output with 0.001 ALPH and seven units. ID computed independently with Python hashlib.
      final id = 'aa' * 32;
      final tx = AlphTxData(
        unsignedTx: '00000080007530c1174876e80001ae31075b${'42' * 32}00${publicKey}01'
            'c3038d7ea4c6800000${'33' * 32}${'00' * 8}01${id}0700',
        txId: 'a3d6a75f572e84707719521501aac8e1ac72bb1335b5493597320fe381a8489c',
      );
      final units = BigInt.from(7);
      expect(AlphTxSigner.forTransfer(owner, tx, transfer: approval(token: 'bb' * 32, value: units)).sign, throwsFormatException);
      expect(AlphTxSigner.forTransfer(owner, tx, transfer: approval(token: id, value: BigInt.one)).sign, throwsFormatException);
      expect(tx.isSigned, isFalse);
      final signer = AlphTxSigner.forTransfer(owner, tx, transfer: approval(token: id, value: units))..sign();
      expect(signer.verify(), isTrue);
      expect(tx.toBroadcast(), isNotEmpty);
    });

    test('does not commit a signature if the raw transaction changes during signing', () {
      final tx = fresh();
      final signer = _DuringAlphSign(() => tx.unsignedTx += '00')..initFromPrivateKey(owner.privateKey);
      expect(AlphTxSigner.forTransfer(signer, tx, transfer: approval()).sign, throwsStateError);
      expect(tx.signature, isEmpty);
      expect(tx.isSigned, isFalse);
      expect(tx.toBroadcast(), isEmpty);
    });
  });

  test('decoding enforces the caller network without hardcoding mainnet', () {
    for (final network in [0, 1, 2]) {
      final bytes = payment.checkedBytes()..[1] = network;
      expect(AlphDecodedTx.decode(bytes, expectedNetworkId: network).networkId, network);
      expect(() => AlphDecodedTx.decode(bytes, expectedNetworkId: network + 1), throwsFormatException);
    }
  });

  test('cold signing validates the source and fee without a separate fee quote', () {
    final bytes = payment.checkedBytes();
    final decoded = AlphDecodedTx.decode(bytes);
    decoded.checkSourceAndFee(sender: sender);
    expect(() => decoded.checkSourceAndFee(sender: recipient), throwsFormatException);
    expect(() => decoded.checkSourceAndFee(sender: sender, expectedFee: decoded.fee + BigInt.one), throwsFormatException);
    // The input count is at byte 13 and the output count is at byte 84.
    for (final invalid in [
      Uint8List.fromList(bytes)..[17] ^= 2,
      Uint8List.fromList([...bytes.take(13), 0, ...bytes.skip(84)]),
      Uint8List.fromList([...bytes.take(84), 0]),
      Uint8List.fromList([...bytes.take(3), 0, ...bytes.skip(7)]),
    ]) {
      final tx = AlphDecodedTx.decode(invalid);
      expect(() => tx.checkSourceAndFee(sender: sender), throwsFormatException);
    }
  });

  test('independent P2PKH payment binds input group, recipient, amount and fee', () {
    final bytes = payment.checkedBytes();
    final decoded = AlphDecodedTx.decode(bytes);
    final amount = BigInt.from(10).pow(18);
    final fee = BigInt.from(3000000000000000);
    AlphDecodedOutput check(AlphDecodedTx value) => value.checkTransfer(
      sender: sender, recipient: recipient, amount: amount, expectedFee: fee,
    );
    AlphDecodedOutput checkMax(AlphDecodedTx value, {BigInt? limit, String? to, BigInt? networkFee}) => value.checkMaxTransfer(
      sender: sender, recipient: to ?? recipient, maximumDebit: limit ?? amount + fee, expectedFee: networkFee ?? fee,
    );
    expect(check(decoded).address, recipient);
    expect(checkMax(decoded).attoAlphAmount, amount);
    expect(checkMax(decoded, limit: amount + fee + BigInt.one).attoAlphAmount, amount);
    expect(() => checkMax(decoded, limit: amount + fee - BigInt.one), throwsFormatException);
    expect(() => checkMax(decoded, to: sender), throwsFormatException);
    expect(() => checkMax(decoded, networkFee: fee + BigInt.one), throwsFormatException);
    final tokenOutput = Uint8List.fromList([...bytes.take(bytes.length - 2), 1, ...List.filled(32, 1), 1, 0]);
    expect(() => checkMax(AlphDecodedTx.decode(tokenOutput)), throwsFormatException);
    expect(decoded.inputAddresses, [sender]);
    expect(decoded.fee, fee);
    expect(() => AlphDecodedTx.decode(bytes, expectedPublicKey: Uint8List(33)), throwsFormatException);
    final otherGroup = Uint8List.fromList(bytes)..[17] ^= 2;
    expect(() => check(AlphDecodedTx.decode(otherGroup)), throwsFormatException);
    expect(() => checkMax(AlphDecodedTx.decode(otherGroup)), throwsFormatException);
    final additionalOutput = Uint8List.fromList([...bytes, ...bytes.sublist(85)])..[84] = 2;
    expect(() => check(AlphDecodedTx.decode(additionalOutput)), throwsFormatException);
    expect(() => checkMax(AlphDecodedTx.decode(additionalOutput)), throwsFormatException);
    // A normal payment may have change. A sweep must have only the requested destination.
    final change = Uint8List.fromList(bytes.sublist(85));
    change.setRange(change.length - 43, change.length - 10, base58.decode(sender));
    final withChange = AlphDecodedTx.decode(Uint8List.fromList([...bytes, ...change])..[84] = 2);
    expect(check(withChange).address, recipient);
    expect(() => checkMax(withChange), throwsFormatException);
  });

  test('ALPH rejects a KAS wallet even with the same public key', () {
    final key = [...List.filled(31, 0), 1];
    final alph = AlphCoin.fromPrivateKey(key);
    final kas = KasCoin.fromPrivateKey(key, WalletSetting(bip44Path: '', prefix: KAS_PREFIX));
    expect(alph.address, sender);
    expect(kas.publicKey, alph.publicKey);
    final tx = AlphTxData(unsignedTx: payment.unsignedTx, txId: payment.txId);
    final before = tx.toJson();
    final wrongSigner = AlphTxSigner(kas, tx);
    expect(wrongSigner.checkTxData(), isFalse);
    expect(wrongSigner.sign, throwsArgumentError);
    expect(tx.toJson(), before);
    expect(tx.message, isEmpty);
    expect(tx.isSigned, isFalse);
    expect(tx.toBroadcast(), isEmpty);

    final signer = AlphTxSigner(alph, tx);
    expect(signer.checkTxData(), isTrue);
    signer.sign();
    expect(signer.verify(), isTrue);
    expect(wrongSigner.verify(), isFalse);
    expect(tx.toBroadcast(), isNotEmpty);
  });

  test('ALPH decodes the actual token output and requires exactly 0.001 ALPH in dust', () {
    final header = payment.checkedBytes().take(85);
    final dust = BigInt.from(10).pow(15);
    for (final delta in [-1, 0, 1]) {
      final attached = dust + BigInt.from(delta);
      final bytes = ByteData(8)..setUint64(0, attached.toInt());
      final tx = AlphDecodedTx.decode(Uint8List.fromList([
        ...header, 0xc3, ...bytes.buffer.asUint8List(1), // Compact U256 with seven payload bytes.
        ...base58.decode(recipient), ...List.filled(8, 0), 1, ...List.filled(32, 0xaa), 7, 0,
      ]));
      expect(tx.outputs.single.attoAlphAmount, attached);
      AlphDecodedOutput check() => tx.checkTransfer(
        sender: sender, recipient: recipient, amount: BigInt.from(7), expectedFee: BigInt.from(3000000000000000), tokenId: 'aa' * 32,
      );
      if (delta == 0) {
        expect(check().attoAlphAmount, dust);
      } else {
        expect(check, throwsFormatException);
      }
    }
  });

  test('ALPH cannot commit an unverified signature through the public model', () {
    final tx = AlphTxData(unsignedTx: payment.unsignedTx, txId: payment.txId);
    final before = tx.toJson();
    // Dynamic dispatch exercises the former public API without requiring it at compile time.
    expect(() => (tx as dynamic).setSignature('00' * 64), throwsA(isA<NoSuchMethodError>()));
    expect(tx.toJson(), before);
    expect(tx.message, isEmpty);
    expect(tx.isSigned, isFalse);
    expect(tx.toBroadcast(), isEmpty);

    // The legacy mutable fields alone must never authorize export.
    tx.signature = '00' * 64;
    tx.message = tx.txId;
    tx.isSigned = true;
    expect(tx.toBroadcast(), isEmpty);
  });

  test('a well-formed but invalid signature is never committed', () {
    final tx = AlphTxData.fromJson(fixture);
    final wallet = _InvalidAlphReply()..initFromPrivateKey(Uint8List.fromList(List.filled(32, 1)));
    final before = tx.toJson();
    expect(AlphTxSigner(wallet, tx).sign, throwsFormatException);
    expect(tx.toJson(), before);
    expect(tx.message, isEmpty);
    expect(tx.isSigned, isFalse);
    expect(tx.toBroadcast(), isEmpty);
  });

  test('rejects a different digest before signing', () {
    final tx = AlphTxData.fromJson(fixture)..txId = '00' * 32;
    final signer = AlphTxSigner(wallet, tx);
    expect(signer.checkTxData(), isFalse);
    expect(signer.sign, throwsFormatException);
    expect(tx.toBroadcast(), isEmpty);
  });

  test('strict transfer decoding checks the original ID, all bytes and signature width', () {
    final tx = AlphTxData.fromJson(fixture);
    final bytes = tx.checkedBytes();
    final decoded = AlphDecodedTx.decode(bytes);
    expect(decoded.inputAddresses, hasLength(1));
    expect(decoded.outputs, hasLength(2));
    expect(() => AlphDecodedTx.decode(bytes.sublist(0, bytes.length - 1)), throwsFormatException);
    expect(() => AlphDecodedTx.decode(Uint8List.fromList([...bytes, 0])), throwsFormatException);
    final signer = AlphTxSigner(wallet, tx);
    signer.sign();
    tx.signature += '00';
    expect(signer.verify(), isFalse);
    expect(tx.toBroadcast(), isEmpty);
  });

  test('verification and broadcast bind the original bytes', () {
    final tx = AlphTxData.fromJson(fixture);
    final signer = AlphTxSigner(wallet, tx);
    signer.sign();
    expect(signer.verify(), isTrue);
    tx.unsignedTx += '00';
    expect(signer.verify(), isFalse);
    expect(tx.toBroadcast(), isEmpty);
  });
}
