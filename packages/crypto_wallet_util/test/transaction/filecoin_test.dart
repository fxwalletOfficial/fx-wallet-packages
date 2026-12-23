import 'dart:convert';
import 'dart:io';

import 'package:crypto_wallet_util/src/wallets/fil.dart';
import 'package:crypto_wallet_util/src/wallets/near.dart';
import 'package:crypto_wallet_util/transaction.dart';
import 'package:test/test.dart';

class _BadSigner extends FileCoin {
  @override
  String sign(String message) => '00' * 65;
}

void main() async {
  const String mnemonic =
      'few tag video grain jealous light tired vapor shed festival shine tag';
  final wallet = await FileCoin.fromMnemonic(mnemonic);
  final samples = jsonDecode(File('test/transaction/data/filecoin.json').readAsStringSync());
  FilTxData data(String name) => FilTxData.fromJson(samples[name]);

  test('FIL rejects invalid wallet output before writing the signature', () {
    final broken = _BadSigner()..initFromPrivateKey(wallet.privateKey);
    final tx = data('fil');
    final signer = FilTxSigner(broken, tx);
    expect(signer.checkTxData(), isTrue);
    expect(signer.sign, throwsFormatException);
    expect(tx.isSigned, isFalse);
    expect(tx.toBroadcast, throwsStateError);
  });

  for (final name in ['fil', 'evm', 'id', 'filSmall']) {
    test('FIL $name matches the independent CID and recoverable signature', () {
      final tx = data(name);
      final signer = FilTxSigner(wallet, tx);
      expect(signer.checkTxData(), isTrue);
      expect(tx.toBroadcast, throwsStateError);
      expect(tx.transfer.fee, BigInt.from(1000000000000));
      expect(signer.sign().signature, samples[name]['signature']);
      expect(signer.verify(), isTrue);
      expect(tx.toJson()['transaction'], tx.transaction.toJson());
      expect(tx.toBroadcast(), {'transaction': tx.transaction.toJson(), 'signature': samples[name]['signature']});
      final signature = tx.signature;
      expect(tx.verifySignature(signature), isTrue);
      final compact = signature.substring(0, 128);
      for (final bad in [compact, '${compact}02', compact + (signature.endsWith('00') ? '01' : '00'), '00' * 65, '${signature}00']) {
        expect(tx.verifySignature(bad), isFalse);
      }
      tx.signature = '00' * 65;
      expect(signer.verify(), isFalse);
      expect(tx.toBroadcast, throwsStateError);
    });
  }

  for (final name in ['badFil', 'badParams', 'invalidDigest']) {
    test('FIL rejects $name even when supplied with a signer', () {
      final tx = data(name);
      final signer = FilTxSigner(wallet, tx);
      expect(signer.checkTxData(), isFalse);
      expect(signer.sign, throwsFormatException);
      expect(tx.isSigned, isFalse);
      expect(tx.toBroadcast, throwsStateError);
    });
  }

  test('FIL binds network, real signing account and gas fields', () async {
    final tx = data('fil');
    expect(FilTxSigner(await NearCoin.fromMnemonic(mnemonic), tx).sign, throwsArgumentError);
    expect(FilTxSigner(FileCoin.fromPrivateKey('01' * 32), tx).sign, throwsFormatException);
    expect(FilTxSigner(wallet, FilTxData.fromJson(samples['fil'], network: AccountTransferNetwork.testnet)).checkTxData(), isFalse);
    for (final field in ['Value', 'GasPremium', 'GasFeeCap', 'Nonce', 'GasLimit', 'To', 'From']) {
      final changed = tx.toJson();
      final message = changed['transaction'];
      message[field] = message[field] is int ? message[field] + 1 : message[field] + '1';
      expect(FilTxSigner(wallet, FilTxData.fromJson(changed)).sign, throwsFormatException);
    }
    tx.isSigned = true;
    tx.signature = samples['fil']['signature'];
    expect(tx.toBroadcast, throwsStateError);
  });
}
