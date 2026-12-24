import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto_wallet_util/crypto_utils.dart';
import 'package:crypto_wallet_util/forked_lib.dart' as btc;
import 'package:test/test.dart';

void main() {
  final vectors = jsonDecode(File('test/psbt/btc_interop.json').readAsStringSync());
  final legacy = vectors['legacy']['unsigned'] as String;
  final key = Uint8List.fromList(List.filled(32, 0x29));
  final doge = DogeCoin.fromPrivateKey(key);
  const path = "m/44'/3'/0'/0/0";

  btc.PSBT changeFirst() {
    final packet = btc.PSBT.parse(legacy);
    final tx = packet.unsignedTransaction!;
    tx.outputs.insert(0, tx.outputs.removeLast());
    packet.psbtMap['global']['00'] = tx.serialize();
    return packet;
  }

  GsplTxData gspl(String hex, GsplItem change) => GsplTxData(
    hex: hex,
    dataType: BtcSignDataType.TRANSACTION,
    inputs: [GsplItem(path: path, amount: 60000), GsplItem(path: path, amount: 60001)],
    change: change,
  );

  void checkSignedTransaction(String signedHex, String unsignedHex) {
    final tx = btc.Transaction.fromHex(signedHex);
    expect(tx.ins, hasLength(2));
    expect(tx.outs.map((output) => output.value), [39000, 80001]);
    for (var i = 0; i < tx.ins.length; i++) {
      expect(tx.ins[i].script, isNotEmpty);
      tx.setInputScript(i, Uint8List(0));
    }
    expect(tx.toHex(), unsignedHex);
  }

  test('PSBT reports the first external payment when change comes first', () {
    final recipient = btc.PSBT.parse(legacy).unsignedTransaction!.outputs.first.getAddress();
    final packet = changeFirst();
    final data = PsbtTxData.fromHash(packet.serialize());
    expect(data.transferAddress, recipient);
    expect(data.toJson()['transferAddress'], recipient);
    expect(data.payments.single, {'address': recipient, 'amount': 80001});
    expect(data.transferAmount, 80001);
    expect(data.fee, 1000);

    final signer = PsbtTxSigner(BtcCoin.fromPrivateKey(key), data);
    final signed = signer.sign();
    expect(signer.verify(), isTrue);
    checkSignedTransaction(signed.getSignedTxHex(), packet.unsignedTransaction!.serialize());
  });

  test('PSBT keeps the original address and amount for a self-transfer', () {
    final data = PsbtTxData.fromHash(legacy);
    final outputs = data.psbt.unsignedTransaction!.outputs;
    outputs.first = outputs.last;
    expect(data.payments, isEmpty);
    expect(data.transferAddress, outputs.first.getAddress());
    expect(data.transferAmount, outputs.first.amount);
  });

  test('GSPL excludes leading change without reordering the signed outputs', () {
    final tx = changeFirst().unsignedTransaction!;
    final unsignedHex = tx.serialize();
    final recipient = tx.outputs.last.getAddress(chain: 'doge');
    final data = gspl(unsignedHex, GsplItem(path: path, address: doge.address, amount: 39000));
    final signer = GsplTxSigner(doge, data);
    final json = data.toJson();
    expect(json['payAmount'], 80001);
    expect((json['payments'] as List).single, {'address': recipient, 'amount': 80001});
    expect(json['amount'], 119001);
    expect(json['fee'], 1000);

    final signed = signer.sign();
    expect(signer.verify(), isTrue);
    expect(signed.toJson()['payments'], json['payments']);
    checkSignedTransaction(signed.hex, unsignedHex);
  });

  test('GSPL removes middle change and keeps an equal-value payment in order', () {
    final tx = btc.PSBT.parse(legacy).unsignedTransaction!;
    tx.outputs.first.setAmount(41000);
    tx.outputs.add(btc.PSBT.parse(legacy).unsignedTransaction!.outputs.first..setAmount(39000));
    final data = gspl(tx.serialize(), GsplItem(address: doge.address, amount: 39000));
    final recipient = tx.outputs.first.getAddress(chain: 'doge');
    expect(data.toJson()['payments'], [
      {'address': recipient, 'amount': 41000},
      {'address': recipient, 'amount': 39000},
    ]);
  });

  test('GSPL keeps payments when the declared address and amount belong to different outputs', () {
    final tx = btc.PSBT.parse(legacy).unsignedTransaction!;
    final recipient = tx.outputs.first.getAddress(chain: 'doge');
    final data = gspl(tx.serialize(), GsplItem(address: recipient, amount: 39000));
    expect(data.toJson()['payAmount'], 119001);
    expect(data.toJson()['payments'], hasLength(2));
  });

  test('GSPL does not hide a payment for an invalid change address', () {
    final tx = btc.PSBT.parse(legacy).unsignedTransaction!;
    final data = gspl(tx.serialize(), GsplItem(address: 'invalid-address', amount: 39000));
    expect(data.toJson()['payments'], hasLength(2));
    expect(data.toJson()['payAmount'], 119001);
  });

  test('GSPL matches BCH CashAddr change against the output script', () {
    final tx = changeFirst().unsignedTransaction!;
    final bch = BchCoin.fromPrivateKey(key);
    final data = gspl(tx.serialize(), GsplItem(address: bch.address, amount: 39000));
    GsplTxSigner(bch, data);
    expect(data.toJson()['payments'], [
      {'address': tx.outputs.last.getAddress(chain: 'bch'), 'amount': 80001},
    ]);
  });

  test('GSPL preserves trailing change for older requests without an address', () {
    final tx = btc.PSBT.parse(legacy).unsignedTransaction!;
    final data = gspl(tx.serialize(), GsplItem(path: path, amount: 39000));
    expect(data.toJson()['payAmount'], 80001);
    expect(data.toJson()['payments'], hasLength(1));
  });
}
