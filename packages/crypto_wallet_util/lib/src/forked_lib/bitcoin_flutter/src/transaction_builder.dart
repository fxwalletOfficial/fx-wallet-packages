import 'dart:typed_data';

import 'package:crypto_wallet_util/src/utils/bip32/bip32.dart' show NetworkType;
import 'package:collection/collection.dart' show ListEquality;
import 'package:hex/hex.dart';

import '../src/address.dart';
import '../src/classify.dart';
import '../../../utils/bip32/src/utils/ecpair.dart';
import '../src/models/networks.dart';
import '../src/payments/index.dart' show PaymentData;
import '../src/payments/p2pkh.dart';
import '../src/payments/p2sh.dart';
import '../src/payments/p2wpkh.dart';
import '../src/transaction.dart';
import '../src/utils/script.dart' as bscript;

class TransactionBuilder {
  late NetworkType network;
  late int maximumFeeRate;
  List<Input>? _inputs;
  late Transaction _tx;
  final Map _prevTxSet = {};

  TransactionBuilder({NetworkType? network, int? maximumFeeRate}) {
    this.network = network ?? bitcoin;
    this.maximumFeeRate = maximumFeeRate ?? 2500;
    _inputs = [];
    _tx = Transaction();
    _tx.version = 2;
  }

  List<Input>? get inputs => _inputs;

  factory TransactionBuilder.fromTransaction(Transaction transaction, [NetworkType? network]) {
    final txb = TransactionBuilder(network: network);

    txb.setVersion(transaction.version!);
    txb.setLockTime(transaction.locktime!);

    for (var txOut in transaction.outs) {
      txb.addOutput(txOut.script, txOut.value);
    }
    for (var txIn in transaction.ins) {
      txb._addInputUnsafe(txIn.hash!, txIn.index, Input(sequence: txIn.sequence, script: txIn.script, witness: txIn.witness));
    }

    return txb;
  }

  void setVersion(int version) {
    if (version < 0 || version > 0xFFFFFFFF) throw ArgumentError('Expected Uint32');
    _tx.version = version;
  }

  bool setLockTime(int locktime) {
    if (locktime < 0 || locktime > 0xFFFFFFFF) throw ArgumentError('Expected Uint32');

    // if any signatures exist, throw
    if (_inputs!.map((input) {
      if (input.signatures == null) return false;
      return input.signatures!.map((s) {
        return s != null;
      }).contains(true);
    }).contains(true)) {
      throw ArgumentError('No, this would invalidate signatures');
    }
    _tx.locktime = locktime;
    return true;
  }

  int addOutput(dynamic data, int? value) {
    var scriptPubKey;
    if (data is String) {
      scriptPubKey = Address.addressToOutputScript(data, network);
    } else if (data is Uint8List) {
      scriptPubKey = data;
    } else {
      throw ArgumentError('Address invalid');
    }
    if (!_canModifyOutputs()) {
      throw ArgumentError('No, this would invalidate signatures');
    }
    return _tx.addOutput(scriptPubKey, value);
  }

  int addOutputAt(dynamic data, int value, int at) {
    var scriptPubKey;
    if (data is String) {
      scriptPubKey = Address.addressToOutputScript(data, network);
    } else if (data is Uint8List) {
      scriptPubKey = data;
    } else {
      throw ArgumentError('Address invalid');
    }
    if (!_canModifyOutputs()) throw ArgumentError('No, this would invalidate signatures');

    return _tx.addOutputAt(scriptPubKey, value, at);
  }

  int addInput(dynamic txHash, int? vout, [int? sequence, Uint8List? prevOutScript]) {
    if (!_canModifyInputs()) {
      throw ArgumentError('No, this would invalidate signatures');
    }
    Uint8List hash;
    var value;
    if (txHash is String) {
      hash = Uint8List.fromList(HEX.decode(txHash).reversed.toList());
    } else if (txHash is Uint8List) {
      hash = txHash;
    } else if (txHash is Transaction) {
      final txOut = txHash.outs[vout!];
      prevOutScript = txOut.script;
      value = txOut.value;
      hash = txHash.getHash();
    } else {
      throw ArgumentError('txHash invalid');
    }
    return _addInputUnsafe(hash, vout, Input(sequence: sequence, prevOutScript: prevOutScript, value: value));
  }

