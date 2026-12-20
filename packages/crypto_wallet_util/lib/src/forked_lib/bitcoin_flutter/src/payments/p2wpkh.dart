import 'dart:typed_data';

import 'package:collection/collection.dart' show ListEquality;
import 'package:crypto_wallet_util/src/utils/bip32/bip32.dart' show NetworkType;
import 'package:crypto_wallet_util/src/utils/bip32/src/utils/ecurve.dart' show isPoint;
import '../../../../utils/bech32/exceptions.dart';
import '../../../../utils/bech32/segwit.dart';
import '../crypto.dart';
import '../models/networks.dart';
import '../payments/index.dart' show PaymentData;
import '../utils/constants/op.dart';
import '../utils/script.dart' as bscript;

class P2WPKH {
  final EMPTY_SCRIPT = Uint8List.fromList([]);

  PaymentData data;
  late NetworkType network;


  P2WPKH({required this.data, NetworkType? network}) {
    this.network = network ?? bitcoin;
    _init();
  }

  void _init() {
    if (data.address == null && data.hash == null && data.output == null && data.pubkey == null && data.witness == null) throw ArgumentError('Not enough data');

    data.name = 'p2wpkh';

    if (data.address != null) _getDataFromAddress(data.address!);
    if (data.output != null) {
      final output = data.output!;
      if (output.length != 22 || output[0] != OPS['OP_0'] || output[1] != 20) throw ArgumentError('Output is invalid');
      _setHash(output.sublist(2));
    }

    final witness = data.witness;
    if (witness != null) {
      if (witness.length != 2 || witness[0] == null || witness[1] == null) throw ArgumentError('Witness is invalid');
      final signature = witness[0]!;
      final pubkey = witness[1]!;
      if (signature.isEmpty || !bscript.isCanonicalScriptSignature(signature)) throw ArgumentError('Witness has invalid signature');
      if (!isPoint(pubkey)) throw ArgumentError('Witness has invalid pubkey');
      if (data.signature != null && !const ListEquality<int>().equals(data.signature, signature)) throw ArgumentError('Signature mismatch');
      if (data.pubkey != null && !const ListEquality<int>().equals(data.pubkey, pubkey)) throw ArgumentError('Public key mismatch');
      data.pubkey = pubkey;
      data.signature = signature;
    }

    if (data.pubkey != null) _setHash(hash160(data.pubkey!));
    if (data.hash!.length != 20) throw ArgumentError('Invalid P2WPKH hash');
    _getDataFromHash();
    if (data.pubkey != null && data.signature != null) {
      data.witness ??= [data.signature, data.pubkey];
      data.input ??= EMPTY_SCRIPT;
    }
  }

  void _setHash(Uint8List hash) {
    if (data.hash != null && !const ListEquality<int>().equals(data.hash, hash)) throw ArgumentError('Hash mismatch');
    data.hash = hash;
  }

  void _getDataFromHash() {
    data.address ??= segwit.encode(Segwit(network.bech32!, 0, data.hash!)).address;
    data.output ??= bscript.compile([OPS['OP_0'], data.hash]);
  }

  void _getDataFromAddress(String address) {
    try {
      final addr = segwit.decode(SegwitInput(network.bech32!, address));
      if (network.bech32 != addr.hrp) throw ArgumentError('Invalid prefix or Network mismatch');

      // Only support version 0 now;
      if (addr.version != 0) throw ArgumentError('Invalid address version');

      _setHash(Uint8List.fromList(addr.program));
    } on InvalidHrp {
      throw ArgumentError('Invalid prefix or Network mismatch');
    } on InvalidProgramLength {
      throw ArgumentError('Invalid address data');
    } on InvalidWitnessVersion {
      throw ArgumentError('Invalid witness address version');
    }
  }
}
