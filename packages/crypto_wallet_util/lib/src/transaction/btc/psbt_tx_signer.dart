import 'dart:typed_data';

import 'package:crypto_wallet_util/src/transaction/btc/psbt_tx_data.dart';
import 'package:crypto_wallet_util/src/type/tx_signer_type.dart';
import 'package:crypto_wallet_util/src/type/wallet_type.dart';
import 'package:crypto_wallet_util/utils.dart';

class _Prevout {
  final String scriptHex;
  final String fullOutputHex;
  final int value;
  final Uint8List? taprootOutputKey;
  final Uint8List? p2pkhPublicKeyHash;
  _Prevout(
    this.scriptHex,
    this.fullOutputHex,
    this.value,
    this.taprootOutputKey,
    this.p2pkhPublicKeyHash,
  );
}

/// PSBT transaction signer for Bitcoin Legacy and Taproot transactions
class PsbtTxSigner extends TxSigner {
  static const _validTaprootSighashTypes = <int>{
    0x00,
    0x01,
    0x02,
    0x03,
    0x81,
    0x82,
    0x83,
  };

  @override
  final PsbtTxData txData;

  PsbtTxSigner(WalletType wallet, this.txData) : super(wallet: wallet);
  @override
  PsbtTxData sign() {
    if (txData.isTaproot) {
      _signTaprootInputs();
    } else {
      _signLegacyInputs();
    }
    txData.isSigned = true;
    return txData;
  }

  /// Sign Legacy P2PKH transaction inputs
  void _signLegacyInputs() {
    // Check every signable input before writing the first signature.
    final psbt = txData.psbt;
    final prevouts = [
      for (int i = 0; i < psbt.inputs.length; i++)
        psbt.inputs[i].previousTransaction == null ? null : psbt.getInputUtxo(i),
    ];
    for (int i = 0; i < prevouts.length; i++) {
      final prevOutput = prevouts[i];
      if (prevOutput == null) continue;

      final sigHashHex = psbt.unsignedTransaction!.getSigHash(i, prevOutput.serialize(), false);
      final signature = wallet.sign(sigHashHex);
      psbt.addSignature(i, signature, wallet.publicKey.toStr());
    }
  }

  /// Gather every input's prevout scriptPubKey/amount (and, for Taproot,
  /// the tweaked x-only output key straight out of the P2TR scriptPubKey).
  /// BIP341 key-path sighash commits to every spent output, not just the
  /// one being signed, so this must cover *all* inputs regardless of which
  /// one is being signed or verified.
  List<_Prevout> _gatherPrevouts() {
    final prevouts = <_Prevout>[];
    for (int i = 0; i < txData.psbt.inputs.length; i++) {
      final output = txData.psbt.getInputUtxo(i);
      final scriptPubKey = output.scriptPubKey;
      prevouts.add(_Prevout(
        scriptPubKey.serialize(),
        output.serialize(),
        output.amount,
        scriptPubKey.isP2TR()
            ? Uint8List.fromList(scriptPubKey.commands[1])
            : null,
        scriptPubKey.isP2PKH()
            ? Uint8List.fromList(scriptPubKey.commands[2])
            : null,
      ));
    }
    return prevouts;
  }

  /// Sign Taproot P2TR transaction inputs
  void _signTaprootInputs() {
    final psbtInputs = txData.psbt.inputs;
    final prevouts = _gatherPrevouts();
    final prevOutScripts = prevouts.map((p) => p.scriptHex).toList();
    final prevOutValues = prevouts.map((p) => p.value).toList();

    // Validate/hash/sign all inputs before writing any signature so one bad
    // later input cannot leave a partially signed PSBT.
    final hashTypes = <int>[];
    final sigHashes = <String>[];
    for (int i = 0; i < psbtInputs.length; i++) {
      final hashType = psbtInputs[i].sighashType ?? 0x00;
      if (!_validTaprootSighashTypes.contains(hashType)) {
        throw ArgumentError('Invalid Taproot sighash type: $hashType');
      }
      hashTypes.add(hashType);
      sigHashes.add(txData.psbt.unsignedTransaction!.getTaprootSigHash(
        i,
        prevOutScripts,
        prevOutValues,
        hashType: hashType,
      ));
    }

    final signatures = <String>[];
    for (int i = 0; i < psbtInputs.length; i++) {
      final rawSignature = wallet.sign(sigHashes[i]);
      signatures.add(hashTypes[i] == 0x00
          ? rawSignature
          : '$rawSignature${hashTypes[i].toRadixString(16).padLeft(2, '0')}');
    }
    for (int i = 0; i < signatures.length; i++) {
      txData.psbt.setTaprootKeySpendSignature(i, signatures[i]);
    }
  }

  @override
  bool verify() {
    final psbtInputs = txData.psbt.inputs;
    if (psbtInputs.isEmpty) return false;

    final List<_Prevout> prevouts;
    try {
      prevouts = _gatherPrevouts();
    } catch (_) {
      return false;
    }
    final prevOutScripts = prevouts.map((p) => p.scriptHex).toList();
    final prevOutValues = prevouts.map((p) => p.value).toList();

    for (int i = 0; i < psbtInputs.length; i++) {
      final input = psbtInputs[i];

      if (txData.isTaproot) {
        final sig = input.taprootKeySpendSignature;
        final outputKey = prevouts[i].taprootOutputKey;
        if (sig == null || outputKey == null) return false;

        final Uint8List signatureBytes;
        try {
          signatureBytes = fromHex(sig);
        } catch (_) {
          return false;
        }
        if (signatureBytes.length != 64 && signatureBytes.length != 65) {
          return false;
        }

        final signatureHashType =
            signatureBytes.length == 65 ? signatureBytes.last : 0x00;
        if (!_validTaprootSighashTypes.contains(signatureHashType) ||
            (signatureBytes.length == 65 && signatureHashType == 0x00) ||
            (input.sighashType != null &&
                input.sighashType != signatureHashType)) {
          return false;
        }

        final String sigHashHex;
        try {
          sigHashHex = txData.psbt.unsignedTransaction!.getTaprootSigHash(
            i,
            prevOutScripts,
            prevOutValues,
            hashType: signatureHashType,
          );
        } catch (_) {
          return false;
        }
        final rawSignature =
            dynamicToString(signatureBytes.sublist(0, 64));
        try {
          if (!Schnorr.verify(outputKey, rawSignature, sigHashHex)) return false;
        } catch (_) {
          return false;
        }
      } else {
        final partialSigs = input.partialSigs;
        if (partialSigs == null || partialSigs.length != 2) return false;
        final signature = partialSigs[0];
        final Uint8List signatureBytes;
        final Uint8List publicKey;
        try {
          signatureBytes = fromHex(signature);
          publicKey = fromHex(partialSigs[1]);
        } catch (_) {
          return false;
        }
        if (signatureBytes.isEmpty || signatureBytes.last != 0x01) {
          return false;
        }
        final expectedPublicKeyHash = prevouts[i].p2pkhPublicKeyHash;
        if (expectedPublicKeyHash == null ||
            dynamicToString(sha160fromByte(publicKey)) !=
                dynamicToString(expectedPublicKeyHash)) {
          return false;
        }

        final sigHashHex = txData.psbt.unsignedTransaction!.getSigHash(
          i,
          prevouts[i].fullOutputHex,
          false,
        );
        if (!EcdaSignature.verifyDerWithHashType(
            sigHashHex, publicKey, signature)) {
          return false;
        }
      }
    }
    return true;
  }
}