  dynamic sign({required int vin, required ECPair keyPair, String? prevOutScriptType, Uint8List? redeemScript, int? witnessValue, Uint8List? witnessScript, int? hashType}) {
    hashType ??= SIGHASH_ALL;
    final ourPubKey = keyPair.publicKey;
    final signatureHash = generateSignRaw(
      vin: vin,
      ourPubKey: ourPubKey,
      netWork: keyPair.network,
      prevOutScriptType: prevOutScriptType,
      redeemScript: redeemScript,
      witnessValue: witnessValue,
      witnessScript: witnessScript,
      hashType: hashType,
    );
    final input = _inputs![vin];
    // enforce in order signing of public keys
    var signed = false;
    for (var i = 0; i < input.pubkeys!.length; i++) {
      if (HEX.encode(ourPubKey!).compareTo(HEX.encode(input.pubkeys![i]!)) != 0) continue;
      if (input.signatures![i] != null) throw ArgumentError('Signature already exists');

      final signature = keyPair.sign(signatureHash);
      input.signatures![i] = bscript.encodeSignature(signature, hashType);
      signed = true;
    }

    if (!signed) throw ArgumentError('Key pair cannot sign for this input');
  }

  Uint8List generateSignRaw({
    required int vin,
    Uint8List? ourPubKey,
    NetworkType? netWork,
    String? prevOutScriptType,
    Uint8List? redeemScript,
    int? witnessValue,
    Uint8List? witnessScript,
    int? hashType,
  }) {
    if (netWork.toString() != network.toString()) throw ArgumentError('Inconsistent network');
    if (vin < 0 || vin >= _inputs!.length) throw ArgumentError('No input at index: $vin');
    if (ourPubKey == null) throw ArgumentError('Missing public key');
    hashType ??= SIGHASH_ALL;
    if (_needsOutputs(hashType)) throw ArgumentError('Transaction needs outputs');

    final input = _inputs![vin];
    if (witnessValue != null && input.value != null && input.value != witnessValue) throw ArgumentError('Input did not match witnessValue');
    if (input.redeemScript != null && redeemScript != null && !const ListEquality<int>().equals(input.redeemScript, redeemScript)) {
      throw ArgumentError('Inconsistent redeemScript');
    }

    if (!_canSign(input)) {
      // When the caller provided the parent, bind both signing paths to its
      // actual output. Legacy hash-only callers still derive the P2PKH script.
      final previous = input.prevOutScript;
      final script = redeemScript ?? previous ?? pubkeyToOutputScript(ourPubKey)!;
      final expanded = OutputBase.expandOutput(script, ourPubKey);
      if (expanded.pubkeys == null) throw ArgumentError('Unsupported input or redeemScript');
      final isWitness = expanded.type == SCRIPT_TYPES['P2WPKH'];
      if (isWitness && (witnessValue ?? input.value) == null) throw ArgumentError('Missing witness value');
      if (redeemScript != null) {
        final p2sh = P2SH(data: PaymentData(output: previous, redeem: PaymentData(output: redeemScript)), network: network);
        input.redeemScript = redeemScript;
        input.redeemScriptType = expanded.type;
        input.prevOutType = SCRIPT_TYPES['P2SH'];
        input.prevOutScript = p2sh.data.output;
        input.signType = expanded.type;
        input.maxSignatures = expanded.maxSignatures;
      } else {
        input.prevOutType = expanded.type;
      }
      input.value ??= witnessValue;
      input.hasWitness = isWitness;
      input.signScript = isWitness ? pubkeyToOutputScript(ourPubKey) : script;
      input.pubkeys = expanded.pubkeys;
      input.signatures ??= expanded.signatures;
    } else if (!const ListEquality<int>().equals(input.pubkeys!.first, ourPubKey)) {
      throw ArgumentError('Key pair cannot sign for this input');
    }

    if (input.hasWitness || (hashType & SIGHASH_BITCOINCASHBIP143) != 0) {
      return _tx.hashForWitnessV0(vin, input.signScript!, input.value!, hashType);
    }
    return _tx.hashForSignature(vin, input.signScript, hashType);
  }

