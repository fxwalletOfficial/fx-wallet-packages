import 'package:crypto_wallet_util/src/type/type.dart';
import 'package:crypto_wallet_util/src/config/config.dart';
import 'package:crypto_wallet_util/src/utils/utils.dart';

import 'package:crypto_wallet_util/src/forked_lib/psbt/psbt.dart';
import 'package:crypto_wallet_util/src/forked_lib/psbt/utils/address_type.dart'
    as address_type;
import 'package:crypto_wallet_util/src/forked_lib/psbt/utils/converter.dart';
import 'package:crypto_wallet_util/src/forked_lib/bitcoin_flutter/bitcoin_flutter.dart'
    as bitcoin;

class PsbtTxData extends TxData {
  final PSBT psbt;
  final bool isTaproot;
  final String chain;
  final bool isTestnet;
  String unsignedPsbt = '';

  PsbtTxData(this.psbt, this.unsignedPsbt, this.isTaproot,
      {this.chain = 'btc', this.isTestnet = false});

  /// gas fee
  int get fee => psbt.fee;

  /// Total paid to external outputs, or the first output for a self-transfer.
  int get transferAmount =>
      psbt.getTransferAmount(isTestnet: isTestnet, chain: chain);

  /// First non-change address in transaction order.
  String get transferAddress => _transferAddress(payments);

  String _transferAddress(List<Map<String, dynamic>> recipients) {
    if (recipients.isNotEmpty) return recipients.first['address'] as String;
    // Match getTransferAmount's fallback when every output belongs to the sender.
    return psbt.unsignedTransaction!.outputs.first.getAddress(isTestnet: isTestnet, chain: chain);
  }

  List<Map<String, dynamic>> get payments {
    final inputAddresses = psbt.getInputAddresses(isTestnet: isTestnet, chain: chain).toSet();
    final recipients = <Map<String, dynamic>>[];
    for (final output in psbt.unsignedTransaction!.outputs) {
      final address = output.getAddress(isTestnet: isTestnet, chain: chain);
      if (!inputAddresses.contains(address)) {
        recipients.add({'address': address, 'amount': output.amount});
      }
    }
    return recipients;
  }

  Origin get origin =>
      getOrigin(unsignedPsbt, chain: chain, isTestnet: isTestnet);

  static PsbtTxData fromHash(String hash,
      {bool isTaproot = false, String chain = 'btc', bool isTestnet = false}) {
    return PsbtTxData(PSBT.parse(hash), hash, isTaproot,
        chain: chain, isTestnet: isTestnet);
  }

