import 'dart:async';
import 'dart:typed_data';

import 'package:crypto_wallet_util/crypto_utils.dart';
import 'package:test/test.dart';

// Control the first derivation without changing WalletType's initialization logic.
class _DelayedEthCoin extends EthCoin {
  final firstDerivation = Completer<Uint8List>();

  @override
  Future<Uint8List> mnemonicToPrivateKey(String mnemonic) {
    if (firstDerivation.isCompleted) return super.mnemonicToPrivateKey(mnemonic);
    return firstDerivation.future;
  }
}

void main() {
  const mnemonic = 'abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon about';
  const otherMnemonic = 'test test test test test test test test test test test junk';
  const address = '0x9858effd232b4033e47d90003d41ec34ecaeda94';

  test('mnemonic and key become readable only after derivation succeeds', () async {
    final wallet = _DelayedEthCoin();
    final initialization = wallet.initFromMnemonic(mnemonic);
    expect(() => wallet.mnemonic, throwsA(isA<Error>()));
    expect(() => wallet.privateKey, throwsA(isA<Error>()));

    final key = Uint8List(32)..last = 1;
    wallet.firstDerivation.complete(key);
    await initialization;
    expect(wallet.mnemonic, mnemonic);
    expect(wallet.privateKey, key);
  });

  test('failed derivation propagates the error and leaves both fields uninitialized', () async {
    final wallet = _DelayedEthCoin();
    final failure = StateError('derivation failed');
    final initialization = wallet.initFromMnemonic(mnemonic);
    wallet.firstDerivation.completeError(failure);
    await expectLater(initialization, throwsA(same(failure)));
    expect(() => wallet.mnemonic, throwsA(isA<Error>()));
    expect(() => wallet.privateKey, throwsA(isA<Error>()));
  });

  test('retry on the same wallet retains only the successful mnemonic', () async {
    final wallet = _DelayedEthCoin();
    final initialization = wallet.initFromMnemonic(otherMnemonic);
    wallet.firstDerivation.completeError(StateError('derivation failed'));
    await expectLater(initialization, throwsStateError);

    await wallet.initFromMnemonic(mnemonic);
    expect(wallet.mnemonic, mnemonic);
    expect(wallet.address, address);
  });

  test('previewing another address leaves the original mnemonic and account intact', () async {
    final wallet = await EthCoin.fromMnemonic(mnemonic);
    expect(await wallet.mnemonicToAddress(otherMnemonic), '0xf39fd6e51aad88f6f4ce6ab8827279cfffb92266');
    expect(wallet.mnemonic, mnemonic);
    expect(wallet.address, address);
  });

  test('a private key wallet never adopts a previewed mnemonic', () async {
    final wallet = EthCoin.fromPrivateKey(Uint8List(32)..last = 1);
    expect(wallet.mnemonic, isNull);
    expect(await wallet.mnemonicToAddress(mnemonic), address);
    expect(wallet.mnemonic, isNull);
    expect(wallet.address, '0x7e5f4552091a69125d5dfcb7b8c2659029395bdf');
  });

  test('a second initialization cannot replace an existing mnemonic or key', () async {
    final wallet = await EthCoin.fromMnemonic(mnemonic);
    await expectLater(wallet.initFromMnemonic(otherMnemonic), throwsA(isA<Error>()));
    expect(() => wallet.initFromPrivateKey(Uint8List(32)..last = 1), throwsA(isA<Error>()));
    expect(wallet.mnemonic, mnemonic);
    expect(wallet.address, address);
  });
}