  dynamic applySignedRaw(int vin, Uint8List signature, {int? hashType}) async {
     var signed = false;
     final input = _inputs![vin];
     hashType = hashType ?? SIGHASH_ALL;
    for (var i = 0; i < input.pubkeys!.length; i++) {
      // if (HEX.encode(ourPubKey!).compareTo(HEX.encode(input.pubkeys![i]!)) != 0) continue;
      if (input.signatures![i] != null) throw ArgumentError('Signature already exists');
      input.signatures![i] = signature;
      signed = true;
    }

    if (!signed) throw ArgumentError('Key pair cannot sign for this input');
  }


  Transaction _build(bool allowIncomplete) {
    if (!allowIncomplete) {
      if (_tx.ins.isEmpty) throw ArgumentError('Transaction has no inputs');
      if (_tx.outs.isEmpty) throw ArgumentError('Transaction has no outputs');
    }

    final tx = Transaction.clone(_tx);

    for (var i = 0; i < _inputs!.length; i++) {
      final input = _inputs![i];
      if (input.pubkeys != null && input.signatures != null && input.pubkeys!.isNotEmpty && input.signatures!.isNotEmpty) {
        final result = buildByType(input.prevOutType, input, allowIncomplete, network);
        if (result == null) {
          if (!allowIncomplete && input.prevOutType == SCRIPT_TYPES['NONSTANDARD']) throw ArgumentError('Unknown input type');
          if (!allowIncomplete) throw ArgumentError('Not enough information');

          continue;
        }

        tx.setInputScript(i, result.input);
        tx.setWitness(i, result.witness);
      } else if (!allowIncomplete) {
        throw ArgumentError('Transaction is not complete');
      }
    }

    if (!allowIncomplete) {
      // do not rely on this, its merely a last resort
      if (_overMaximumFees(tx.virtualSize())!) throw ArgumentError('Transaction has absurd fees');
    }

    return tx;
  }

  Transaction build() {
    return _build(false);
  }

  Transaction buildIncomplete() {
    return _build(true);
  }

  bool? _overMaximumFees(int bytes) {
    var incoming = _inputs!.fold(0, (dynamic cur, acc) => cur + (acc.value ?? 0));
    var outgoing = _tx.outs.fold(0, (dynamic cur, acc) => cur + (acc.value ?? 0));
    var fee = incoming - outgoing;
    var feeRate = fee ~/ bytes;
    return feeRate > maximumFeeRate;
  }

  bool _canModifyInputs() {
    return _inputs!.every((input) {
      if (input.signatures == null) return true;
      return input.signatures!.every((signature) {
        if (signature == null) return true;
        return _signatureHashType(signature) & SIGHASH_ANYONECANPAY != 0;
      });
    });
  }

  bool _canModifyOutputs() {
    final nInputs = _tx.ins.length;
    final nOutputs = _tx.outs.length;
    return _inputs!.every((input) {
      if (input.signatures == null) return true;
      return input.signatures!.every((signature) {
        if (signature == null) return true;
        final hashType = _signatureHashType(signature);
        final hashTypeMod = hashType & 0x1f;
        if (hashTypeMod == SIGHASH_NONE) return true;

        // if SIGHASH_SINGLE is set, and nInputs > nOutputs, some signatures would be invalidated by the addition of more outputs
        if (hashTypeMod == SIGHASH_SINGLE) return nInputs <= nOutputs;

        return false;
      });
    });
  }

