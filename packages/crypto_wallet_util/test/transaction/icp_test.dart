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

    test('ICP ${type.name} accepts reordered Candid types and binds the original bytes', () {
      // TransferArgs first, with forward references. The two request messages were computed independently.
      const schema = '4449444c066c06fbca0105c6fcb60204ba89e5c20478a2de94eb060382f3f3910c01d8a38ca80d04'
          '6e026c01d6f68e8001786e056c01e0a9b302786d7b0100';
      final tx = data(type.name);
      final original = tx.transaction;
      final start = original.indexOf('4449444c');
      final reordered = original.replaceRange(start, start + schema.length, schema);
      tx.transaction = reordered;
      final signer = IcpTxSigner(owner, tx);
      expect(signer.checkTxData(), isFalse, reason: 'The old request ID no longer matches');
      tx.to_sign = stoic
          ? '0a69632d726571756573742a7ceb422c045b6e605bb74a55657ee199d0d9b5faece0b54331f836641108a0'
          : 'cabe3912ca47e7e0f80202f3448b20d1dda60e09a0f9b4b778e7cf9b91761ff3';
      expect(tx.transfer.sender, owner.address);
      expect(tx.transfer.recipient, vector['recipient']);
      expect(tx.transfer.amount, BigInt.from(100000001));
      expect(tx.transfer.fee, BigInt.from(10000));
      expect(signer.checkTxData(), isTrue);
      signer.sign();
      expect(signer.verify(), isTrue);
      expect(tx.toBroadcast()['transaction'], reordered);
      tx.transaction = original;
      expect(signer.verify(), isFalse);
      expect(tx.toBroadcast, throwsStateError);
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

  test('ICP rejects invalid Candid types and trailing values even with matching Plug messages', () {
    // Each digest covers the modified arg bytes, so a message mismatch cannot hide an invalid schema.
    for (final (from, to, message) in [
      ('6d7b', '6d7a', '00e3f01793eae3b42ff0bcd1cf081078f1b2995006ba0cff9c8f4cff46b5cc59'), // vec nat16
      ('fbca0100', 'fbca0105', '1bd6fc07c98f71937aa8b4a47f0febbcb07edd50c4942929b10cb202ea2183f1'), // recursive to
      ('c6fcb60201', 'c6fcb60203', 'fa39a2e3c49cf9132070cef4798f2d33d4b289653c2ec39e23b27b9475521e0d'), // fee as timestamp
      ('6e006c', '6e016c', 'ea4f846c57d057060426abfdcce03cc1c32f081974773704795071a031e7f965'), // opt Tokens
      ('6e036c', '6e006c', '6d008d3f2344d18be210df0fbee6d8b53ebf38b53342b8158799d8a4d21e5f73'), // wrong time type
      ('d8a38ca80d01', '82f3f3910c01', '31cbfac65dcbeb9162f50861dc98deae52faee23bd6c423ba669a1965afe2022'), // duplicate field
      // Swap the complete to and fee declarations. All field IDs remain unique, but fee now precedes to.
      ('fbca0100c6fcb60201', 'c6fcb60201fbca0100', '1c18aba7ee710366a57c49d7a2554506910e12f6def2188fba80a9fb610ddf8f'),
      ('060282f3', '060682f3', '9c2f86e67d7951e565ca406fd27b5d93ceeb7f12eaf0556fb7e6deda7918a5a6'), // missing type
      ('01e1f50500000000', '01e1f5050000000000', '54d76b2eb0240010dfd893c520090fafe421bc67a2571d4c8bb00b61eb933fff'),
    ]) {
      final tx = data('plug')..to_sign = message;
      tx.transaction = tx.transaction.replaceFirst(from, to);
      if (to.length > from.length) tx.transaction = tx.transaction.replaceFirst('587a4449444c', '587b4449444c');
      expect(() => tx.transfer, throwsFormatException, reason: to);
    }
  });

  test('ICP rejects unsupported Ledger calls even with matching request IDs', () {
    for (final name in ['method', 'ledger', 'memo', 'subaccount', 'fee', 'amount']) {
      expect(() => data(name).transfer, throwsFormatException, reason: name);
    }
    expect(() => IcpTxData.fromJson({'transaction': '', 'to_sign': 42}), throwsFormatException);
  });
}
