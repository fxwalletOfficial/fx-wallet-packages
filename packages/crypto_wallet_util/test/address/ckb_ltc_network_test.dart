import 'dart:typed_data';

import 'package:crypto_wallet_util/crypto_utils.dart';
import 'package:crypto_wallet_util/src/transaction/ckb/lib/ckb_lib.dart' as locks;
import 'package:test/test.dart';

void main() {
  // Synthetic scalar 1, independently encoded with Python bip-utils and hashlib.
  final fixture = Uint8List(32)..last = 1;
  const ckb = [
    'ckb1qyq829u0x32fchlfe5dqc4awh5q70h0eyj0q2zdh7f',
    'ckb1qzda0cr08m85hc8jlnfp3zer7xulejywt49kt2rr0vthywaa50xwsqt4z78ng4yutl5u6xsv27ht6q08mhujf8sy3yulh',
    'ckb1qjda0cr08m85hc8jlnfp3zer7xulejywt49kt2rr0vthywaa50xwsagh3u69f8zla8x35rzh467sre7alyjfudl9w6s',
  ];
  const ckt = [
    'ckt1qyq829u0x32fchlfe5dqc4awh5q70h0eyj0qh8ngj4',
    'ckt1qzda0cr08m85hc8jlnfp3zer7xulejywt49kt2rr0vthywaa50xwsqt4z78ng4yutl5u6xsv27ht6q08mhujf8s2r0n40',
    'ckt1qjda0cr08m85hc8jlnfp3zer7xulejywt49kt2rr0vthywaa50xwsagh3u69f8zla8x35rzh467sre7alyjfuquura0',
  ];
  const ltc = 'ltc1pmfr3p9j00pfxjh0zmgp99y8zftmd3s5pmedqhyptwy6lm87hf5sszjagvq';
  const tltc = 'tltc1pmfr3p9j00pfxjh0zmgp99y8zftmd3s5pmedqhyptwy6lm87hf5ssfaekn4';

  for (final testnet in [false, true]) {
    final network = testnet ? 'testnet' : 'mainnet';
    final chain = getChainConfig('ckb');
    final config = testnet ? chain.testnet : chain.mainnet;
    final addresses = testnet ? ckt : ckb;

    test('CKB $network generates short and full addresses for the same script', () {
      final wallet = CkbCoin.fromPrivateKey(fixture, config);
      expect(wallet.address, addresses.first);
      expect(wallet.toLongAddress(), addresses[1]);
    });

    test('CKB $network accepts current and historical formats only for that network', () {
      for (final address in addresses) {
        expect(AddressUtils.checkAddressValid(address, config), isTrue);
        expect(AddressUtils.checkAddressValid(address, testnet ? chain.mainnet : chain.testnet), isFalse);
        expect(AddressUtils.checkAddressValid('${address.substring(0, address.length - 1)}q', config), isFalse);
      }
    });

    test('CKB $network public validator and script parser accept the same standard locks', () {
      for (final address in addresses) {
        final short = address == addresses.first;
        final type = short ? locks.AddressType.SHORT : locks.AddressType.LONG;
        final wrongType = short ? locks.AddressType.LONG : locks.AddressType.SHORT;
        final otherPrefix = testnet ? 'ckb' : 'ckt';
        expect(checkBech32(address, prefix: config.prefix), isTrue);
        expect(checkBech32(address, prefix: otherPrefix), isFalse);
        final script = locks.Script.fromAddress(address, type, prefix: config.prefix);
        expect(locks.Script.fromAddress(address, type).toJson(), script.toJson());
        expect(script.args, '75178f34549c5fe9cd1a0c57aebd01e7ddf9249e');
        expect(script.codeHash, locks.CKB_CODE_HASH);
        expect(script.hashType, locks.Script.Type);
        expect(() => locks.Script.fromAddress(address, type, prefix: otherPrefix), throwsArgumentError);
        expect(() => locks.Script.fromAddress(address, wrongType), throwsArgumentError);
        final broken = '${address.substring(0, address.length - 1)}q';
        expect(checkBech32(broken, prefix: config.prefix), isFalse);
        expect(() => locks.Script.fromAddress(broken, type), throwsA(anything));
      }
    });

    test('CKB $network accepts uppercase QR addresses for the same lock but rejects mixed case', () {
      final other = testnet ? chain.mainnet : chain.testnet;
      for (final address in addresses) {
        final type = address == addresses.first ? locks.AddressType.SHORT : locks.AddressType.LONG;
        final upper = address.toUpperCase();
        final script = locks.Script.fromAddress(address, type, prefix: config.prefix);
        expect(AddressUtils.checkAddressValid(upper, config), isTrue);
        expect(checkBech32(upper, prefix: config.prefix), isTrue);
        expect(locks.Script.fromAddress(upper, type, prefix: config.prefix).toJson(), script.toJson());
        expect(checkBech32(upper, prefix: other.prefix), isFalse);
        expect(() => locks.Script.fromAddress(upper, type, prefix: other.prefix), throwsArgumentError);

        final mixed = address[0] + upper.substring(1);
        final broken = '${upper.substring(0, upper.length - 1)}Q';
        for (final invalid in [mixed, broken]) {
          expect(checkBech32(invalid, prefix: config.prefix), isFalse);
          expect(() => locks.Script.fromAddress(invalid, type, prefix: config.prefix), throwsA(anything));
        }
      }
    });

    test('LTC Taproot $network generation and validation agree', () {
      final ltcChain = getChainConfig('ltc');
      final setting = testnet ? ltcChain.testnet : ltcChain.mainnet;
      final wallet = LtcCoin.fromPrivateKey(fixture, setting, true);
      expect(wallet.address, testnet ? tltc : ltc);
      expect(AddressUtils.checkAddressValid(wallet.address, setting), isTrue);
      expect(AddressUtils.checkAddressValid(testnet ? ltc : tltc, setting), isFalse);
      wallet.setting = testnet ? ltcChain.mainnet : ltcChain.testnet;
      expect(wallet.address, testnet ? ltc : tltc);
    });
  }

  test('network changes stay local to the selected wallet and its explicit settings', () {
    final first = getPrivateKeyWallet('ckb', '00' * 31 + '01') as CkbCoin;
    final peer = getPrivateKeyWallet('ckb', '00' * 31 + '01') as CkbCoin;
    peer.setting!.prefix = 'ckt';
    expect(peer.address, ckt.first);
    expect(first.address, ckb.first);
    expect(getPrivateKeyWallet('ckb', '00' * 31 + '01').address, ckb.first);
    expect(AddressUtils.checkAddressValid(ckt.first, getChainConfig('ckb').mainnet), isFalse);
    final saved = getChainConfigByBip44Path(first.setting!.bip44Path).mainnet;
    final explicit = CkbCoin.fromPrivateKey(fixture, saved);
    saved.prefix = 'ckt';
    expect(explicit.address, ckt.first);
    expect(first.address, ckb.first);

    final taproot = LtcCoin.fromPrivateKey(fixture, getChainConfig('ltc').mainnet, true);
    final ltcPeer = getPrivateKeyWallet('ltc', '00' * 31 + '01') as LtcCoin;
    ltcPeer.setting.networkType!.bech32 = 'tltc';
    expect(taproot.address, ltc);
    ltcPeer.setting.networkType = LTCChain().testnet.networkType;
    expect(taproot.address, ltc);
    expect(getChainConfigByBip44Path(taproot.setting.bip44Path).mainnet.networkType!.bech32, 'ltc');
    expect(AddressUtils.checkAddressValid(tltc, getChainConfig('ltc').mainnet), isFalse);
    getChainConfig('fil').mainnet.prefix = 't';
    expect(getChainConfig('fil').mainnet.prefix, FILChain().mainnet.prefix);
  });

  test('CKB rejects data2 even with a valid checksum, independently of legacy full type addresses', () {
    // Synthetic scalar 1, format 0x00, hash type 0x04. The legacy 0x04 format is covered above.
    for (final address in [
      'ckb1qzda0cr08m85hc8jlnfp3zer7xulejywt49kt2rr0vthywaa50xwspr4z78ng4yutl5u6xsv27ht6q08mhujf8sq8zphl',
      'ckt1qzda0cr08m85hc8jlnfp3zer7xulejywt49kt2rr0vthywaa50xwspr4z78ng4yutl5u6xsv27ht6q08mhujf8sw4fwa8',
    ]) {
      final setting = address.startsWith('ckb') ? CKBChain().mainnet : CKBChain().testnet;
      expect(AddressUtils.checkAddressValid(address, setting), isFalse);
      expect(() => locks.Script.fromAddress(address, locks.AddressType.LONG), throwsArgumentError);
    }
    final wallet = CkbCoin.fromPrivateKey(fixture);
    final args = wallet.pubKeyToArg(wallet.publicKey);
    expect(() => wallet.argToAddress(args, hashType: 'data2', addressType: locks.AddressType.LONG), throwsArgumentError);
    expect(() => locks.codeToHashType(4), throwsArgumentError);
  });

  test('CKB serialization preserves the supported hash types and rejects unsupported JSON input', () {
    locks.Script script(String hashType) => locks.Script.fromJson({'code_hash': locks.CKB_CODE_HASH, 'hash_type': hashType, 'args': '00' * 20});
    for (final (name, code) in [('data', 0), ('type', 1), ('data1', 2)]) {
      final bytes = locks.Serializer.serializeScript(script(name)).toBytes();
      // The second field offset follows the table length and first field offset.
      final offset = ByteData.sublistView(bytes).getUint32(8, Endian.little);
      expect(bytes[offset], code, reason: name);
    }
    expect(() => locks.Serializer.serializeScript(script('data2')), throwsArgumentError);
  });

  test('CKB script parser never truncates the args of another lock to a standard account', () {
    final wallet = CkbCoin.fromPrivateKey(fixture);
    final args = wallet.pubKeyToArg(wallet.publicKey);
    final other = wallet.argToAddress(Uint8List.fromList([...args, 1]), addressType: locks.AddressType.LONG);
    expect(checkBech32(other, prefix: 'ckb'), isTrue);
    expect(() => locks.Script.fromAddress(other, locks.AddressType.LONG), throwsArgumentError);
  });

  test('CKB rejects a valid checksum for the wrong encoding or format', () {
    for (final address in [
      'ckb1qyqt8xaupvm8837nv3gtc9x0ekkj64vud3jquj5z3w',
      'ckb1qzda0cr08m85hc8jlnfp3zer7xulejywt49kt2rr0vthywaa50xwsqdnnw7qkdnnclfkg59uzn8umtfd2kwxceqnjssah',
      'ckb1qwda0cr08m85hc8jlnfp3zer7xulejywt49kt2rr0vthywaa50xwsqdnnw7qkdnnclfkg59uzn8umtfd2kwxceqsxd2hg',
    ]) {
      expect(AddressUtils.checkAddressValid(address, CKBChain().mainnet), isFalse);
    }
  });
}
