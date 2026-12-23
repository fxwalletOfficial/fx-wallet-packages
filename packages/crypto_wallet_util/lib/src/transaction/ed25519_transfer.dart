import 'dart:typed_data';

import 'package:blockchain_utils/blockchain_utils.dart' show Ed25519Utils;
import 'package:convert/convert.dart';
import 'package:crypto_wallet_util/src/type/tx_data_type.dart';
import 'package:crypto_wallet_util/src/type/tx_signer_type.dart';
import 'package:crypto_wallet_util/src/type/wallet_type.dart';
import 'package:crypto_wallet_util/src/utils/ed25519.dart';

/// Local network selection. The order response must never supply this setting.
/// Identifiers follow Aptos ChainId, Algorand genesis and Sui ChainIdentifier.
enum AccountTransferNetwork {
  mainnet(1, 'mainnet-v1.0', 'wGHE2Pwdvd7S12BL5FaOP20EGYesN73ktiC1qzkkit8=', '4btiuiMPvEENsttpZC7CZ53DruC3MAgfznDbASZ7DR6S'),
  testnet(2, 'testnet-v1.0', 'SGO1GKSzyE7IEPItTxCByw9x8FmnrCDexi9/cOUJOiI=', '69WiPg3DAQiwdxfncX6wYQ2siKwAe6L9BZthQea3JNMD');

  final int aptosChainId;
  final String algoGenesisId;
  final String algoGenesisHash;
  final String suiChain;

  const AccountTransferNetwork(this.aptosChainId, this.algoGenesisId, this.algoGenesisHash, this.suiChain);
}

/// Values decoded from the signed bytes. Amounts are in the smallest unit.
/// A simulation estimate (SUI) is not a signed fee.
class AccountTransfer {
  final String sender;
  final String recipient;
  final BigInt amount;
  final BigInt? fee;
  /// SUI gas price in MIST per gas unit, decoded from the signed bytes.
  final BigInt? gasPrice;
  /// SUI gas budget in MIST, independent of the simulated fee and storage rebate.
  final BigInt? gasBudget;
  final String? asset;
  final bool register;
  final bool isObject;
  final String? tokenId;
  /// Native units attached to a NEAR token registration, separate from the network fee.
  final BigInt? storageDeposit;
  final String? senderPublicKey;

  const AccountTransfer({
    required this.sender,
    required this.recipient,
    required this.amount,
    this.fee,
    this.gasPrice,
    this.gasBudget,
    this.asset,
    this.register = false,
    this.isObject = false,
    this.tokenId,
    this.storageDeposit,
    this.senderPublicKey,
  });
}

/// Single-signer transfers bind the exported payload to the verified signing result.
abstract class AccountTransferData extends TxData {
  final AccountTransferNetwork network;

  AccountTransferData({this.network = AccountTransferNetwork.mainnet});

  String get rawTransaction;
  String get signingMessage;
  AccountTransfer get transfer;
  String addressOf(Uint8List key);
  String? signingPublicKey;

  (String, String, String, String)? _signed;

  bool verifySignature(String value, {String? publicKey});

  bool get hasValidSignature {
    final signed = _signed;
    return isSigned && signed != null && message == signingMessage &&
        signed == (rawTransaction, message, signature, signingPublicKey);
  }
}

abstract class Ed25519TransferData extends AccountTransferData {
  Ed25519TransferData({super.network});

  // ALGO and NEAR include the signing public key in the transaction.
  @override
  bool verifySignature(String value, {String? publicKey}) {
    try {
      final facts = transfer;
      final key = publicKey ?? facts.senderPublicKey;
      if (key == null || key.length != 64 || value.length != 128) return false;
      final bytes = Uint8List.fromList(hex.decode(key));
      final signature = Uint8List.fromList(hex.decode(value));
      return addressOf(bytes) == facts.sender && Ed25519Utils.scCheck(signature.sublist(32)) &&
          ED25519.verify(bytes, signature, Uint8List.fromList(hex.decode(signingMessage)));
    } catch (_) {
      return false;
    }
  }
}

abstract class AccountTransferSigner<T extends AccountTransferData> extends TxSigner {
  @override
  final T txData;
  AccountTransferSigner(WalletType wallet, this.txData) : super(wallet: wallet);

  bool get acceptsWallet;

  @override
  T sign() {
    if (!acceptsWallet) throw ArgumentError('Unexpected signing wallet type');
    final key = hex.encode(wallet.publicKey);
    final raw = txData.rawTransaction;
    final message = txData.signingMessage;
    if (txData.transfer.sender != txData.addressOf(wallet.publicKey)) {
      throw const FormatException('Transfer sender does not match wallet');
    }
    final signature = wallet.sign(message);
    if (raw != txData.rawTransaction || message != txData.signingMessage || !txData.verifySignature(signature, publicKey: key)) {
      throw const FormatException('Invalid transfer signature');
    }
    txData.signingPublicKey = key;
    txData.message = message;
    txData.signature = signature;
    txData._signed = (raw, message, signature, key);
    txData.isSigned = true;
    return txData;
  }

  @override
  bool checkTxData() {
    try {
      return acceptsWallet && txData.transfer.sender == txData.addressOf(wallet.publicKey);
    } on FormatException {
      return false;
    }
  }

  @override
  bool verify() => acceptsWallet && txData.hasValidSignature && txData.signingPublicKey == hex.encode(wallet.publicKey) &&
      txData.verifySignature(txData.signature, publicKey: txData.signingPublicKey);
}

abstract class Ed25519TransferSigner<T extends Ed25519TransferData> extends AccountTransferSigner<T> {
  Ed25519TransferSigner(super.wallet, super.txData);
}
