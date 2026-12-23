import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:convert/convert.dart';
import 'package:crypto_wallet_util/src/wallets/icp.dart';
import 'package:crypto_wallet_util/src/wallets/near.dart';
import 'package:crypto_wallet_util/transaction.dart';
import 'package:test/test.dart';

void main() {
  // Independently encoded with @dfinity/candid and @dfinity/agent. All accounts are synthetic.
  final vectors = jsonDecode(File('test/transaction/data/icp.json').readAsStringSync()) as Map<String, dynamic>;
  IcpTxData data(String name) => IcpTxData.fromJson(vectors[name]);
  IcpCoin wallet(IcpWalletType type, [int byte = 7]) => IcpCoin.fromPrivateKey(Uint8List.fromList(List.filled(32, byte)), null, type);

  for (final type in IcpWalletType.values) {
    final stoic = type == IcpWalletType.stoic;
    final other = stoic ? IcpWalletType.plug : IcpWalletType.stoic;
    final owner = wallet(type);
    final key = hex.encode(owner.publicKey);
    final vector = vectors[type.name];

    test('ICP ${type.name} matches the Ledger request, signing message and raw public key', () {
      final tx = data(type.name);
      final signer = IcpTxSigner(owner, tx);
      expect(tx.transfer.sender, vector['sender']);
      expect(tx.transfer.sender, owner.address);
      expect(tx.transfer.recipient, vector['recipient']);
      expect(tx.transfer.amount, BigInt.from(100000001));
      expect(tx.transfer.fee, BigInt.from(10000));
      expect(tx.to_sign.length, stoic ? 86 : 64);
      expect(signer.checkTxData(), isTrue);
      expect(tx.toBroadcast, throwsStateError);
      signer.sign();
      expect(signer.verify(), isTrue);
      expect(tx.signature.length, 128);
      expect(owner.verify(tx.signature, vector['to_sign']), isTrue);
      expect(tx.toBroadcast(), {'transaction': tx.transaction, 'signature': tx.signature, 'rawPublicKey': key, 'isStoic': stoic});
      expect(IcpTxData.fromJson(tx.toJson()).isSigned, isFalse);
    });

    test('ICP ${type.name} rejects another sender or wallet type before signing', () {
      for (final wrong in [wallet(type, 8), wallet(other)]) {
        final tx = data(type.name);
        final signer = IcpTxSigner(wrong, tx);
        expect(signer.checkTxData(), isFalse);
        expect(signer.sign, throwsA(anyOf(isA<FormatException>(), isA<ArgumentError>())));
        expect(tx.isSigned, isFalse);
      }
    });

    test('ICP ${type.name} recomputes the message and rejects altered or malformed requests', () {
      final raw = data(type.name).transaction;
      final changedNonce = raw.replaceFirst('0102030405060708', '1102030405060708');
      final changedExpiry = raw.replaceFirst('18fae27693b40000', '18fae27693b40001');
      expect(changedNonce, isNot(raw));
      expect(changedExpiry, isNot(raw));
      for (final tx in [
        data(type.name)..to_sign = '00' * (stoic ? 43 : 32),
        data(type.name)..to_sign = data(other.name).to_sign,
        data(type.name)..to_sign += '00',
        data(type.name)..transaction = changedNonce,
        data(type.name)..transaction = changedExpiry,
        data(type.name)..transaction = raw.replaceFirst('01e1f50500000000', '02e1f50500000000'),
        data(type.name)..transaction = raw.replaceFirst(vector['recipient'], '00' * 32),
        data(type.name)..transaction = raw.substring(0, raw.length - 2),
        data(type.name)..transaction += '00',
        data(type.name)..transaction = 'zz',
      ]) {
        final signer = IcpTxSigner(owner, tx);
        expect(signer.checkTxData(), isFalse);
        expect(signer.sign, throwsA(anyOf(isA<FormatException>(), isA<ArgumentError>())));
      }
    });

    test('ICP ${type.name} rejects malformed replies and post-sign changes', () {
      final tx = IcpTxSigner(owner, data(type.name)).sign();
      for (final signature in [tx.signature.substring(2), '${tx.signature}00', '00' * 64, 'ff' * 64, 'zz' * 64]) {
        expect(tx.verifySignature(signature, publicKey: key), isFalse);
      }
      for (final badKey in [key.substring(2), hex.encode(wallet(type, 8).publicKey), Principal.getRawPublicKey(owner.publicKey, type)]) {
        expect(tx.verifySignature(tx.signature, publicKey: badKey), isFalse);
      }
      for (final change in <void Function(IcpTxData)>[
        (tx) => tx.signature = '00' * 64,
        (tx) => tx.rawPublicKey = '00' * 32,
        (tx) => tx.transaction = data(other.name).transaction,
        (tx) => tx.to_sign = '00' * 32,
      ]) {
        final signer = IcpTxSigner(owner, data(type.name));
        change(signer.sign());
        expect(signer.verify(), isFalse);
        expect(signer.txData.toBroadcast, throwsStateError);
      }
    });
  }

  test('ICP refuses a non-ICP wallet using the same Ed25519 key', () {
    final wrong = NearCoin.fromPrivateKey('07' * 32);
    final tx = data('stoic');
    expect(wrong.publicKey, wallet(IcpWalletType.stoic).publicKey);
    final signer = IcpTxSigner(wrong, tx);
    expect(signer.checkTxData(), isFalse);
    expect(signer.sign, throwsArgumentError);
    expect(tx.isSigned, isFalse);
  });

  test('ICP rejects unsupported Ledger calls even with matching request IDs', () {
    for (final name in ['method', 'ledger', 'memo', 'subaccount', 'fee', 'amount']) {
      expect(() => data(name).transfer, throwsFormatException, reason: name);
    }
    expect(() => IcpTxData.fromJson({'transaction': '', 'to_sign': 42}), throwsFormatException);
  });
}
