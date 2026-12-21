import 'dart:typed_data';

import 'package:crypto_wallet_util/src/utils/utils.dart';
import 'rlp.dart' as rlp;
import 'transaction_codec.dart';
import 'utils.dart';

const EIP7702_MAGIC = '0x05';

class Eip7702Authorization {
  final int chainId;
  final String address;
  String? gasPayerAddress;
  String? signerAddress;

  /// With a payer, pass the authority's current account nonce. Without a payer,
  /// pass the already resolved authorization nonce. Signed tuples always store the latter.
  final int signerNonce;
  int? v;
  String? r;
  String? s;

  Eip7702Authorization({
    required this.chainId,
    required this.address,
    this.gasPayerAddress,
    this.signerAddress,
    required this.signerNonce,
    this.v,
    this.r,
    this.s,
  });

  toJson() {
    return {
      'address': address,
      'chainId': chainId,
      'nonce': signerNonce,
      'signature': {
        'r': r,
        's': s,
        'v': v,
      },
    };
  }

  static String _address(String? value) {
    final normalized = strip0xHex(value?.toLowerCase() ?? '');
    if (!isHexString('0x$normalized', length: 20)) throw ArgumentError('Expected a 20-byte EVM address');
    return normalized;
  }

  bool get _unsigned => v == null && r == null && s == null;

  factory Eip7702Authorization.deserialize(dynamic decodeData) {
    final fields = rlpList(decodeData);
    if (fields.length != 6 || rlpBytes(fields[1]).length != 20) {
      throw const FormatException('Invalid EIP-7702 authorization');
    }
    final authorization = Eip7702Authorization(
      chainId: rlpInt(fields[0]),
      address: rlpBytes(fields[1]).toHex(),
      signerNonce: rlpInt(fields[2]),
    );

    // The SDK uses three empty lists only for an unsigned preview. Parity zero is an empty byte string.
    if (fields.skip(3).every((item) => item is List && item is! Uint8List && item.isEmpty)) return authorization;

    final v = rlpInt(fields[3]);
    final r = rlpUint(fields[4]);
    final s = rlpUint(fields[5]);
    if (!EcdaSignature.isValidEthSignature(r, s, v, vIsBareRecoveryId: true)) {
      throw const FormatException('Invalid EIP-7702 authorization signature');
    }
    authorization.v = v;
    authorization.r = '0x${r.toRadixString(16).padLeft(64, '0')}';
    authorization.s = '0x${s.toRadixString(16).padLeft(64, '0')}';
    return authorization;
  }

  List<Uint8List> _fields(int nonce) {
    if (chainId < 0 || nonce < 0) throw ArgumentError('Negative authorization chain ID or nonce');
    return [intToBuffer(chainId), dynamicToUint8List(_address(address)), intToBuffer(nonce)];
  }

  ({int parity, BigInt r, BigInt s}) get _signature {
    if (v == null || r == null || s == null) throw StateError('Incomplete authorization signature');
    final sigR = hexToBigInt(r!);
    final sigS = hexToBigInt(s!);
    if (sigR.isNegative || sigS.isNegative || !EcdaSignature.isValidEthSignature(sigR, sigS, v!, vIsBareRecoveryId: true)) {
      throw const FormatException('Invalid EIP-7702 authorization signature');
    }
    return (parity: v!, r: sigR, s: sigS);
  }

  /// The signature API uses 32-byte hex scalars, but RLP requires shortest unsigned integers.
  List raw() {
    // A decoded preview no longer carries signer/payer metadata. Its nonce is already resolved.
    final fields = _fields(signerAddress == null ? signerNonce : _effectiveNonce);
    if (_unsigned) return [...fields, [], [], []];
    final sig = _signature;
    return [...fields, intToBuffer(sig.parity), intToBuffer(sig.r), intToBuffer(sig.s)];
  }

  int get _effectiveNonce {
    if (!_unsigned) return signerNonce;
    final signer = _address(signerAddress);
    if (gasPayerAddress == null || signer != _address(gasPayerAddress)) return signerNonce;
    if (signerNonce < 0 || signerNonce == 0x7fffffffffffffff) throw ArgumentError('Invalid self-paid account nonce');
    return signerNonce + 1;
  }

  Uint8List signingPayload() => Uint8List.fromList(EIP7702_MAGIC.toUint8List() + rlp.encode(_fields(_effectiveNonce)));

  Eip7702Authorization sign(String privateKey) {
    if (!_unsigned) throw StateError('Authorization already contains signature fields');
    final nonce = _effectiveNonce;
    final key = privateKey.toUint8List();
    final publicKey = EcdaSignature.privateKeyToPublicKey(key, compress: false);
    if (getKeccakDigest(publicKey).sublist(12).toStr() != _address(signerAddress)) {
      throw ArgumentError('Authorization signer does not match the signing key');
    }
    final signature = EcdaSignature.sign(getKeccakDigest(signingPayload()).toStr(), key);
    return Eip7702Authorization(
      chainId: chainId,
      address: address,
      gasPayerAddress: gasPayerAddress,
      signerAddress: signerAddress,
      signerNonce: nonce,
      v: signature.v,
      r: signature.r.toHex(),
      s: signature.s.toHex(),
    );
  }

  /// Recover the inner signer independently of the transaction sender.
  String recoverAuthority() {
    if (_unsigned) throw StateError('Missing EIP-7702 authorization signature');
    final sig = _signature;
    final publicKey = EcdaSignature.recoverPublicKey(sig.r, sig.s, sig.parity, getKeccakDigest(signingPayload()));
    if (publicKey == null) throw const FormatException('Unrecoverable EIP-7702 authorization');
    return getKeccakDigest(publicKey).sublist(12).toHex();
  }

  void validateForSender(String sender, int transactionNonce) {
    final authority = _address(recoverAuthority());
    final payer = _address(sender);
    if (signerAddress != null && _address(signerAddress) != authority) throw ArgumentError('Unexpected EIP-7702 authority');
    if (gasPayerAddress != null && _address(gasPayerAddress) != payer) throw ArgumentError('Unexpected EIP-7702 gas payer');
    if (payer == authority && signerNonce - 1 != transactionNonce) throw ArgumentError('Invalid self-paid authorization nonce');
  }
}
