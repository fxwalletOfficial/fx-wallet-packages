import 'dart:convert';
import 'dart:typed_data';

import 'package:bs58check/bs58check.dart';
import 'package:convert/convert.dart';
import 'package:crypto_wallet_util/src/utils/blake2b.dart';

import '../account_transfer.dart';
import '../move_reader.dart';

final _framework = '0x${'2'.padLeft(64, '0')}';
final _native = '$_framework::sui::SUI';

AccountTransfer decodeSuiTransfer(String transaction, String message, AccountTransferNetwork network) {
  final bytes = base64Decode(transaction);
  final digest = Blake2b.getBlake2bHash(Uint8List.fromList([0, 0, 0, ...bytes]));
  if (base64Encode(bytes) != transaction || hex.encode(digest) != message.toLowerCase()) {
    throw const FormatException('SUI intent digest mismatch');
  }
  return _SuiTransfer(bytes).read(network);
}

typedef _Argument = (int, int);

/// Resolve only the wallet's single TransferObjects and its coin preparation
/// commands. An owned coin reference contains an ID, not its Move type.
class _SuiTransfer extends MoveReader {
  final _pure = <int, Uint8List>{};
  final _objects = <int, String>{};
  final _withdrawals = <int, String>{};
  // A present entry with null type is an owned coin that requires an external lookup.
  final _coins = <_Argument, String?>{(0, 0): _native};

  _SuiTransfer(super.data);

  String _objectRef() {
    final id = address();
    u64();
    require(bytes().length == 32);
    return id;
  }

  void _input(int i) {
    switch (byte()) {
      case 0:
        _pure[i] = bytes();
      case 1:
        require(byte() == 0); // ImmOrOwnedObject
        _objects[i] = _objectRef();
        _coins[(1, i)] = null;
      case 2:
        require(byte() == 0);
        u64(); // MaxAmountU64
        require(byte() == 0);
        _withdrawals[i] = typeTag();
        require(byte() == 0); // sender, never sponsor
      default:
        throw const FormatException('Invalid SUI input');
    }
  }

  String? _takeCoin(_Argument coin) {
    // A missing entry was never a coin or has already been consumed.
    require(_coins.containsKey(coin));
    return _coins.remove(coin);
  }

  _Argument _arg() {
    final kind = byte();
    require(kind <= 3);
    if (kind == 0) return (0, 0);
    final index = u16();
    if (kind == 3) require(u16() == 0);
    return (kind == 3 ? 2 : kind, index);
  }

  MoveReader _value(int size) {
    final arg = _arg();
    final value = _pure[arg.$2];
    require(arg.$1 == 1 && value?.length == size);
    return MoveReader(value!);
  }

  AccountTransfer read(AccountTransferNetwork network) {
    require(byte() == 0 && byte() == 0); // V1, ProgrammableTransaction
    final inputs = length();
    for (var i = 0; i < inputs; i++) {
      _input(i);
    }
    String? change;
    String? asset;
    BigInt? amount;
    _Argument? split;
    _Argument? source;
    // Each merge target must feed another merge or the single split sent to the recipient.
    final mergeTargets = <_Argument>{};
    final commands = length();
    require(commands > 0);
    for (var i = 0; i < commands - 1; i++) {
      switch (byte()) {
        case 0:
          require(address() == _framework && text() == 'coin');
          final function = text();
          require(length() == 1);
          final type = typeTag();
          require(length() == (function == 'send_funds' ? 2 : 1));
          final coin = _arg();
          if (function == 'redeem_funds') {
            require(split == null && coin.$1 == 1 && _withdrawals.remove(coin.$2) == type);
            _coins[(2, i)] = type;
          } else {
            require(coin == source && (function == 'destroy_zero' || function == 'send_funds') && (asset == null || asset == type));
            // Both functions consume the source by value. A second change cannot replace the first.
            _takeCoin(coin);
            asset = type;
            if (function == 'send_funds') change = _value(32).address();
          }
        case 2:
          source = _arg();
          require(split == null && _coins.containsKey(source) && length() == 1);
          asset = _coins[source];
          amount = _value(8).u64();
          split = (2, i);
        case 3:
          final target = _arg();
          require(split == null && _coins.containsKey(target));
          final count = length();
          require(count > 0);
          for (var j = 0; j < count; j++) {
            final input = _arg();
            mergeTargets.remove(input);
            final type = _takeCoin(input);
            require(_coins.containsKey(target));
            if (type != null) {
              require(_coins[target] == null || _coins[target] == type);
              _coins[target] = type;
            }
          }
          mergeTargets.add(target);
        default:
          throw const FormatException('Unexpected SUI transfer command');
      }
    }
    // A redeemed Coin must be consumed by a merge or by returning/destroying the split remainder.
    require(_withdrawals.isEmpty && !_coins.keys.any((coin) => coin.$1 == 2));
    require(byte() == 1 && length() == 1);
    final output = _arg();
    if (split == null) {
      require(output.$1 == 1 && _objects.containsKey(output.$2) && commands == 1);
      asset = _objects[output.$2];
      amount = BigInt.one;
    } else {
      require(output == split && mergeTargets.every((target) => target == source));
    }
    final recipient = _value(32).address();
    final sender = address();
    require(change == null || change == sender);
    final payments = length();
    for (var i = 0; i < payments; i++) {
      _objectRef();
    }
    require(address() == sender); // gas owner
    final gasPrice = u64();
    final gasBudget = u64();
    switch (byte()) {
      case 0:
        break;
      case 1:
        u64();
      case 2: // ValidDuring for address balance payments
        for (var i = 0; i < 4; i++) {
          final present = byte();
          require(present <= 1);
          if (present == 1) u64();
        }
        final chain = bytes();
        require(chain.length == 32 && base58.encode(chain) == network.suiChain);
        take(4);
      default:
        throw const FormatException('Unknown SUI expiration');
    }
    finish();
    return AccountTransfer(
      sender: sender,
      recipient: recipient,
      amount: amount!,
      gasPrice: gasPrice,
      gasBudget: gasBudget,
      // Preserve the public asset encoding for clients that predate AccountAssetKind.
      asset: asset == _native ? null : asset ?? '',
      isObject: split == null,
    );
  }
}
