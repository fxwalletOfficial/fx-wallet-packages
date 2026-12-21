import 'package:crypto_wallet_util/src/transaction/eth/lib/typed_data/abi_decoder.dart';
import 'package:crypto_wallet_util/src/transaction/eth/lib/abi/cowswap_abi.dart';
import 'package:crypto_wallet_util/src/transaction/eth/lib/abi/paraswap_abi.dart';
import 'package:crypto_wallet_util/src/transaction/eth/lib/abi/arbitrum_bridge_abi.dart';
import 'package:crypto_wallet_util/src/transaction/eth/lib/abi/meson_bridge_abi.dart';
import 'package:crypto_wallet_util/src/transaction/eth/lib/abi/relay_bridge_abi.dart';
import 'package:crypto_wallet_util/src/transaction/eth/lib/abi/across_bridge_abi.dart';
import 'package:crypto_wallet_util/src/transaction/eth/lib/abi/cctp_bridge_abi.dart';
import 'package:crypto_wallet_util/src/transaction/eth/lib/abi/gaszip_bridge_abi.dart';

class EthDataDecoder {
  static AbiDecoder _forDisplay(List<dynamic> abi) => AbiDecoder.fromABI(abi, forDisplay: true);

  static final AbiDecoder paraSwap = _forDisplay(paraSwapAbi);
  static final AbiDecoder cowSwap = _forDisplay(cowswapAbi);
  static final AbiDecoder arbitrumBridge = _forDisplay(arbitrumBridgeAbi);
  static final AbiDecoder mesonBridge = _forDisplay(mesonBridgeAbi);
  static final AbiDecoder relayBridge = _forDisplay(relayBridgeAbi);
  static final AbiDecoder acrossBridge = _forDisplay(acrossBridgeAbi);
  static final AbiDecoder cctpBridge = _forDisplay(cctpBridgeAbi);
  static final AbiDecoder gaszipBridge = _forDisplay(gaszipBridgeAbi);

  static decodeByAbi(List<dynamic> abiJson, String data) {
    final decoder = _forDisplay(abiJson);
    return decoder.decodeParameters(data);
  }

  /// Converts the parameter list returned by decodeParameters to a simplified Map format
  static Map<String, dynamic> formatParameters(List<dynamic> parameters) {
    final Map<String, dynamic> result = {};

    for (final param in parameters) {
      final String name = param['name'] as String;
      final String type = param['type'] as String;
      final dynamic value = param['value'];

      result[name] = _formatValue(type, value);
    }
    return result;
  }

  static dynamic _formatValue(String type, dynamic value) {
    if (type == 'tuple') return formatParameters(value as List);
    if (!type.startsWith('tuple[')) return value;
    final elementType = type.substring(0, type.lastIndexOf('['));
    return [for (final item in value as List) _formatValue(elementType, item)];
  }
}
