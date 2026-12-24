import 'package:blockchain_utils/blockchain_utils.dart' show Bip39Languages, Bip39MnemonicGenerator;
import 'package:crypto_wallet_util/crypto_utils.dart';
import 'package:test/test.dart';

void main() {
  // Public BIP39 zero entropy. Independent bip-utils vectors, plus the two historical SDKs for ALPH and ICP.
  final mnemonic = BIP39.entropyToMnemonic('00' * 16);
  const accounts = {
    'trx': ('TUEZSdKsoDHQMeZwihtdoBiN46zxhGWYdH', 'TAFEmhbjjnTAnqRag2w9ke9J2cYiWzvyHr'),
    'xrp': ('rHsMGQEkVNJmpGWs8XUBoTBiAAbwxZN5v3', 'rLqBGSKuXnyY7o8jxTnqGCF71XKYYWe2bw'),
    'fil': ('f1qode47ievxlxzk6z2viuovedabmn3tq6t57uqhq', 'fq5uckhvekgw2zedr76sckv2mpcer4c5he7bboa'),
    'eth': ('0x9858effd232b4033e47d90003d41ec34ecaeda94', '0x030821f53c79461511bcf64367ecc9d013060408'),
    'ckb': ('ckb1qyqpjmmvrusl0klsm7q52wdcgqzelt96lsjqvr9fh0', 'ckb1qyq8np5f0ln8q43jprwww36ffphjfa2nt43sln57gj'),
    'alph': ('1qUhzfi2GxZ3tV7tv9a4HoNu8azz7M4HkxTAi2erzLHS', '162GJzbbL5HA9LDibMQwnZRz7Exiy6tx6hrjeStDXbujY'),
    'icp': ('f24b889e8efba3d8008512e5f928af25be0fea33c9a44e161649f12912907cbd', '870d011444f0b838ba9a4a17fe3edc85ae21e049d8ba045df12d1442f9950cd5'),
  };

  for (final entry in accounts.entries) {
    final chain = entry.key;
    final (normal, historical) = entry.value;
    test('$chain never silently changes a historical fallback account', () async {
      expect((await getMnemonicWallet(chain, mnemonic)).address, normal);
      for (final spelling in [chain.toUpperCase(), '${chain[0].toUpperCase()}${chain.substring(1)}']) {
        await expectLater(getMnemonicWallet(spelling, mnemonic), throwsArgumentError);
        expect((await getMnemonicWallet(spelling, mnemonic, standard: true)).address, normal);
        final original = await restoreLegacyMnemonicWallet(spelling, mnemonic, expectedAddress: historical);
        expect(original.address, historical);
        await expectLater(restoreLegacyMnemonicWallet(spelling, mnemonic, expectedAddress: normal), throwsStateError);
      }
    });
  }

  test('default DOT sr25519 ignores the fallback BIP44 path in older versions', () async {
    for (final name in ['DOT', 'Dot', 'dot']) {
      expect((await getMnemonicWallet(name, mnemonic)).address, '13KVd4f2a4S5pLp4gTTFezyXdPWx27vQ9vS6xBXJ9yWVd7xo');
    }
  });

  test('SOL spellings use the valid hardened path, explicit paths win', () async {
    for (final name in ['sol', 'SOL', 'SoL']) {
      expect((await getMnemonicWallet(name, mnemonic)).address, 'HAgk14JpMQLgt6rVgv7cBQFJWFto5Dqxi472uT3DKpqk');
    }
    final custom = WalletSetting(bip44Path: "m/44'/0'/0'/0/0");
    final wallet = await getMnemonicWallet('XRP', mnemonic, walletSetting: custom, standard: true);
    expect(wallet.address, accounts['xrp']!.$2);
    expect((wallet as XrpCoin).setting, same(custom));
  });

  test('default recovery preserves a valid Italian BIP39 account without changing the input', () async {
    // Zero entropy. The ETH address matches both legacy SDKs and bip-utils 2.9.3.
    final words = Bip39MnemonicGenerator(Bip39Languages.italian).fromEntropy(List.filled(16, 0)).toStr();
    const address = '0x95fc8d7d640cbc746c6021e3daa0d542bf72b553';
    final wallet = await getMnemonicWallet('eth', words);
    expect(wallet.address, address);
    expect(wallet.mnemonic == words, isTrue);
    final original = await restoreLegacyMnemonicWallet('eth', words, expectedAddress: address);
    expect(wallet.publicKey, original.publicKey);
    await expectLater(getMnemonicWallet('ETH', words), throwsArgumentError);
    await expectLater(getMnemonicWallet('eth', words.replaceAll(' ', '\u3000')), throwsArgumentError);
    await expectLater(getMnemonicWallet('eth', words.replaceFirst(' ', '  ')), throwsFormatException);
    await expectLater(getMnemonicWallet('eth', List.filled(12, words.split(' ').first).join(' ')), throwsFormatException);
  });

  test('normalization must be explicit and legacy input must match the original address', () async {
    const rawAddress = '0x1a65693b912402a0da7bd8e2c079efd28f092b9d';
    final wide = mnemonic.replaceAll(' ', '\u3000');
    expect(BIP39.validateMnemonic(wide), isFalse);
    await expectLater(getMnemonicWallet('eth', wide), throwsArgumentError);
    expect((await getMnemonicWallet('eth', wide, standard: true)).address, accounts['eth']!.$1);
    final original = await restoreLegacyMnemonicWallet('eth', wide, expectedAddress: rawAddress);
    expect(original.address, rawAddress);
    await expectLater(restoreLegacyMnemonicWallet('eth', mnemonic, expectedAddress: rawAddress), throwsStateError);
    await expectLater(restoreLegacyMnemonicWallet('eth', wide, expectedAddress: ''), throwsArgumentError);
    await expectLater(getMnemonicWallet('eth', mnemonic.replaceFirst('about', 'abandon')), throwsFormatException);
  });

  test('aliases preserve historical accounts and select canonical settings for new imports', () async {
    const previous = 'kaspa:qz4wk5kawj2vxcgynhn8e35qaqltewaah6cnvd7e9nvytacrpzh4umflec8z0';
    for (final (short, full, canonical) in [
      ('kas', 'kaspa', 'kaspa:qqd6e65yefepe9wk0m9vuxdufxd80sphy67gwwd0vdaumzdt4tc9s3qt0lqeh'),
      ('kls', 'karlsen', 'karlsen:qpsuhjpw4ev2kh60qmv8mgrjnyafya5pjk7anpd9jrnk23n6nxrhwjlkt002l'),
    ]) {
      for (final spelling in [short, short.toUpperCase(), '${short[0].toUpperCase()}${short.substring(1)}']) {
        await expectLater(getMnemonicWallet(spelling, mnemonic), throwsArgumentError);
        expect((await restoreLegacyMnemonicWallet(spelling, mnemonic, expectedAddress: previous)).address, previous);
      }
      expect((await getMnemonicWallet(full, mnemonic)).address, canonical);
      expect((await getMnemonicWallet(short.toUpperCase(), mnemonic, standard: true)).address, canonical);
      final upper = full.toUpperCase();
      expect((await getMnemonicWallet(upper, mnemonic, standard: true)).address, canonical);
      await expectLater(getMnemonicWallet(upper, mnemonic), throwsArgumentError);
      final saved = getChainConfig(short).mainnet;
      expect(saved.bip44Path, BTC_PATH);
      expect(saved.prefix, isEmpty);
      expect((await getMnemonicWallet(short, mnemonic, walletSetting: saved, standard: true)).address, previous);
      await expectLater(restoreLegacyMnemonicWallet(short, mnemonic, expectedAddress: canonical), throwsStateError);
      // These long spellings were never valid in the old importer. Do not replay them on the short-name BTC path.
      await expectLater(restoreLegacyMnemonicWallet(upper, mnemonic, expectedAddress: previous), throwsException);
      await expectLater(restoreLegacyMnemonicWallet(upper, mnemonic, expectedAddress: canonical), throwsException);
    }
    for (final name in ['XBT', 'xBt', 'btcb2', 'BTCB2']) {
      const address = '1LqBGSKuX5yYUonjxT5qGfpUsXKYYWeabA';
      expect((await getMnemonicWallet(name, mnemonic)).address, address);
      expect(await restoreLegacyMnemonicWallet(name, mnemonic, expectedAddress: address), isA<Btcb2Coin>());
    }
  });

  test('registered tickers round-trip without merging distinct chains or guessing unsupported names', () {
    expect(supportCrypto(), Wallet.values.map((wallet) => wallet.name));
    for (final wallet in Wallet.values) {
      expect(getWallet(wallet.name), wallet);
      expect(getWallet(wallet.name.toLowerCase()), wallet);
    }
    expect(getWallet('ScP'), Wallet.SCP);
    expect(getWallet('Sc'), Wallet.SC);
    for (final name in [' kas', 'xbt ', 'karlsen2', 'unknown']) {
      expect(getWallet(name), Wallet.NONE);
      expect(getChainConfig(name).name, 'default');
    }
  });

  test('legacy Unicode inputs replay both the original text and original chain name', () async {
    final wide = mnemonic.replaceAll(' ', '\u3000');
    // Public samples cross-checked against b3fa2fb and 7853541.
    for (final (coin, address) in [
      ('ETH', '0x165f632c52b22829129a4e703da9c8bde5421176'),
      ('sol', 'KSNxy65j3qMPhkeVYFSQypjGaifKJRtzkavSDFtk2EY'),
      ('fil', 'f1vq4bvjrvgaijxo52v4q4ktkrpyknuvaaag45tpq'),
      ('ckb', 'ckb1qyqg6sn6pj7mfz7s4f2579xn2swkg72qwcfqvpwm8r'),
    ]) {
      await expectLater(getMnemonicWallet(coin, wide), throwsArgumentError);
      final restored = await restoreLegacyMnemonicWallet(coin, wide, expectedAddress: address);
      expect(restored.address, address);
      final standard = await getMnemonicWallet(coin, wide, standard: true);
      expect(standard.publicKey, isNot(equals(restored.publicKey)));
      expect(standard.address, (await getMnemonicWallet(coin.toLowerCase(), mnemonic)).address);
    }
  });

  test('mixed-case LTC settings keep the original Taproot fallback account', () async {
    for (final name in ['LTC', 'LtC']) {
      final chain = getChainConfig(name);
      expect(chain.mainnet.bip44Path, "m/44'/0'/0'/0/0");
      final original = await LtcCoin.fromMnemonic(mnemonic, chain.mainnet, true);
      final testnet = await LtcCoin.fromMnemonic(mnemonic, chain.testnet, true);
      expect(original.address, 'ltc1plguuppjuw5uk2rpyjnnzvwsuvy5ctswns9fsvhrvn4qt04ns4nmsmdtf6v');
      expect(testnet.address, 'tltc1plguuppjuw5uk2rpyjnnzvwsuvy5ctswns9fsvhrvn4qt04ns4nmssz0h9e');
      expect(testnet.publicKey, original.publicKey);
      expect(AddressUtils.checkAddressValid(testnet.address, chain.testnet), isTrue);
      expect(AddressUtils.checkAddressValid(testnet.address, chain.mainnet), isFalse);
      await expectLater(getMnemonicWallet(name, mnemonic), throwsArgumentError);
      expect((await getMnemonicWallet(name, mnemonic, standard: true)).address, 'LUWPbpM43E2p7ZSh8cyTBEkvpHmr3cB8Ez');
    }
  });

  test('historical LTC Taproot paths keep the same keys when the network changes', () async {
    final chain = LTCChain();
    final main = await LtcCoin.fromMnemonic(mnemonic, chain.mainnet, true);
    final test = await LtcCoin.fromMnemonic(mnemonic, chain.testnet, true);
    expect(main.address, 'ltc1per6x67kdxcuqkftvl8yppagd7lan6ss4ucweqd7say83wazl4t5qsuz7e3');
    expect(test.address, 'tltc1per6x67kdxcuqkftvl8yppagd7lan6ss4ucweqd7say83wazl4t5qmnxqxy');
    expect(test.publicKey, main.publicKey);
    // The original no-setting Taproot default is BIP86, not the explicit LTCChain BIP44 path.
    final defaultWallet = await LtcCoin.fromMnemonic(mnemonic, null, true);
    expect(defaultWallet.address, 'ltc1puht8rk95c53q3u9w3pf9h3jfcutcrl9lxc7rqsdthjrse4k6sn7q9tuqm9');
    final saved = WalletSetting(bip44Path: "m/86'/2'/0'/0/1", networkType: chain.testnet.networkType);
    final child = await LtcCoin.fromMnemonic(mnemonic, saved, true);
    expect(child.address, 'tltc1p4m4d6s554w3lhamw6pt5je23xvzsqxnz58wc24gc8g9n328yc3xsr7ed5w');
  });

  test('CKB preserves original mainnet identity and rejects a mismatched saved network', () async {
    final chain = CKBChain();
    final original = accounts['ckb']!.$1;
    final recovered = await restoreLegacyMnemonicWallet('ckb', mnemonic, expectedAddress: original, walletSetting: chain.mainnet);
    final test = await getMnemonicWallet('ckb', mnemonic, walletSetting: chain.testnet);
    expect(test.address, 'ckt1qyqpjmmvrusl0klsm7q52wdcgqzelt96lsjq3xmkmn');
    expect(test.publicKey, recovered.publicKey);
    await expectLater(restoreLegacyMnemonicWallet('ckb', mnemonic, expectedAddress: original.toUpperCase()), throwsStateError);
    await expectLater(restoreLegacyMnemonicWallet('ckb', mnemonic, expectedAddress: original, walletSetting: chain.testnet), throwsStateError);
  });

  test('CKB restores the exact recorded full address only for the same network and type-hash lock', () async {
    final chain = CKBChain();
    for (final (setting, modern, legacy) in [
      (
        chain.mainnet,
        'ckb1qzda0cr08m85hc8jlnfp3zer7xulejywt49kt2rr0vthywaa50xwsqgedakp7g0hm0cdlq298xuyqpvl4ja0cfqhp5jft',
        'ckb1qjda0cr08m85hc8jlnfp3zer7xulejywt49kt2rr0vthywaa50xwsxt0ds0jra7m7r0cz3fehpqqt8avht7zg2y9rlv',
      ),
      (
        chain.testnet,
        'ckt1qzda0cr08m85hc8jlnfp3zer7xulejywt49kt2rr0vthywaa50xwsqgedakp7g0hm0cdlq298xuyqpvl4ja0cfqenlarn',
        'ckt1qjda0cr08m85hc8jlnfp3zer7xulejywt49kt2rr0vthywaa50xwsxt0ds0jra7m7r0cz3fehpqqt8avht7zg88uwcn',
      ),
    ]) {
      final short = await getMnemonicWallet('ckb', mnemonic, walletSetting: setting);
      for (final address in [modern, legacy]) {
        final wallet = await restoreLegacyMnemonicWallet('ckb', mnemonic, expectedAddress: address, walletSetting: setting) as CkbCoin;
        expect(wallet.address, address);
        expect(wallet.publicKey, short.publicKey);
        expect(wallet.toLongAddress(), modern);
        final other = setting == chain.mainnet ? chain.testnet : chain.mainnet;
        await expectLater(restoreLegacyMnemonicWallet('ckb', mnemonic, expectedAddress: address, walletSetting: other), throwsStateError);
        await expectLater(restoreLegacyMnemonicWallet('CKB', mnemonic, expectedAddress: address), throwsStateError);
      }
    }
    const dataLock = 'ckb1q2da0cr08m85hc8jlnfp3zer7xulejywt49kt2rr0vthywaa50xwsxt0ds0jra7m7r0cz3fehpqqt8avht7zg47effm';
    expect(AddressUtils.checkAddressValid(dataLock, chain.mainnet), isTrue);
    await expectLater(restoreLegacyMnemonicWallet('ckb', mnemonic, expectedAddress: dataLock), throwsStateError);
  });

  test('saved Filecoin testnet settings take priority over default mainnet', () async {
    final network = getChainConfig('fil').testnet;
    final wallet = await getMnemonicWallet('FIL', mnemonic, walletSetting: network);
    expect(wallet.address, 't1qode47ievxlxzk6z2viuovedabmn3tq6t57uqhq');
    final original = await restoreLegacyMnemonicWallet('FIL', mnemonic, walletSetting: network, expectedAddress: wallet.address);
    expect(original.address, wallet.address);
    expect(AddressUtils.checkAddressValid(wallet.address, getChainConfig('fil').mainnet), isFalse);
  });
}
