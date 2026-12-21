import 'dart:convert' show jsonDecode;
import 'dart:io';

import 'package:bc_ur_dart/bc_ur_dart.dart';
import 'package:crypto_wallet_util/crypto_utils.dart' show EthCoin, EthTxSigner;
import 'package:crypto_wallet_util/utils.dart';
import 'package:test/test.dart';

void main() {
  final fixture = File('../crypto_wallet_util/test/eth/evm_transactions.json');
  final vectors = jsonDecode(fixture.readAsStringSync())['transactions'] as List;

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
