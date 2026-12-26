import 'dart:convert';

import 'package:crypto_wallet_util/transaction.dart' show XRPTransaction;
import 'package:test/test.dart';

// Synthetic model fixtures only. No signing or network calls.
const _bridge = {
  'LockingChainDoor': 'rLockingDoor',
  'LockingChainIssue': {'Currency': 'XRP'},
  'IssuingChainDoor': 'rIssuingDoor',
  'IssuingChainIssue': {'Currency': 'XRP'},
};

void _expectRoundTrip(Map<String, dynamic> fields) {
  final xrpl = {'Account': 'rLockingDoor', 'SigningPubKey': '', 'Flags': 0, ...fields};
  final transaction = XRPTransaction.fromXrpl(xrpl);
  final restored = XRPTransaction.fromJson(jsonDecode(jsonEncode(transaction.toJson())));
  expect(restored.toXrpl(), xrpl);
}

void main() {
  const withdrawal = {
    'TransactionType': 'AMMWithdraw',
    'Account': 'rHolder',
    'SigningPubKey': '',
    'Asset': {'Currency': 'XRP'},
    'Asset2': {'Currency': 'USD', 'Issuer': 'rIssuer'},
    'LPTokenIn': {'Currency': '03AABBCCDDEEFF00112233445566778899AABBCC', 'Issuer': 'rPool', 'Value': '12.345'},
  };

  test('AMMWithdraw tfLPToken preserves LPTokenIn without Amount', () {
    _expectRoundTrip({...withdrawal, 'Flags': 0x00010000});
    _expectRoundTrip({...withdrawal, 'Flags': 0x80010000});
  });

  test('AMMWithdraw tfOneAssetLPToken preserves both Amount and LPTokenIn', () {
    _expectRoundTrip({...withdrawal, 'Flags': 0x00200000, 'Amount': '100'});
  });

  test('AMMWithdraw tfOneAssetLPToken still requires Amount', () {
    final transaction = XRPTransaction.fromXrpl({...withdrawal, 'Flags': 0x00200000});
    expect(
      transaction.toXrpl,
      throwsA(isA<ArgumentError>().having((error) => error.message, 'message', 'Amount is required with LPTokenIn unless using tfLPToken')),
    );
  });

  test('XChainCreateBridge preserves the bridge and MinAccountCreateAmount', () {
    _expectRoundTrip({
      'TransactionType': 'XChainCreateBridge',
      'XChainBridge': _bridge,
      'SignatureReward': '25',
      'MinAccountCreateAmount': '9007199254740993',
    });
  });

  test('XChainCreateBridge still accepts the previous minAccountCreateAmount input', () {
    final json = XRPTransaction.fromXrpl({
      'TransactionType': 'XChainCreateBridge',
      'Account': 'rLockingDoor',
      'SigningPubKey': '',
      'XChainBridge': _bridge,
      'SignatureReward': '25',
    }).toJson();
    json['minAccountCreateAmount'] = '100';
    expect(XRPTransaction.fromJson(json).toXrpl()['MinAccountCreateAmount'], '100');
  });

  const attestation = {
    'XChainBridge': _bridge,
    'Amount': '100',
    'Destination': 'rDestination',
    'OtherChainSource': 'rSource',
    'Signature': 'ABCD',
    'PublicKey': '0123',
    'WasLockingChainSend': 1,
    'AttestationRewardAccount': 'rReward',
    'AttestationSignerAccount': 'rSigner',
  };

  test('XChainAddAccountCreateAttestation keeps signer and reward accounts distinct', () {
    _expectRoundTrip({
      ...attestation,
      'TransactionType': 'XChainAddAccountCreateAttestation',
      'XChainAccountCreateCount': 7,
      'SignatureReward': '25',
    });
  });

  test('XChainAddClaimAttestation keeps signer and reward accounts distinct', () {
    _expectRoundTrip({
      ...attestation,
      'TransactionType': 'XChainAddClaimAttestation',
      'XChainClaimID': 9,
    });
  });
}
