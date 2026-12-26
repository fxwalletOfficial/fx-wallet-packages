import 'dart:typed_data';

import 'package:crypto_wallet_util/src/forked_lib/cosmos_dart/cosmos_dart.dart';
import 'package:crypto_wallet_util/src/transaction/cosmos/tx_data.dart';
import 'package:crypto_wallet_util/src/type/type.dart';
import 'package:crypto_wallet_util/src/utils/utils.dart';
import 'package:protobuf/protobuf.dart' show GeneratedMessageGenericExtensions;

/// Require [CosmosTxData] and wallet.
class CosmosTxSigner extends TxSigner {
  @override
  final CosmosTxData txData;

  CosmosTxSigner(WalletType wallet, this.txData) : super(wallet: wallet);

  @override
  String sign() {
    final request = CosmosSigningRequest(txData, wallet.publicKey);
    final signature = wallet.sign(request.message);
    final encoded = request.applySignature(signature);
    txData.message = request.message;
    txData.signature = signature;
    txData.isSigned = true;
    return encoded;
  }
}

/// A single Cosmos transaction prepared for a local or external signer. Holds no wallet.
final class CosmosSigningRequest {
  static final _baseUnits = RegExp(r'^[0-9]+$');
  final Uint8List _key;
  final SignerData _signer;
  late final TxBuilder _builder;
  late final TxEncoder _encoder;
  late final Any _encodedKey;
  late final SignMode signMode;

  /// Hex of the exact sign bytes, before the wallet's SHA-256 step.
  late final String message;
  bool _applied = false;

  CosmosSigningRequest(CosmosTxData data, Uint8List publicKey)
      : _key = Uint8List.fromList(publicKey),
        _signer = data.data {
    if (_key.length != 33 || (_key.first != 2 && _key.first != 3)) throw const FormatException('Invalid Cosmos public key');
    final config = data.config ??= DefaultTxConfig.create();
    signMode = config.defaultSignMode();
    final fee = data.fee ??= Fee(gasLimit: 250000.toInt64());
    if (!fee.hasGasLimit() || fee.gasLimit <= 0) throw Exception('Invalid fees: invalid gas amount specified');
    if (data.msgs.isEmpty) throw const FormatException('Missing Cosmos messages');
    for (final msg in data.msgs) {
      if (msg is MsgSend) _checkCoins(msg.amount);
      if (msg is MsgMultiSend) {
        if (msg.inputs.isEmpty || msg.outputs.isEmpty) throw const FormatException('Missing Cosmos inputs or outputs');
        for (final input in msg.inputs) {
          _checkCoins(input.coins);
        }
        for (final output in msg.outputs) {
          _checkCoins(output.coins);
        }
      }
    }
    if (fee.amount.isNotEmpty) _checkCoins(fee.amount, fee: true);

    _encodedKey = Codec.serialize(CosmosPubKey.create()..key = _key);
    // setMsgs serializes immediately. setFeeAmount retains the supplied protobuf objects.
    _builder = config.newTxBuilder()
      ..setMsgs(data.msgs)
      ..setSignatures([_signature()])
      ..setMemo(data.memo)
      ..setFeeAmount(fee.deepCopy().amount)
      ..setFeePayer(fee.payer)
      ..setFeeGranter(fee.granter)
      ..setGasLimit(fee.gasLimit);
    message = dynamicToString(config.signModeHandler().getSignBytes(signMode, _signer, _builder.getTx()));
    _encoder = config.txEncoder();
  }

  static void _checkCoins(List<CosmosCoin> coins, {bool fee = false}) {
    if (coins.isEmpty) throw const FormatException('Missing Cosmos amount');
    for (final coin in coins) {
      // IBC and token factory denoms are case-sensitive and can contain slashes.
      if (coin.denom.isEmpty || coin.denom.contains(RegExp(r'\s'))) throw const FormatException('Invalid Cosmos denom');
      final amount = coin.amount;
      if (fee && amount == '0') continue;
      if (!_baseUnits.hasMatch(amount) || BigInt.parse(amount) <= BigInt.zero) throw const FormatException('Invalid Cosmos base units');
    }
  }

  SignatureV2 _signature([Uint8List? bytes]) => SignatureV2(
    pubKey: _encodedKey,
    data: SingleSignatureData(signMode: signMode, signature: bytes),
    sequence: _signer.sequence,
  );

  /// Verify a compact signature against this request and return the encoded TxRaw hex.
  String applySignature(String signature) {
    if (_applied) throw StateError('Cosmos signature already applied');
    final digest = getSHA256Digest(dynamicToUint8List(message));
    if (!isHexString(complete0xHex(signature), length: 64) || !EcdaSignature.verify(dynamicToString(digest), _key, signature)) {
      throw const FormatException('Invalid Cosmos signature');
    }
    _builder.setSignatures([_signature(dynamicToUint8List(signature))]);
    final encoded = dynamicToString(_encoder(_builder.getTx()));
    _applied = true;
    return encoded;
  }
}
