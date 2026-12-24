import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto_wallet_util/crypto_utils.dart';
import 'package:test/test.dart';

class _FailSecond extends KasCoin {
  _FailSecond({String chain = KAS_PREFIX, this.invalidReply = false}) : super(setting: WalletSetting(bip44Path: '', prefix: chain)) {
    initFromPrivateKey(Uint8List.fromList(List.filled(32, 1)));
  }

  final bool invalidReply;
  int calls = 0;

  @override
  String sign(String message) {
    if (++calls == 2) {
      if (invalidReply) return '11' * 64;
      throw StateError('Simulated signing failure');
    }
    return super.sign(message);
  }
}

void main() {
  void checkFailure(_FailSecond wallet, Matcher failure) {
    final json = jsonDecode(File('test/transaction/data/kas.json').readAsStringSync());
    final tx = KasTxData.fromJson(json);
    final second = Input.fromJson(tx.inputs.first.toJson());
    second.previousOutpoint.index++;
    tx.inputs.add(second);
    final before = tx.toJson();
    expect(KasTxSigner(wallet, tx).sign, failure);
    expect(wallet.calls, 2);
    expect(tx.isSigned, isFalse);
    expect(tx.messages, isEmpty);
    expect(tx.toJson(), before);
    expect(tx.toBroadcast(), isEmpty);
  }

  test('a later failure leaves every input and message unsigned', () {
    checkFailure(_FailSecond(), throwsStateError);
  });

  for (final chain in [KAS_PREFIX, KLS_PREFIX]) {
    test('$chain rejects an invalid second signature without committing either input', () {
      checkFailure(_FailSecond(chain: chain, invalidReply: true), throwsFormatException);
    });
  }
}
