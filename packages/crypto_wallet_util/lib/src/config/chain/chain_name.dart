import 'package:crypto_wallet_util/src/config/chain/btc/btcb2.dart' show BTCB2Chain, BTCB2_CHAIN_NAME;

const KAS_CHAIN_NAME = 'kaspa';
const KLS_CHAIN_NAME = 'karlsen';

/// Only BTCB2 and XBT were interchangeable in historical configuration lookups.
/// Other names must keep their original spelling to reproduce the saved derivation.
String historicalChainName(String input) => BTCB2Chain.matchesName(input) ? BTCB2_CHAIN_NAME : input;

/// Chain identity for new imports and address validation. Never use it to select a legacy path.
String canonicalChainName(String input) => switch (historicalChainName(input).toLowerCase()) {
  'kas' => KAS_CHAIN_NAME,
  'kls' => KLS_CHAIN_NAME,
  final name => name,
};
