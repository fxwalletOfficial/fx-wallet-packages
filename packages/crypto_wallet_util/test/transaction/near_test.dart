import 'dart:convert';
import 'dart:io';

import 'package:crypto_wallet_util/src/wallets/fil.dart';
import 'package:crypto_wallet_util/src/wallets/near.dart';
import 'package:crypto_wallet_util/transaction.dart';
import 'package:test/test.dart';

class _BadSigner extends NearCoin {
  @override
  String sign(String message) => '00' * 64;
}

void main() async {
  const String mnemonic =
      'few tag video grain jealous light tired vapor shed festival shine tag';
  final wallet = await NearCoin.fromMnemonic(mnemonic);
  final samples = jsonDecode(File('test/transaction/data/near.json').readAsStringSync());
  NearTxData data(String name) => NearTxData.fromJson(samples[name]);

  test('NEAR rejects invalid wallet output before writing the signature', () {
    final broken = _BadSigner()..initFromPrivateKey(wallet.privateKey);
    final tx = data('transfer');
    final signer = NearTxSigner(broken, tx);
    expect(signer.checkTxData(), isTrue);
    expect(signer.sign, throwsFormatException);
    expect(tx.isSigned, isFalse);
    expect(tx.toBroadcast, throwsStateError);
  });

  for (final name in ['transfer', 'functionCall', 'storage', 'nft', 'nearSmall']) {
    test('NEAR $name matches the independent Borsh and Ed25519 vector', () {
      final tx = data(name);
      final signer = NearTxSigner(wallet, tx);
      expect(signer.checkTxData(), isTrue);
      expect(tx.toBroadcast, throwsStateError);
      expect(tx.transfer.recipient, 'demo.near');
      expect(tx.transfer.storageDeposit, name == 'storage' ? BigInt.parse('1250000000000000000000') : isNull);
      expect(tx.transfer.tokenId, name == 'nft' ? 'Token-1' : null);
      expect(signer.sign().signature, samples[name]['signature']);
      expect(signer.verify(), isTrue);
      expect(tx.toJson()['transaction'], tx.transaction.toJson());
      expect(tx.toBroadcast(), {'transaction': tx.transaction.toJson(), 'signature': samples[name]['signature']});
      expect(tx.verifySignature('${tx.signature}00'), isFalse);
      expect(tx.verifySignature('ff' * 64), isFalse);
      expect(tx.verifySignature(tx.signature), isTrue);
    });
  }

  test('NEAR only allows the current FT registration deposit even with matching Borsh hashes', () {
    // SHA-256 of independently encoded Borsh V0 transactions, one yoctoNEAR either side of the allowed deposit.
    for (final (deposit, hash) in [
      ('1249999999999999999999', 'f3c7943fcb9ca9e598ccee7f10dafb2b4ad6bb5fdbaae88fc1d30ce9843dbb94'),
      ('1250000000000000000001', 'e67df135060f755c5e4b6c1f36c339a823c5bbeb620440413fe0ac5d7ed5299c'),
      ('01250000000000000000000', samples['storage']['hash'] as String),
    ]) {
      final tx = data('storage')..hash = hash;
      tx.transaction.actions.first.functionCall!.deposit = deposit;
      final signer = NearTxSigner(wallet, tx);
      expect(signer.checkTxData(), isFalse, reason: deposit);
      expect(signer.sign, throwsFormatException);
      expect(tx.isSigned, isFalse);
      expect(tx.toBroadcast, throwsStateError);
    }
  });

  for (final name in ['badStorage', 'badDeposit', 'duplicateRecipient', 'badMethod', 'extra', 'invalidHash']) {
    test('NEAR rejects $name before writing a signature', () {
      final tx = data(name);
      final signer = NearTxSigner(wallet, tx);
      expect(signer.checkTxData(), isFalse);
      expect(signer.sign, throwsFormatException);
      expect(tx.isSigned, isFalse);
      expect(tx.toBroadcast, throwsStateError);
    });
  }

  test('NEAR binds the hash, full transaction and wallet before and after signing', () async {
    final tx = data('transfer');
    final signer = NearTxSigner(wallet, tx);
    expect(NearTxSigner(await FileCoin.fromMnemonic(mnemonic), tx).sign, throwsArgumentError);
    expect(NearTxSigner(NearCoin.fromPrivateKey('01' * 32), tx).sign, throwsFormatException);
    tx.hash = '00' * 32;
    expect(signer.sign, throwsFormatException);
    tx.hash = samples['transfer']['hash'];
    signer.sign();
    tx.transaction.actions.single.transfer!.deposit = '1';
    expect(signer.verify(), isFalse);
    expect(tx.toBroadcast, throwsStateError);
    expect(signer.sign, throwsFormatException);
    tx.transaction.actions.single.transfer = null;
    expect(signer.verify(), isFalse);
    expect(tx.toBroadcast, throwsStateError);
  });

  test('NEAR rejects invalid key, nonce, block hash and action data', () {
    for (final edit in <void Function(Transaction)>[
      (tx) => tx.publicKey.keyType = 1,
      (tx) => tx.publicKey.data = '01' * 32,
      (tx) => tx.nonce = '18446744073709551616',
      (tx) => tx.blockHash = 'aa' * 31,
      (tx) => tx.actions.single.transfer!.deposit = '340282366920938463463374607431768211456',
    ]) {
      final tx = data('transfer');
      edit(tx.transaction);
      expect(NearTxSigner(wallet, tx).sign, throwsFormatException);
      expect(tx.isSigned, isFalse);
    }
  });
}