  bool _needsOutputs(int signingHashType) {
    if (signingHashType == SIGHASH_ALL) return _tx.outs.isEmpty;

    // if inputs are being signed with SIGHASH_NONE, we don't strictly need outputs
    // .build() will fail, but .buildIncomplete() is OK
    return (_tx.outs.isEmpty) && _inputs!.map((input) {
      if (input.signatures == null || input.signatures!.isEmpty) return false;

      return input.signatures!.map((signature) {
        if (signature == null) return false; // no signature, no issue
        final hashType = _signatureHashType(signature);
        if (hashType & SIGHASH_NONE != 0) {
          return false;
        } // SIGHASH_NONE doesn't care about outputs
        return true; // SIGHASH_* does care
      }).contains(true);
    }).contains(true);
  }

  bool _canSign(Input input) {
    return input.signScript != null &&
      input.pubkeys != null &&
      input.signatures != null &&
      input.signatures!.length == input.pubkeys!.length &&
      input.pubkeys!.isNotEmpty &&
      (input.hasWitness == false || input.value != null);
  }

  int _addInputUnsafe(Uint8List hash, int? vout, Input options) {
    var txHash = HEX.encode(hash);
    Input input;
    if (isCoinbaseHash(hash)) throw ArgumentError('coinbase inputs not supported');

    final prevTxOut = '$txHash:$vout';
    if (_prevTxSet[prevTxOut] != null) throw ArgumentError('Duplicate TxOut: $prevTxOut');


    // if an input value was given, retain it
    if (options.script != null) {
      input = Input.expandInput(options.script!, options.witness ?? EMPTY_WITNESS);
    } else {
      input = Input();
    }

    // derive what we can from the previous transactions output script
    if (options.value != null) input.value = options.value;
    if (input.prevOutScript == null && options.prevOutScript != null) {
      if (input.pubkeys == null && input.signatures == null) {
        var expanded = OutputBase.expandOutput(options.prevOutScript);
        if (expanded.pubkeys != null && expanded.pubkeys!.isNotEmpty) {
          input.pubkeys = expanded.pubkeys;
          input.signatures = expanded.signatures;
        }
      }
      input.prevOutScript = options.prevOutScript;
      input.prevOutType = classifyOutput(options.prevOutScript!);
    }
    var vin = _tx.addInput(hash, vout, sequence: options.sequence, scriptSig: options.script);
    _inputs!.add(input);
    _prevTxSet[prevTxOut] = true;
    return vin;
  }

  int _signatureHashType(Uint8List buffer) {
    return buffer.last;
  }

  Transaction? get tx => _tx;

  Map get prevTxSet => _prevTxSet;
}

PaymentData? buildByType(String? type, Input input, bool allowIncomplete, NetworkType? network) {
  if (type == SCRIPT_TYPES['P2PKH']) return P2PKH(data: PaymentData(pubkey: input.pubkeys![0], signature: input.signatures![0]), network: network).data;
  if (type == SCRIPT_TYPES['P2WPKH']) return P2WPKH(data: PaymentData(pubkey: input.pubkeys![0], signature: input.signatures![0]), network: network).data;
  if (type == SCRIPT_TYPES['P2SH']) {
    final redeem = buildByType(input.redeemScriptType, input, allowIncomplete, network);

    if (redeem == null) return null;

    return P2SH(
      data: PaymentData(redeem: PaymentData(
        output: redeem.output ?? input.redeemScript,
        input: redeem.input,
        witness: redeem.witness
      )),
      network: network
    ).data;
  }

  return null;
}

Uint8List? pubkeyToOutputScript(Uint8List? pubkey, [NetworkType? nw]) {
  var network = nw ?? bitcoin;
  var p2pkh = P2PKH(data: PaymentData(pubkey: pubkey), network: network);
  return p2pkh.data.output;
}
