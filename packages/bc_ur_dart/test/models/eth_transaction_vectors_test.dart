import 'dart:convert' show jsonDecode, utf8;
import 'dart:io';

import 'package:bc_ur_dart/bc_ur_dart.dart';
import 'package:crypto_wallet_util/crypto_utils.dart' show AbiArrayLengthError, EthCoin, EthTxSigner, TypedDataVersion, signTypedData;
import 'package:crypto_wallet_util/utils.dart';
import 'package:test/test.dart';

void main() {
  final fixture = File('../crypto_wallet_util/test/eth/evm_transactions.json');
  final vectors = jsonDecode(fixture.readAsStringSync())['transactions'] as List;

  test('a short fixed array survives UR unchanged and cannot be signed by any fallback version', () {
    const original = '{"types":{"EIP712Domain":[],"Order":[{"name":"indexes","type":"uint256[3]"}]},'
        '"primaryType":"Order","domain":{},"message":{"indexes":[1,2]}}';
    final request = EthSignRequestUR.fromMessage(
      dataType: EthSignDataType.ETH_TYPED_DATA,
      address: vectors.first['sender'],
      path: "m/44'/60'/0'/0/0",
      origin: 'test',
      xfp: '12345678',
      signData: utf8.encode(original).toStr(),
      chainId: 1,
    );
    final parsed = EthSignRequestUR.fromUR(ur: UR.decode(request.encode()));
    final key = dynamicToUint8List('0x${'1'.padLeft(64, '0')}');
    for (final item in [request, parsed]) {
      final input = utf8.decode(item.data);
      expect(input, original);
      for (final version in [TypedDataVersion.V1, TypedDataVersion.V3, TypedDataVersion.V4]) {
        expect(
          () => signTypedData(privateKey: key, jsonData: input, version: version),
          version == TypedDataVersion.V4 ? throwsA(isA<AbiArrayLengthError>()) : throwsArgumentError,
        );
      }
      expect(utf8.decode(item.data), original);
    }
  });

  test('six-field Legacy UR keeps the wire bytes and signs the EIP-155 payload for the declared chain', () {
    final legacy = vectors.singleWhere((vector) => vector['type'] == 0);
    final String raw = legacy['sixFieldUnsigned'];
    final expected = legacy['alternateChain'];
    // The six RLP fields omit the chain ID. The UR envelope supplies it separately.
    final request = EthSignRequestUR.fromMessage(
      dataType: EthSignDataType.ETH_TRANSACTION_DATA,
      address: legacy['sender'],
      path: "m/44'/60'/0'/0/0",
      origin: 'test',
      xfp: '12345678',
      signData: raw,
      chainId: expected['chainId'],
    );
    final parsed = EthSignRequestUR.fromUR(ur: UR.decode(request.encode()));
    expect(parsed.data.toHex(), raw);
    expect(parsed.txType, EthTxType.legacy);
    expect(parsed.chainId, expected['chainId']);
    expect(parsed.tx.network.chainId, parsed.chainId);
    expect(parsed.tx.serialize(sig: false).toHex(), expected['unsigned']);
    expect(parsed.tx.getMessageToSign().toHex(), expected['digest']);

    final wallet = EthCoin.fromPrivateKey('1'.padLeft(64, '0'));
    final data = EthTxSigner(wallet, parsed.tx).sign().data;
    final response = EthSignatureUR.fromSignature(request: parsed, r: data.r!, s: data.s!, v: data.v!);
    final signature = EthSignatureUR.fromUR(ur: UR.decode(response.encode()));
    expect(signature.uuid, request.uuid);
    expect(parsed.data.toHex(), raw);
    final tx = LegacyTxData.deserialize(raw, chainId: request.chainId);
    expect(tx.txsMsg(signature.v, signature.r, signature.s).toHex(), expected['signed']);
    expect(EthTxSigner(wallet, tx).verify(), isTrue);
  });

  for (final vector in vectors) {
    test('${vector['name']} preserves the signing payload through request and response UR', () {
      final String raw = vector['unsigned'];
      final tx = switch (vector['type']) {
        0 => LegacyTxData.deserialize(raw),
        2 => Eip1559TxData.deserialize(raw),
        4 => Eip7702TxData.deserialize(raw),
        _ => throw StateError('Unknown transaction type'),
      };
      final request = EthSignRequestUR.fromTypedTransaction(
        tx: tx,
        address: vector['sender'],
        path: "m/44'/60'/0'/0/0",
        origin: 'test',
        xfp: '12345678',
      );
      final parsed = EthSignRequestUR.fromUR(ur: UR.decode(request.encode()));
      if (vector['preview'] != null) {
        for (final preview in [request, parsed]) {
          expect(preview.callKind, EthCallKind.contractCall);
          expect(preview.selector, tx.data.data.substring(2, 10));
          expect(preview.to, tx.data.to);
          expect(preview.value, tx.data.value);
          expect(preview.tx.data.data, tx.data.data);
          expect(preview.tx.serialize(sig: false).toHex(), raw);
          expect(preview.tx.getMessageToSign().toHex(), vector['digest']);
        }
      }
      expect(request.data.toHex(), raw);
      expect(parsed.data.toHex(), raw);
      expect(parsed.tx.serialize(sig: false).toHex(), raw);
      expect(parsed.tx.getMessageToSign().toHex(), vector['digest']);
      expect(parsed.chainId, parsed.tx.network.chainId);

      final authority = vector['authorization']?['authority'];
      final sponsored = authority != null && authority != vector['sender'];
      final wallet = EthCoin.fromPrivateKey((sponsored ? '2' : '1').padLeft(64, '0'));
      final data = EthTxSigner(wallet, parsed.tx).sign().data;
      final response = EthSignatureUR.fromSignature(request: parsed, r: data.r!, s: data.s!, v: data.v!);
      final signature = EthSignatureUR.fromUR(ur: UR.decode(response.encode()));
      expect(signature.uuid, request.uuid);
      expect(tx.txsMsg(signature.v, signature.r, signature.s).toHex(), vector['signed']);
      expect(EthTxSigner(wallet, tx).verify(), isTrue);
    });
  }
}
