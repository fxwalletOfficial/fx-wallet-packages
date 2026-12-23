import 'dart:typed_data';

import 'package:test/test.dart';

import 'package:crypto_wallet_util/wallets.dart';
import 'package:crypto_wallet_util/utils.dart';
import 'package:crypto_wallet_util/src/transaction/btc/psbt_tx_data.dart';
import 'package:crypto_wallet_util/src/transaction/btc/psbt_tx_signer.dart';
import 'package:crypto_wallet_util/src/forked_lib/psbt/psbt.dart';
import 'package:crypto_wallet_util/src/forked_lib/psbt/transaction/transaction.dart';
import 'package:crypto_wallet_util/src/forked_lib/psbt/transaction/transaction_input.dart';
import 'package:crypto_wallet_util/src/forked_lib/psbt/transaction/transaction_output.dart';
import 'package:crypto_wallet_util/src/forked_lib/psbt/transaction/script_public_key.dart';
import 'package:crypto_wallet_util/src/forked_lib/psbt/utils/converter.dart';

/// Regression tests for F9: PsbtTxSigner.verify() previously only checked
/// that `partialSigs` was non-empty for legacy P2PKH inputs, not that the
/// DER signature actually satisfies the sighash. This builds a
/// self-consistent one-input legacy PSBT so a real sign+verify (and tamper
/// negative control) is possible.
void main() async {
  const mnemonic =
      'few tag video grain jealous light tired vapor shed festival shine tag';
  final wallet = await BtcCoin.fromMnemonic(mnemonic);

  PsbtTxData buildLegacyTxData() {
    final scriptPubKey = ScriptPublicKey([
      0x76,
      0xa9,
      sha160fromByte(wallet.publicKey),
      0x88,
      0xac,
    ]);

    final prevTx = Transaction.forSending(
      [TransactionInput.forSending('b2' * 32, 0)],
      [
        TransactionOutput(
            Converter.intToLittleEndianBytes(100000, 8), scriptPubKey)
      ],
      false,
      version: 2,
    );
    final input = TransactionInput.forSending(prevTx.transactionHash, 0);
    final output = TransactionOutput(
      Converter.intToLittleEndianBytes(50000, 8),
      scriptPubKey,
    );
    final unsignedTx =
        Transaction.forSending([input], [output], false, version: 2);
    final unsignedTxHex = unsignedTx.serializeLegacy();

    final psbtMap = {
      'global': {'00': unsignedTxHex},
      'inputs': [
        {'00': prevTx.serializeLegacy()}
      ],
      'outputs': [
        {}
      ],
    };

    final psbt = PSBT(psbtMap);
    return PsbtTxData(psbt, '', false);
  }

  test('sign + verify succeeds for a genuine P2PKH input', () {
    final txData = buildLegacyTxData();
    final signer = PsbtTxSigner(wallet, txData);
    signer.sign();
    final input = txData.psbt.inputs[0];
    final prevout = input
        .previousTransaction!
        .outputs[txData.psbt.unsignedTransaction!.inputs[0].index];
    expect(prevout.scriptPubKey.isP2PKH(), isTrue);
    expect(
      Converter.bytesToHex(prevout.scriptPubKey.commands[2]),
      Converter.bytesToHex(sha160fromByte(wallet.publicKey)),
    );
    expect(input.partialSigs![1], Converter.bytesToHex(wallet.publicKey));
    expect(signer.verify(), isTrue);
    expect(txData.getSignedTxHex, returnsNormally);
  });

  test('verify fails when the DER signature is tampered', () {
    final txData = buildLegacyTxData();
    final signer = PsbtTxSigner(wallet, txData);
    signer.sign();

    final input = txData.psbt.inputs[0];
    final sig = input.partialSigs![0];
    final tamperedByte =
        (int.parse(sig.substring(0, 2), radix: 16) ^ 0xff).toRadixString(16).padLeft(2, '0');
    // Overwrite the partial sig directly (bypasses re-deriving from a key).
    input.partialSigs![0] = tamperedByte + sig.substring(2);

    expect(signer.verify(), isFalse);
  });

  test('verify and finalization reject a mismatched sighash suffix', () {
    final txData = buildLegacyTxData();
    final signer = PsbtTxSigner(wallet, txData);
    signer.sign();

    final signature = fromHex(txData.psbt.inputs[0].partialSigs![0]);
    expect(signature.last, 0x01);
    signature[signature.length - 1] = 0x02;
    txData.psbt.inputs[0].partialSigs![0] = dynamicToString(signature);

    expect(signer.verify(), isFalse);
    expect(txData.getSignedTxHex, throwsException);
  });

  test('verify and finalization reject non-canonical padded DER', () {
    final txData = buildLegacyTxData();
    final signer = PsbtTxSigner(wallet, txData);
    signer.sign();

    final signature = fromHex(txData.psbt.inputs[0].partialSigs![0]);
    expect(signature[4] & 0x80, 0);
    final nonCanonical = Uint8List.fromList([
      ...signature.sublist(0, 4),
      0,
      ...signature.sublist(4),
    ]);
    nonCanonical[1] += 1;
    nonCanonical[3] += 1;
    txData.psbt.inputs[0].partialSigs![0] = dynamicToString(nonCanonical);

    expect(signer.verify(), isFalse);
    expect(txData.getSignedTxHex, throwsException);
  });

  test('verify rejects a valid signature/public-key pair that does not own '
      'the P2PKH prevout', () async {
    final txData = buildLegacyTxData();
    final signer = PsbtTxSigner(wallet, txData);
    signer.sign();

    final otherWallet = await BtcCoin.fromMnemonic(
      'abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon about',
    );
    final unsignedInput = txData.psbt.unsignedTransaction!.inputs[0];
    final prevOutput =
        txData.psbt.inputs[0].previousTransaction!.outputs[unsignedInput.index];
    final sigHashHex = txData.psbt.unsignedTransaction!.getSigHash(
      0,
      prevOutput.serialize(),
      false,
    );

    txData.psbt.inputs[0].partialSigs!
      ..clear()
      ..addAll([
        otherWallet.sign(sigHashHex),
        Converter.bytesToHex(otherWallet.publicKey),
      ]);

    expect(signer.verify(), isFalse);
  });
}
