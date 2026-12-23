import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto_wallet_util/crypto_utils.dart' show BtcCoin, PSBTSigner, PsbtTxData, PsbtTxSigner;
import 'package:crypto_wallet_util/src/forked_lib/bitcoin_flutter/bitcoin_flutter.dart' as btc;
import 'package:crypto_wallet_util/src/forked_lib/psbt/psbt.dart';
import 'package:crypto_wallet_util/src/forked_lib/psbt/transaction/transaction_output.dart';
import 'package:hex/hex.dart';
import 'package:test/test.dart';

void main() {
  final vectors = jsonDecode(File('test/psbt/btc_interop.json').readAsStringSync()) as Map<String, dynamic>;
  final secret = Uint8List.fromList(List.filled(32, 0x29));
  final key = btc.ECPair.fromPrivateKey(secret);
  final other = btc.ECPair.fromPrivateKey(Uint8List.fromList(List.filled(32, 0x31)));
  final witness = btc.P2WPKH(data: btc.PaymentData(pubkey: key.publicKey)).data;

  BtcTransferInfo legacyRequest(String psbt) => BtcTransferInfo(
    chain: 'btc',
    xpubkey: '',
    inputAddress: vectors['legacy']['address'],
    outputAddress: PsbtTxData.fromHash(psbt).transferAddress,
    path: '',
    txType: BtcTxType.BTC,
    masterFingerprint: '',
    origin: PsbtTxData.getOrigin(psbt),
  );

  for (final name in vectors.keys) {
    final vector = vectors[name];
    final unsigned = PSBT.parse(vector['unsigned']);
    final confirmed = unsigned.unsignedTransaction!.serialize();
    final parents = [for (final parent in vector['parents']) btc.Transaction.fromHex(parent)];
    final redeem = name == 'nested' ? witness.output : null;

    btc.TransactionBuilder builder() {
      final tx = btc.Transaction.fromHex(confirmed);
      final result = btc.TransactionBuilder()..setVersion(tx.version!)..setLockTime(tx.locktime!);
      for (var i = 0; i < parents.length; i++) {
        expect(parents[i].getId(), unsigned.unsignedTransaction!.inputs[i].transactionHash);
        result.addInput(parents[i], tx.ins[i].index, tx.ins[i].sequence);
      }
      for (final output in tx.outs) {
        result.addOutput(output.script, output.value);
      }
      return result;
    }

    test('$name hot signing preserves the confirmed plan and both signatures', () {
      final hot = builder();
      expect(hot.buildIncomplete().toHex(), confirmed);
      for (var i = 0; i < parents.length; i++) {
        hot.sign(vin: i, keyPair: key, redeemScript: redeem, witnessValue: name == 'legacy' ? null : 60000 + i);
      }
      final signed = hot.build();
      expect(signed.toHex(), vector['signed']);
      expect(signed.outs.map((e) => e.value), [80001, 39000]);
      expect(signed.ins.map((e) => e.sequence), [0xfffffffd, 0xfffffffc]);
      for (var i = 0; i < signed.ins.length; i++) {
        signed.setInputScript(i, Uint8List(0));
        signed.setWitness(i, []);
      }
      expect(signed.toHex(), confirmed);
    });

    test('$name external per-input digests and signature assembly match bitcoinjs', () async {
      final external = builder();
      final response = PSBT.parse(vector['response']);
      expect(response.unsignedTransaction!.serialize(), confirmed);
      for (var i = 0; i < parents.length; i++) {
        final digest = external.generateSignRaw(
          vin: i, ourPubKey: key.publicKey, netWork: external.network, redeemScript: redeem,
          witnessValue: name == 'legacy' ? null : 60000 + i,
        );
        expect(HEX.encode(digest), vector['digests'][i]);
        final sig = response.inputs[i].partialSigs!;
        expect(sig[1], HEX.encode(key.publicKey!));
        await external.applySignedRaw(i, Uint8List.fromList(HEX.decode(sig.first)));
      }
      expect(external.build().toHex(), vector['signed']);
    });

    test('$name rejects a foreign signing key', () {
      expect(() => builder().sign(vin: 0, keyPair: other, redeemScript: redeem), throwsArgumentError);
      expect(() => builder().generateSignRaw(vin: 0, ourPubKey: other.publicKey, netWork: key.network, redeemScript: redeem), throwsArgumentError);
    });

    test('$name rejects inconsistent prevout amount', () {
      expect(() => builder().sign(vin: 0, keyPair: key, redeemScript: redeem, witnessValue: 60001), throwsArgumentError);
    });

    if (name != 'nested') {
      test('$name returned PSBT verifies and finalizes against the original outputs', () {
        final response = PSBT.parse(vector['response']);
        final type = name == 'legacy' ? BtcAddressType.p2pkh : BtcAddressType.p2wpkh;
        expect(response.getSignedTransaction(type).serialize(), vector['signed']);
        response.inputs[1].partialSigs![0] = response.inputs[0].partialSigs![0];
        expect(() => response.getSignedTransaction(type), throwsA(anything));
      });

      test('$name rejects a valid signature from a different account on input 1', () {
        final response = PSBT.parse(vector['response']);
        final input = response.psbtMap['inputs'][1] as Map<String, String>;
        input.removeWhere((key, _) => key.startsWith('02'));
        input['02${HEX.encode(other.publicKey!)}'] = vector['foreignSignature'];
        final returned = response.serialize();
        final parsed = PSBT.parse(returned);
        expect(parsed.inputs[1].partialSigs, [vector['foreignSignature'], HEX.encode(other.publicKey!)]);
        if (name == 'legacy') {
          expect(PSBTSigner(returned, legacyRequest(vector['unsigned'])).sign, throwsFormatException);
        } else {
          expect(() => parsed.getSignedTransaction(BtcAddressType.p2wpkh), throwsException);
        }
      });
    }
  }

  for (final scenario in ['parent only', 'matching', 'amount', 'script', 'wrong parent', 'wrong parent only', 'witness only']) {
    test('legacy checks original prevouts: $scenario', () {
      final vector = vectors['legacy'];
      final request = PSBT.parse(vector['unsigned']);
      final input = request.psbtMap['inputs'][1] as Map<String, String>;
      final parent = request.inputs[1].previousTransaction!;
      final output = parent.outputs[request.unsignedTransaction!.inputs[1].index];
      expect(output.amount, 60001);

      if (scenario == 'wrong parent only') {
        output.setAmount(59001);
        input['00'] = parent.serialize();
      } else if (scenario == 'witness only') {
        input.remove('00');
        input['01'] = output.serialize();
      } else if (scenario != 'parent only') {
        final witness = TransactionOutput.parse((scenario == 'script' ? parent.outputs.first : output).serialize());
        witness.setAmount(scenario == 'amount' ? 59001 : output.amount);
        if (scenario == 'script') expect(witness.scriptPubKey.serialize(), isNot(output.scriptPubKey.serialize()));
        input['01'] = witness.serialize();
        if (scenario == 'wrong parent') {
          parent.outputs.first.setAmount(parent.outputs.first.amount + 1);
          input['00'] = parent.serialize();
        }
      }

      // Keep the device response unchanged. Only the original request has altered UTXO metadata.
      final original = request.serialize();
      final signer = PSBTSigner(vector['response'], legacyRequest(original));
      final signed = PsbtTxData.fromHash(original);
      final response = PSBT.parse(vector['response']);
      for (var i = 0; i < response.inputs.length; i++) {
        final partial = response.inputs[i].partialSigs!;
        signed.psbt.addSignature(i, partial[0], partial[1]);
      }

      final verifier = PsbtTxSigner(BtcCoin(), signed);
      String assemble() => signed.psbt.getSignedTransaction(BtcAddressType.p2pkh).serialize();
      if (scenario == 'parent only' || scenario == 'matching') {
        expect(signed.fee, 1000);
        expect(verifier.verify(), isTrue);
        expect(assemble(), vector['signed']);
        expect(signer.sign(), vector['signed']);
      } else {
        expect(verifier.verify(), isFalse);
        expect(assemble, throwsFormatException);
        expect(signer.sign, throwsFormatException);
        expect(() => signed.fee, throwsFormatException);

        final local = PsbtTxData.fromHash(original);
        expect(PsbtTxSigner(BtcCoin.fromPrivateKey(secret), local).sign, throwsFormatException);
        expect(local.psbt.inputs.every((input) => input.partialSigs!.isEmpty), isTrue);
        expect(local.isSigned, isFalse);
      }
    });
  }

  test('legacy refuses missing input data before writing the first signature', () {
    final request = PSBT.parse(vectors['legacy']['unsigned']);
    request.psbtMap['inputs'][1].remove('00');
    final data = PsbtTxData.fromHash(request.serialize());
    final signer = PsbtTxSigner(BtcCoin.fromPrivateKey(secret), data);

    expect(signer.sign, throwsFormatException);
    expect(data.isSigned, isFalse);
    expect(data.psbt.inputs.every((input) => input.partialSigs!.isEmpty), isTrue);
    expect(data.psbt.serialize(), request.serialize());
    expect(data.toBroadcast, throwsException);
  });

  test('legacy rejects a missing input map even when all remaining inputs are signed', () {
    final data = PsbtTxData.fromHash(vectors['legacy']['response']);
    data.psbt.inputs.removeLast();
    final signer = PsbtTxSigner(BtcCoin.fromPrivateKey(secret), data);

    expect(signer.sign, throwsFormatException);
    expect(data.isSigned, isFalse);
    expect(signer.verify(), isFalse);
    expect(() => data.fee, throwsFormatException);
    expect(() => data.psbt.getSignedTransaction(BtcAddressType.p2pkh), throwsFormatException);
  });

  test('legacy signing failure on input 1 leaves the original PSBT unchanged', () {
    final data = PsbtTxData.fromHash(vectors['legacy']['unsigned']);
    final wallet = _FailOnSecondInput()..initFromPrivateKey(secret);
    final signer = PsbtTxSigner(wallet, data);

    expect(signer.sign, throwsStateError);
    expect(data.isSigned, isFalse);
    expect(data.psbt.inputs.every((input) => input.partialSigs!.isEmpty), isTrue);
    expect(data.psbt.serialize(), vectors['legacy']['unsigned']);
  });

  test('legacy resumes a partially signed PSBT without duplicating signatures', () {
    final vector = vectors['legacy'];
    final data = PsbtTxData.fromHash(vector['unsigned']);
    final first = PSBT.parse(vector['response']).inputs.first.partialSigs!;
    data.psbt.addSignature(0, first[0], first[1]);
    final signer = PsbtTxSigner(BtcCoin.fromPrivateKey(secret), data);

    final result = signer.sign();
    expect(result.psbt.inputs.first.partialSigs, first);
    expect(result.psbt.inputs.last.partialSigs, hasLength(2));
    expect(result.isSigned, isTrue);
    expect(signer.verify(), isTrue);
    final completed = result.psbt.serialize();
    expect(signer.sign().psbt.serialize(), completed);
    expect(result.psbt.inputs.every((input) => input.partialSigs!.length == 2), isTrue);
  });

  test('legacy rejects an existing signature from a different input without changing the request', () {
    final vector = vectors['legacy'];
    final data = PsbtTxData.fromHash(vector['unsigned']);
    final wrong = PSBT.parse(vector['response']).inputs.last.partialSigs!;
    data.psbt.addSignature(0, wrong[0], wrong[1]);
    final request = data.psbt.serialize();
    final signer = PsbtTxSigner(BtcCoin.fromPrivateKey(secret), data);

    expect(signer.sign, throwsFormatException);
    expect(data.psbt.serialize(), request);
    expect(data.psbt.inputs.last.partialSigs, isEmpty);
    expect(data.isSigned, isFalse);
    expect(data.toBroadcast, throwsException);
  });

  test('legacy rejects a Taproot signature on the same P2PKH input', () {
    final data = PsbtTxData.fromHash(vectors['legacy']['response'])..isSigned = true;
    data.psbt.setTaprootKeySpendSignature(1, '00' * 64);
    final signer = PsbtTxSigner(BtcCoin.fromPrivateKey(secret), data);
    final request = data.psbt.serialize();

    expect(signer.verify(), isFalse);
    expect(signer.sign, throwsFormatException);
    expect(data.isSigned, isFalse);
    expect(data.psbt.serialize(), request);
    expect(data.toBroadcast, throwsException);
  });

  test('legacy signing of a mixed PSBT leaves the witness input unsigned and the transaction incomplete', () {
    final request = PSBT.parse(vectors['legacy']['unsigned']);
    final native = PSBT.parse(vectors['native']['unsigned']);
    final tx = request.unsignedTransaction!;
    tx.inputs[1] = native.unsignedTransaction!.inputs[1];
    request.psbtMap['global']['00'] = tx.serialize();
    request.psbtMap['inputs'][1] = native.psbtMap['inputs'][1];
    final data = PsbtTxData.fromHash(request.serialize());
    final signer = PsbtTxSigner(BtcCoin.fromPrivateKey(secret), data);

    final partial = signer.sign();
    final packet = PSBT.parse(partial.psbt.serialize());
    expect(packet.inputs.first.partialSigs, hasLength(2));
    expect(packet.inputs.last.partialSigs, isEmpty);
    expect(partial.isSigned, isFalse);
    expect(signer.verify(), isFalse);
    expect(partial.toBroadcast, throwsException);
  });

  final native = vectors['native'];
  for (final includeWitness in [false, true]) {
    test('native checks the full parent with witness supplied = $includeWitness', () {
      final packet = PSBT.parse(native['response']);
      final input = packet.psbtMap['inputs'][1] as Map<String, String>;
      if (!includeWitness) input.remove('01');
      input['00'] = native['parents'][1];
      final matching = PSBT.parse(packet.serialize());
      expect(matching.getSignedTransaction(BtcAddressType.p2wpkh).serialize(), native['signed']);
      if (includeWitness) {
        // Even a valid signature for the full parent cannot reconcile two different amounts.
        final witness = matching.inputs[1].witnessUtxo!;
        witness.setAmount(witness.amount + 1);
        expect(() => matching.getSignedTransaction(BtcAddressType.p2wpkh), throwsFormatException);
      }

      // Only change the unrelated output. The spent amount, script and signature still match.
      final parent = matching.inputs[1].previousTransaction!;
      parent.outputs.first.setAmount(parent.outputs.first.amount + 1);
      input['00'] = parent.serialize();
      final wrongParent = PSBT.parse(packet.serialize());
      expect(() => wrongParent.getSignedTransaction(BtcAddressType.p2wpkh), throwsFormatException);
    });
  }

  for (final change in ['amount', 'owner']) {
    test('native rejects a signed witness with a conflicting $change on input 1', () {
      final packet = PSBT.parse(native['conflicts'][change]);
      final parent = packet.inputs[1].previousTransaction!;
      expect(parent.transactionHash, packet.unsignedTransaction!.inputs[1].transactionHash);
      expect(() => packet.getSignedTransaction(BtcAddressType.p2wpkh), throwsFormatException);
    });
  }

  final parentScripts = vectors['legacy']['parentScripts'] as Map<String, dynamic>;
  for (final entry in parentScripts.entries) {
    test('legacy preserves the parent txid and signed bytes for ${entry.key}', () {
      final vector = entry.value;
      final psbt = PSBT.parse(vector['unsigned']);
      final parent = psbt.inputs.single.previousTransaction!;
      expect(parent.transactionHash, psbt.unsignedTransaction!.inputs.single.transactionHash);
      expect(parent.serialize(), psbt.psbtMap['inputs'].single['00']);
      final request = legacyRequest(vector['unsigned']);
      expect(PSBTSigner(vector['response'], request).sign(), vector['signed']);
    });
  }

  test('an unrelated OP_RETURN cannot hide a truncated parent transaction', () {
    final packet = PSBT.parse(parentScripts['shortPushData4Body']['unsigned']);
    final input = packet.psbtMap['inputs'].single as Map<String, String>;
    final parent = input['00']!;
    input['00'] = parent.substring(0, parent.length - 2);
    expect(() => PSBT.parse(packet.serialize()), throwsFormatException);
  });

  test('the referenced parent output still requires a complete script push', () {
    final packet = PSBT.parse(parentScripts['shortPushData4Length']['unsigned']);
    final tx = btc.Transaction.fromHex(packet.psbtMap['global']['00']);
    tx.ins.single.index = 1;
    packet.psbtMap['global']['00'] = tx.toHex();
    expect(() => PSBT.parse(packet.serialize()), throwsFormatException);
  });

  test('legacy cold signing keeps integer amounts and verifies each returned input', () {
    final vector = vectors['legacy'];
    final psbt = PsbtTxData.fromHash(base64Encode(HEX.decode(vector['unsigned'])));
    expect(psbt.fee, 1000);
    expect(psbt.transferAmount, 80001);
    expect(psbt.payments.single['amount'], 80001);
    expect(psbt.psbt.inputAddresses, [vector['address'], vector['address']]);
    final signer = PsbtTxSigner(BtcCoin.fromPrivateKey(secret), psbt);
    final signed = signer.sign();
    expect(signed.isSigned, isTrue);
    expect(signer.verify(), isTrue);
    final raw = btc.Transaction.fromHex(signed.getSignedTxHex());
    for (var i = 0; i < raw.ins.length; i++) {
      final prevout = signed.psbt.inputs[i].previousTransaction!.outputs[raw.ins[i].index!];
      expect(signed.psbt.unsignedTransaction!.getSigHash(i, prevout.serialize(), false), vector['digests'][i]);
      expect(raw.ins[i].script, isNotEmpty);
      raw.setInputScript(i, Uint8List(0));
    }
    expect(raw.toHex(), PSBT.parse(vector['unsigned']).unsignedTransaction!.serialize());
    final returned = PsbtTxData.fromHash(signed.psbt.serialize());
    final verifier = PsbtTxSigner(BtcCoin(), returned);
    expect(verifier.verify(), isTrue);
    returned.psbt.inputs[1].partialSigs![0] = returned.psbt.inputs[0].partialSigs![0];
    expect(verifier.verify(), isFalse);
  });

  test('external Legacy response must belong to the frozen transaction', () {
    final vector = vectors['legacy'];
    final original = legacyRequest(vector['unsigned']);
    final response = vector['response'] as String;
    expect(PSBTSigner(response, original).sign(), vector['signed']);
    final missing = PSBT.parse(response);
    final missingInput = missing.psbtMap['inputs'][1] as Map<String, String>;
    missingInput.removeWhere((key, _) => key.startsWith('02'));
    expect(PSBTSigner(missing.serialize(), original).sign, throwsException);
    final wrongParent = PSBT.parse(vector['unsigned']);
    wrongParent.psbtMap['inputs'][1]['00'] = vector['parents'][0];
    expect(PSBTSigner(response, legacyRequest(wrongParent.serialize())).sign, throwsFormatException);
    final changed = PSBT.parse(vector['unsigned']);
    changed.unsignedTransaction!.outputs.last.setAmount(38000);
    changed.psbtMap['global']['00'] = changed.unsignedTransaction!.serialize();
    expect(PSBTSigner(response, legacyRequest(changed.serialize())).sign, throwsFormatException);
  });

  test('external Taproot response checks every input against the original prevouts', () {
    final samples = jsonDecode(File('test/psbt/data.json').readAsStringSync()) as List;
    final sample = samples.singleWhere((row) => row['data']['txType'] == 'TxType.TAPROOT');
    final original = BtcTransferInfo.fromJson(sample['data']);
    final changed = PSBT.parse(original.origin.hex);
    final previous = changed.inputs.last.witnessUtxo!;
    previous.setAmount(previous.amount + 1);
    changed.psbtMap['inputs'].last['01'] = previous.serialize();
    final data = jsonDecode(jsonEncode(sample['data']));
    data['origin']['hex'] = changed.serialize();
    expect(PSBTSigner(sample['hd_signature'], BtcTransferInfo.fromJson(data)).sign, throwsFormatException);
    final response = PSBT.parse(sample['hd_signature']);
    response.setTaprootKeySpendSignature(1, response.inputs.first.taprootKeySpendSignature!);
    expect(PSBTSigner(response.serialize(), original).sign, throwsFormatException);
  });

  test('nested witness script views are equivalent to copies', () {
    final framed = Uint8List.fromList([0xaa, ...witness.output!, 0xbb]);
    final view = Uint8List.sublistView(framed, 1, framed.length - 1);
    final parent = btc.Transaction.fromHex(vectors['nested']['parents'][0]);
    final builder = btc.TransactionBuilder()
      ..addInput(parent, 1)
      ..addOutput(witness.output, 59000);
    builder.sign(vin: 0, keyPair: key, redeemScript: view, witnessValue: 60000);
    expect(builder.build().ins.single.script, [22, ...witness.output!]);
    expect(framed, [0xaa, ...witness.output!, 0xbb]);
  });

  test('nested witness must match the actual parent script', () {
    final hot = btc.TransactionBuilder()
      ..addInput(btc.Transaction.fromHex(vectors['legacy']['parents'][0]), 1)
      ..addOutput(witness.output, 59000);
    expect(() => hot.sign(vin: 0, keyPair: key, redeemScript: witness.output, witnessValue: 60000), throwsArgumentError);
  });

  test('P2WPKH address, script, pubkey and witness describe one account', () {
    final signed = btc.Transaction.fromHex(vectors['native']['signed']);
    final parsed = btc.P2WPKH(data: btc.PaymentData(witness: signed.ins.first.witness)).data;
    expect(parsed.address, vectors['native']['address']);
    expect(parsed.output, witness.output);
    expect(btc.P2WPKH(data: btc.PaymentData(address: parsed.address)).data.hash, witness.hash);
    expect(() => btc.P2WPKH(data: btc.PaymentData(output: witness.output, pubkey: other.publicKey)), throwsArgumentError);
    expect(() => btc.P2WPKH(data: btc.PaymentData(witness: parsed.witness, pubkey: other.publicKey)), throwsArgumentError);
    expect(() => btc.P2WPKH(data: btc.PaymentData(hash: Uint8List(32))), throwsArgumentError);
  });
}

class _FailOnSecondInput extends BtcCoin {
  int _calls = 0;

  @override
  String sign(String message) {
    if (++_calls == 2) throw StateError('Signing failed on the second input');
    return super.sign(message);
  }
}
