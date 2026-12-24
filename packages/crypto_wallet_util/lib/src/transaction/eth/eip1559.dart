import 'dart:typed_data';

import 'package:crypto_wallet_util/src/transaction/eth/lib/eth_lib.dart';
import 'package:crypto_wallet_util/src/transaction/eth/tx_data.dart';
import 'package:crypto_wallet_util/src/utils/utils.dart';
import 'lib/rlp.dart' as rlp;
import 'lib/transaction_codec.dart';

const int TRANSACTION_TYPE = 2;
final Uint8List TRANSACTION_TYPE_BUFFER =
    (TRANSACTION_TYPE.toRadixString(16).padLeft(2, '0')).toUint8List();

class Eip1559TxData extends EthTxData {
  Eip1559TxData({required super.data, required super.network})
      : super(txType: EthTxType.eip1559);

  @override
  List raw() {
    return [
      intToBuffer(network.chainId),
      intToBuffer(data.nonce),
      intToBuffer(data.maxPriorityFeePerGas),
      intToBuffer(data.maxFeePerGas),
      intToBuffer(data.gasLimit),
      dynamicToUint8List(data.to),
      intToBuffer(data.value),
      dynamicToUint8List(data.data),
      [],
      data.v == null ? [] : intToBuffer(data.v),
      data.r == null ? [] : intToBuffer(data.r),
      data.s == null ? [] : intToBuffer(data.s)
    ];
  }

  @override
  Uint8List serialize({bool sig = true}) {
    final fields = raw();
    final base = sig && hasOuterSignature(data) ? fields : fields.sublist(0, 9);
    return Uint8List.fromList(TRANSACTION_TYPE_BUFFER + rlp.encode(base));
  }

  String signIng(Uint8List privateKey) {
    var msg = getMessageToSign();
    EcdaSignature result =
        EcdaSignature.signForEth(dynamicToUint8List(msg), privateKey);
    return "${(result.v - 27).toRadixString(16)}&${result.r.toStr()}&${result.s.toStr()}";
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

  factory Eip1559TxData.deserialize(String hash) {
    final fields = transactionFields(hash, type: TRANSACTION_TYPE);
    final data = decodeTypedData(fields, unsignedLength: 9);
    final network = TxNetwork(chainId: rlpInt(fields[0]));
    return Eip1559TxData(data: data, network: network)
      ..isSigned = data.v != null
      ..signature = data.v == null ? '' : strip0xHex(hash).toLowerCase();
  }

  @override
  Eip7702Authorization get authorization => throw UnimplementedError();
}
