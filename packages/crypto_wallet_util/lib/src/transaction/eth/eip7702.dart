import 'dart:typed_data';

import 'package:crypto_wallet_util/src/transaction/eth/lib/eth_lib.dart';
import 'package:crypto_wallet_util/src/transaction/eth/tx_data.dart';
import 'package:crypto_wallet_util/src/utils/utils.dart';
import 'lib/rlp.dart' as rlp;
import 'lib/transaction_codec.dart';

class Eip7702TxData extends EthTxData {
  final Uint8List TxTypeBuffer = Uint8List.fromList([4]);
  @override
  Eip7702Authorization authorization;

  Eip7702TxData(
      {required super.data,
      required super.network,
      required this.authorization})
      : super(txType: EthTxType.eip7702);

  void _validateEnvelope() {
    if (authorization.chainId != 0 && authorization.chainId != network.chainId) {
      throw const FormatException('EIP-7702 authorization chain ID mismatch');
    }
    if (!isHexString(complete0xHex(data.to), length: 20)) throw const FormatException('Invalid EIP-7702 destination');
    if (authorization.v == null && data.v != null) throw const FormatException('Signed transaction without authorization signature');
  }

  @override
  List raw() {
    _validateEnvelope();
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
      [authorization.raw()],
      data.v == null ? [] : intToBuffer(data.v),
      data.r == null ? [] : intToBuffer(data.r),
      data.s == null ? [] : intToBuffer(data.s)
    ];
  }

  @override
  Uint8List serialize({bool sig = true}) {
    final fields = raw();
    final base = sig && hasOuterSignature(data) ? fields : fields.sublist(0, 10);
    return Uint8List.fromList(TxTypeBuffer + rlp.encode(base));
  }

  @override
  Uint8List getMessageToSign() {
    if (authorization.v == null) throw StateError('Missing EIP-7702 authorization signature');
    return super.getMessageToSign();
  }

  String signIng(String privateKey) {
    final key = privateKey.toUint8List();
    final publicKey = EcdaSignature.privateKeyToPublicKey(key, compress: false);
    authorization.validateForSender(getKeccakDigest(publicKey).sublist(12).toHex(), data.nonce);
    final result = EcdaSignature.signForEth(getMessageToSign(), key);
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
      'authorization': authorization.toJson(),
      'v': data.v,
      'r': data.r,
      's': data.s,
    };
  }

  factory Eip7702TxData.deserialize(String hash) {
    final fields = transactionFields(hash, type: 4);
    final data = decodeTypedData(fields, unsignedLength: 10);
    final network = TxNetwork(chainId: rlpInt(fields[0]));
    final authorizations = rlpList(fields[9]);
    if (authorizations.length != 1) throw const FormatException('Expected exactly one EIP-7702 authorization');
    final authorization = Eip7702Authorization.deserialize(authorizations.single);
    return Eip7702TxData(data: data, network: network, authorization: authorization)
      .._validateEnvelope()
      ..isSigned = data.v != null
      ..signature = data.v == null ? '' : strip0xHex(hash).toLowerCase();
  }
}
