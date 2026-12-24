import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:convert/convert.dart';
import 'package:crypto_wallet_util/crypto_utils.dart';
import 'package:crypto_wallet_util/utils.dart' show Blake2b;
import 'package:test/test.dart';

// Offline synthetic fixtures from @aptos-labs/ts-sdk, algosdk and @mysten/sui.
// Expected detached signatures were generated independently with Node Ed25519.
Map<String, dynamic> _read(String name) => jsonDecode(File('test/transaction/data/$name.json').readAsStringSync());

// Keep this implementation limited to the original public interface.
class _LegacyTransfer implements AccountTransfer {
  @override
  final String sender = 'sender', recipient = 'recipient';
  @override
  final BigInt amount = BigInt.one;
  @override
  final BigInt? fee = null, gasPrice = null, gasBudget = null, storageDeposit = null;
  @override
  final String? asset = '', tokenId = null, senderPublicKey = null;
  @override
  final bool register = false, isObject = false;
}

class _BadAlgo extends AlgoCoin {
  @override
  String sign(String message) => '${super.sign(message)}00';
}

void main() async {
  const mnemonic = 'few tag video grain jealous light tired vapor shed festival shine tag';
  final apt = await AptosCoin.fromMnemonic(mnemonic);
  final algo = await AlgoCoin.fromMnemonic(mnemonic);
  final sui = await SuiCoin.fromMnemonic(mnemonic);
  final vectors = _read('account_transfers');

  AptosTxData aptData() => AptosTxData.fromJson(_read('aptos'));
  AlgoTxData algoData() => AlgoTxData.fromJson(_read('algo'));
  SuiTxData suiData() => SuiTxData.fromMessage(_read('sui'));

  for (final (chain, signer, amount) in [
    ('aptos', AptosTxSigner(apt, aptData()), 100000000),
    ('algo', AlgoTxSigner(algo, algoData()), 1000000),
    ('sui', SuiTxSigner(sui, suiData()), 1000000000),
  ]) {
    test('$chain checks sender, message and exact detached signature before export', () {
      final data = signer.txData as Ed25519TransferData;
      expect(data.transfer.amount, BigInt.from(amount));
      expect(data.transfer.sender, signer.wallet.address);
      expect(data.toBroadcast, throwsStateError);
      signer.sign();
      expect(data.signature, _read(chain)['signature']);
      expect(signer.verify(), isTrue);
      expect(data.toBroadcast(), isNotEmpty);
      final signature = data.signature;
      final invalidScalar = '${signature.substring(0, 64)}${'ff' * 32}';
      for (final bad in [signature.substring(2), '${signature}00', '00' * 64, 'xx' * 64, invalidScalar]) {
        data.signature = bad;
        expect(data.verifySignature(bad, publicKey: data.signingPublicKey), isFalse);
        expect(signer.verify(), isFalse);
        expect(data.toBroadcast, throwsStateError);
      }
      data.signature = signature;
      data.message = '';
      expect(signer.verify(), isFalse);
      expect(data.toBroadcast, throwsStateError);
    });
  }

  test('does not sign changed domains or transaction bytes even with a valid wallet', () {
    final a = aptData();
    final g = algoData()..to_sign = '5459${algoData().to_sign.substring(4)}';
    final s = suiData();
    s.messageToSign.transaction = '00' * 32;
    expect(AptosTxSigner(apt, AptosTxData(transaction: a.transaction, to_sign_message: '00${a.to_sign_message.substring(2)}')).sign,
        throwsFormatException);
    expect(AlgoTxSigner(algo, g).checkTxData(), isFalse);
    expect(AlgoTxSigner(algo, g).sign, throwsFormatException);
    expect(SuiTxSigner(sui, s).sign, throwsFormatException);
    expect(g.isSigned || s.isSigned, isFalse);
  });

  test('wrong wallet type, wrong owner and malformed wallet response leave data unsigned', () {
    final data = algoData();
    expect(AlgoTxSigner(apt, data).sign, throwsArgumentError);
    expect(SuiTxSigner(algo, suiData()).sign, throwsArgumentError);
    expect(AptosTxSigner(sui, aptData()).sign, throwsArgumentError);
    expect(AlgoTxSigner(AlgoCoin.fromPrivateKey(apt.privateKey), data).sign, throwsFormatException);
    final bad = _BadAlgo()..initFromPrivateKey(algo.privateKey);
    expect(AlgoTxSigner(bad, data).sign, throwsFormatException);
    expect(data.signature, isEmpty);
    expect(data.isSigned, isFalse);
    data.isSigned = true;
    data.signature = _read('algo')['signature'];
    expect(data.toBroadcast, throwsStateError);
  });

  test('mutation after signing invalidates verification and export', () {
    final a = AptosTxSigner(apt, aptData());
    final g = AlgoTxSigner(algo, algoData());
    final s = SuiTxSigner(sui, suiData());
    a.sign().rawPublicKey = '11' * 32;
    g.sign().transaction = vectors['algoToken'];
    s.sign().messageToSign.txByte = vectors['suiToken'];
    for (final signer in [a, g, s]) {
      expect(signer.verify(), isFalse);
      expect(signer.txData!.toBroadcast, throwsStateError);
    }
  });

  test('APT framework transfers and registration use exact BCS fields', () {
    final prefix = aptData().to_sign_message.substring(0, 64);
    AccountTransfer parse(String raw) => AptosTxData(transaction: raw, to_sign_message: '$prefix$raw').transfer;
    expect(parse(vectors['aptToken']).asset, endsWith('::demo::Token'));
    expect(parse(vectors['aptRegister']).register, isTrue);
    expect(parse(vectors['aptNft']).isObject, isTrue);
    expect(parse(vectors['aptNft']).assetKind, AccountAssetKind.object);
    expect(parse(vectors['aptToken']).assetKind, AccountAssetKind.token);
    expect(parse(aptData().transaction).fee, BigInt.from(10000));
    expect(() => parse('${aptData().transaction}00'), throwsFormatException);
    expect(() => parse('00'), throwsFormatException);
  });

  test('ALGO accepts ASA opt-in and transfers but rejects rekey and malformed maps', () {
    AccountTransfer parse(String raw) => AlgoTxData(transaction: raw, to_sign: '5458$raw').transfer;
    expect(parse(vectors['algoToken']).asset, '42');
    expect(parse(vectors['algoToken']).assetKind, AccountAssetKind.token);
    expect(algoData().transfer.assetKind, AccountAssetKind.native);
    expect(parse(vectors['algoRegister']).register, isTrue);
    expect(parse(algoData().transaction).fee, BigInt.from(1000));
    for (final raw in [vectors['algoRekey'], '82a16101a16102', '${algoData().transaction}00', '81', 'ff']) {
      expect(() => parse(raw), throwsFormatException);
    }
  });

  test('APT rejects a different chain even when the signed bytes match', () {
    final valid = aptData();
    final raw = '${valid.transaction.substring(0, valid.transaction.length - 2)}02';
    final other = AptosTxData(transaction: raw, to_sign_message: '${valid.to_sign_message.substring(0, 64)}$raw');
    final signer = AptosTxSigner(apt, other);
    expect(signer.checkTxData(), isFalse);
    expect(signer.sign, throwsFormatException);
    expect(other.isSigned, isFalse);
  });

  for (final name in [
    'algoNoHash', 'algoBadHash', 'algoBadGen', 'algoTest', 'algoNote', 'algoLease',
    'algoMissingFirst', 'algoMissingLast', 'algoInvalidFirst', 'algoInvalidLast', 'algoReversedRounds',
  ]) {
    test('ALGO rejects $name before signing', () {
      final raw = vectors[name] as String;
      final data = AlgoTxData(transaction: raw, to_sign: '5458$raw');
      final signer = AlgoTxSigner(algo, data);
      expect(signer.checkTxData(), isFalse);
      expect(signer.sign, throwsFormatException);
      expect(data.isSigned, isFalse);
    });
  }

  test('only an explicit local selection enables the corresponding test network', () {
    const network = AccountTransferNetwork.testnet;
    final main = aptData();
    final raw = '${main.transaction.substring(0, main.transaction.length - 2)}02';
    final aptTest = AptosTxData.fromJson({
      'transaction': raw,
      'to_sign_message': '${main.to_sign_message.substring(0, 64)}$raw',
    }, network: network);
    expect(aptTest.transfer.amount, main.transfer.amount);
    expect(() => AptosTxData.fromJson(main.toJson(), network: network).transfer, throwsFormatException);

    final algoRaw = vectors['algoTest'] as String;
    final algoTest = AlgoTxData.fromJson({'transaction': algoRaw, 'to_sign': '5458$algoRaw'}, network: network);
    expect(algoTest.transfer.amount, algoData().transfer.amount);
    expect(() => AlgoTxData.fromJson(algoData().toJson(), network: network).transfer, throwsFormatException);

    final suiRaw = vectors['suiOtherNetwork'] as String;
    final digest = Blake2b.getBlake2bHash(Uint8List.fromList([0, 0, 0, ...base64Decode(suiRaw)]));
    final suiTest = SuiTxData.fromMessage({'transaction': hex.encode(digest), 'tx_byte': suiRaw}, network: network);
    expect(suiTest.transfer.amount, suiData().transfer.amount);
    expect(() => SuiTxData.fromJson(suiTest.toJson()).transfer, throwsFormatException);
  });

  test('ALGO accepts an omitted optional genesis ID with a matching genesis hash', () {
    final raw = vectors['algoNoGen'] as String;
    expect(AlgoTxData(transaction: raw, to_sign: '5458$raw').transfer.amount, BigInt.from(1000000));
  });

  test('ALGO accepts a single valid round', () {
    final raw = vectors['algoSameRound'] as String;
    expect(AlgoTxData(transaction: raw, to_sign: '5458$raw').transfer.amount, algoData().transfer.amount);
  });

  SuiTxData loadSui(String raw) {
    final digest = Blake2b.getBlake2bHash(Uint8List.fromList([0, 0, 0, ...base64Decode(raw)]));
    return SuiTxData.fromMessage({'transaction': hex.encode(digest), 'tx_byte': raw});
  }

  test('existing AccountTransfer implementations can use the public asset kind extension', () {
    final AccountTransfer transfer = _LegacyTransfer();
    expect(transfer.assetKind, AccountAssetKind.unknown);
  });

  test('SUI distinguishes unresolved coin types from native coins and transferred objects', () {
    for (final name in ['suiToken', 'suiMerged', 'suiMergeChain']) {
      final coin = loadSui(vectors[name]).transfer;
      expect(coin.assetKind, AccountAssetKind.unknown);
      expect(coin.asset, isEmpty);
    }
    for (final name in ['suiBalance', 'suiSameTypeMerge']) {
      final native = loadSui(vectors[name]).transfer;
      expect(native.assetKind, AccountAssetKind.native);
      expect(native.asset, isNull);
    }
    final object = loadSui(vectors['suiNft']).transfer;
    expect(object.assetKind, AccountAssetKind.object);
    expect(object.asset, isNotEmpty);
  });

  test('SUI exposes signed gas price and budget independently of the fee estimate and refund', () {
    final original = suiData();
    final bytes = base64Decode(original.rawTransaction);
    // This fixture ends with two little-endian u64 gas fields and a one-byte None expiration.
    final gas = ByteData.sublistView(bytes, bytes.length - 17);
    gas.setUint64(0, 2000, Endian.little);
    gas.setUint64(8, 7800000001, Endian.little);
    final higher = loadSui(base64Encode(bytes));
    final expected = original.transfer;

    for (final (data, price, budget) in [(original, 1000, 1950000), (higher, 2000, 7800000001)]) {
      final tx = SuiTxData.fromJson({'messageToSign': data.messageToSign.toJson(), 'fee': '0.001', 'fee_refund': '0.0002'});
      final facts = tx.transfer;
      expect(facts.recipient, expected.recipient);
      expect(facts.amount, expected.amount);
      expect(facts.gasPrice, BigInt.from(price));
      expect(facts.gasBudget, BigInt.from(budget));
      expect(facts.fee, isNull);
      expect(tx.fee, '0.001');
      expect(tx.feeRefund, '0.0002');
      final signer = SuiTxSigner(sui, tx)..sign();
      expect(signer.verify(), isTrue);
    }
  });

  test('SUI rejects a gas budget change with the original digest before signing', () {
    final tx = suiData();
    final bytes = base64Decode(tx.rawTransaction);
    bytes[bytes.length - 9] ^= 1; // First budget byte before the final None expiration.
    tx.messageToSign.txByte = base64Encode(bytes);
    expect(SuiTxSigner(sui, tx).sign, throwsFormatException);
    expect(tx.isSigned, isFalse);
  });

  for (final name in ['suiDoubleChange', 'suiUnrelatedRedeem', 'suiMixedMerge', 'suiDuplicateRedeem', 'suiMissingChange']) {
    test('SUI rejects $name even with a matching digest', () {
      final data = loadSui(vectors[name]);
      final signer = SuiTxSigner(sui, data);
      expect(signer.checkTxData(), isFalse);
      expect(signer.sign, throwsFormatException);
      expect(data.isSigned, isFalse);
    });
  }

  test('SUI allows a redeemed coin to fund a compatible merge and preserves chained merges', () {
    final native = loadSui(vectors['suiSameTypeMerge']).transfer;
    expect(native.asset, isNull);
    expect(native.amount, suiData().transfer.amount);
    expect(loadSui(vectors['suiMergeChain']).transfer.amount, BigInt.from(1000000000));
  });

  test('SUI validates command references even with a recomputed digest', () {
    AccountTransfer parse(String raw) => loadSui(raw).transfer;
    expect(parse(vectors['suiNft']).isObject, isTrue);
    expect(parse(vectors['suiToken']).amount, BigInt.from(1000000000));
    expect(parse(vectors['suiBalance']).amount, BigInt.from(1000000000));
    expect(parse(vectors['suiMerged']).amount, BigInt.from(1000000000));
    expect(() => parse(vectors['suiUnrelated']), throwsFormatException);
    expect(() => parse(vectors['suiOtherNetwork']), throwsFormatException);
    expect(() => parse(vectors['suiWrongChange']), throwsFormatException);
    expect(() => parse(vectors['suiExtra']), throwsFormatException);
    expect(() => parse('AAA='), throwsFormatException);
  });
}