  static Origin getOrigin(String psbtHex,
      {String chain = 'btc', bool isTestnet = false}) {
    final psbt = PSBT.parse(psbtHex);
    final unsignedTx = psbt.unsignedTransaction!;
    final chainConf = getChainConfig(chain);
    final networkType =
        (isTestnet ? chainConf.testnet.networkType : chainConf.mainnet.networkType);
    final pkhVersion = networkType?.pubKeyHash ?? 0x00;
    final shVersion = networkType?.scriptHash ?? 0x05;
    final hrp = networkType?.bech32 ?? 'bc';

    // Extract inputs from PSBT
    final inputs = <OriginInput>[];
    for (int i = 0; i < psbt.inputs.length; i++) {
      final psbtInput = psbt.inputs[i];
      final txInput = unsignedTx.inputs[i];

      // Handle cases where witnessUtxo might be null
      double value = 0.0;
      String address = '';

      if (psbtInput.witnessUtxo != null) {
        value = psbtInput.witnessUtxo!.amount / 100000000;
        address = psbtInput.witnessUtxo!.scriptPubKey.getAddress(
            pubKeyHashVersion: pkhVersion,
            scriptHashVersion: shVersion,
            bech32Hrp: hrp);
      } else if (psbtInput.previousTransaction != null) {
        // Fallback to previous transaction if available
        final prevTx = psbtInput.previousTransaction!;
        final outputIndex = txInput.index;
        if (outputIndex < prevTx.outputs.length) {
          final output = prevTx.outputs[outputIndex];
          value = output.amount / 100000000;
          address = output.getAddress(isTestnet: isTestnet, chain: chain);
        } else {
          // ignore: avoid_print
          print('Warning: PSBT input $i has invalid output index');
          value = 0.0;
          address = 'unknown';
        }
      } else {
        // If neither witnessUtxo nor previousTransaction is available,
        // we can't determine the exact amount and address
        // ignore: avoid_print
        print('Warning: PSBT input $i has no witnessUtxo or previousTransaction');
        value = 0.0;
        address = 'unknown';
      }

      inputs.add(OriginInput(
        prevout: Prevout(
          hash: txInput.transactionHash,
          index: txInput.index,
        ),
        sequence: txInput.sequence,
        // Default coin info - would need external data source for accurate info
        coin: Coin(
          version: 2,
          height: 0, // Unknown from PSBT
          value: value, // May not be available
          address: address, // May not be available
          coinbase: false, // Unknown from PSBT
        ),
        path: Path(
          account: null, // May be available in derivation path
          change: false, // Unknown from PSBT
        ),
      ));
    }

    // Extract outputs from PSBT
    final outputs = <OriginOutput>[];
    for (final output in unsignedTx.outputs) {
      outputs.add(OriginOutput(
        address: output.getAddress(isTestnet: isTestnet, chain: chain),
        amount: (output.amount / 100000000), // Convert satoshis to BTC
        path: null, // May be available in PSBT output data
        value: output.amount.toString(),
      ));
    }

    return Origin(
      status: 'success',
      code: 20000,
      fee: 0.0,
      rate: 0,
      mtime: DateTime.now().millisecondsSinceEpoch ~/ 1000, // useless data
      version: Converter.littleEndianToInt(Converter.hexToBytes(unsignedTx.version)),
      inputs: inputs,
      outputs: outputs,
      locktime: Converter.littleEndianToInt(Converter.hexToBytes(unsignedTx.lockTime)),
      hex: psbtHex,
    );
  }

  String getSignedTxHex() {
    if (!isSigned) {
      throw Exception('Transaction is not signed');
    }
    final chainConf = isTestnet
        ? getChainConfig(chain).testnet
        : getChainConfig(chain).mainnet;
    if (isTaproot) {
      final btcTx = bitcoin.Transaction();
      final originTx = getOrigin(unsignedPsbt, chain: chain, isTestnet: isTestnet);

      btcTx.setVersion(originTx.version);
      btcTx.setLocktime(originTx.locktime);

      final inputs = originTx.inputs;
      final outputs = originTx.outputs;

      List signatures = [];
      signatures = psbt.inputs.map((e) => e.taprootKeySpendSignature).toList();

      for (int i = 0; i < inputs.length; i++) {
        final prevoutHash = dynamicToUint8List(inputs[i].prevout.hash)
            .reversed
            .toList()
            .toUint8List();

        final value =
            NumberUtil.numberPowToInt(value: inputs[i].coin.value, pow: 8);
        final script = bitcoin.Address.addressToOutputScript(
            inputs[i].coin.address, chainConf.networkType);

        btcTx.addInput(prevoutHash, inputs[i].prevout.index,
            sequence: inputs[i].sequence, value: value, prevoutScript: script);
      }

      for (var i = 0; i < outputs.length; i++) {
        final item = outputs[i];
        final address = item.address;
        final amount = NumberUtil.numberPowToInt(value: item.amount, pow: 8);
        final outputScript = bitcoin.Address.addressToOutputScript(
            address, chainConf.networkType);
        btcTx.addOutput(outputScript, amount);
      }

      for (var i = 0; i < inputs.length; i++) {
        btcTx.signSchnorrHd(vin: i, sig: fromHex(signatures[i] as String));
      }

      return btcTx.toHex();
    } else {
      return psbt
          .getSignedTransaction(address_type.BtcAddressType.p2pkh)
          .serialize();
    }
  }

  @override
  Map<String, dynamic> toBroadcast() {
    return {
      'psbt': getSignedTxHex(),
    };
  }

  @override
  Map<String, dynamic> toJson() {
    final recipients = payments;
    return {
      'fee': fee,
      'transferAmount': transferAmount,
      'transferAddress': _transferAddress(recipients),
      'payments': recipients,
    };
  }
}
