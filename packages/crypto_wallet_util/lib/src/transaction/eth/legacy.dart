import 'dart:typed_data';

import 'package:crypto_wallet_util/src/utils/utils.dart';
import 'lib/eth_lib.dart';
import 'lib/rlp.dart' as rlp;
import 'lib/transaction_codec.dart';
import './tx_data.dart';

class LegacyTxData extends EthTxData {
  LegacyTxData({required super.data, required super.network})
      : super(txType: EthTxType.legacy);

  @override
  List raw() {
    return [
      intToBuffer(data.nonce),
      intToBuffer(data.gasPrice),
      intToBuffer(data.gasLimit),
      dynamicToUint8List(data.to),
      intToBuffer(data.value),
      dynamicToUint8List(data.data),
      data.v == null ? Uint8List.fromList([]) : intToBuffer(data.v),
      data.r == null ? Uint8List.fromList([]) : intToBuffer(data.r),
      data.s == null ? Uint8List.fromList([]) : intToBuffer(data.s)
    ];
  }

  @override
  Uint8List serialize({bool sig = true}) {
    final fields = raw();
    if (sig && hasOuterSignature(data, legacyChainId: network.chainId)) return rlp.encode(fields);
    final payload = fields.sublist(0, 6);
    if (network.chainId > 0) {
      payload.addAll([intToBuffer(network.chainId), Uint8List(0), Uint8List(0)]);
    }
    return rlp.encode(payload);
  }

  String signIng(Uint8List privateKey) {
    final result = EcdaSignature.signForEth(getMessageToSign(), privateKey);
    final v = legacySignatureV(network.chainId, result.v - 27);
    return "${v.toRadixString(16)}&${result.r.toStr()}&${result.s.toStr()}";
  }

  @override
  Map<String, dynamic> toBroadcast() {
    return {'signature': signature};
  }

  @override
  Map<String, dynamic> toJson() {
    return {
      'nonce': data.nonce,
      'gasPrice': data.gasPrice,
      'gasLimit': data.gasLimit,
      'to': data.to,
      'value': data.value,
      'data': data.data,
      'v': data.v,
      'r': data.r,
      's': data.s,
    };
  }

  factory LegacyTxData.deserialize(String hash, {int? chainId}) {
    final fields = transactionFields(hash);
    if (fields.length != 6 && fields.length != 9) throw const FormatException('Invalid Legacy transaction field count');
    final data = EthTxDataRaw(
      nonce: rlpInt(fields[0]),
      gasPrice: rlpInt(fields[1]),
      gasLimit: rlpInt(fields[2]),
      to: rlpBytes(fields[3]).toHex(),
      value: rlpUint(fields[4]),
      data: rlpBytes(fields[5]).toHex(),
    );

    // Six-field cold requests rely on the caller's chain. Nine fields contain
    // either the EIP-155 signing suffix [chainId, 0, 0] or the actual signature.
    var networkId = chainId ?? 0;
    if (fields.length == 9) {
      final v = rlpInt(fields[6]);
      final r = rlpUint(fields[7]);
      final s = rlpUint(fields[8]);
      if (r == BigInt.zero && s == BigInt.zero) {
        if (v == 0) throw const FormatException('Missing Legacy chain ID');
        networkId = v;
      } else {
        networkId = v >= 37 ? (v - 35) ~/ 2 : 0;
        data.v = v;
        data.r = r;
        data.s = s;
        hasOuterSignature(data, legacyChainId: networkId);
      }
      if (chainId != null && chainId != networkId) throw const FormatException('Legacy chain ID mismatch');
    }
    return LegacyTxData(data: data, network: TxNetwork(chainId: networkId))
      ..isSigned = data.v != null
      ..signature = data.v == null ? '' : strip0xHex(hash).toLowerCase();
  }

  @override
  Eip7702Authorization get authorization => throw UnimplementedError();
}
