import 'dart:convert';
import 'dart:io';

import 'package:crypto_wallet_util/transaction.dart';

// Run once per process. CSV columns: load µs, first digest µs, initial RSS, current RSS, peak RSS (bytes).
Future<void> main(List<String> args) async {
  final fixture = File('test/transaction/data/sc_unsigned.json');
  final unsigned = ScUnsignedTransaction.fromJson(jsonDecode(fixture.readAsStringSync()));
  final rss = ProcessInfo.currentRss;
  final sw = Stopwatch()..start();
  final builder = await ScTransactionBuilder.create(wasmLoader: () => File(args.single).readAsBytes());
  final load = sw.elapsedMicroseconds;
  try {
    final result = await builder.build(unsigned);
    sw.stop();
    if (result.toSign.single != 'c191c3f2478833e66eb8911038f7fbe4f1810ec16cb3f0628c0ccfe7a4bc2f4d') {
      throw StateError('SC reference digest mismatch');
    }
    stdout.writeln([load, sw.elapsedMicroseconds, rss, ProcessInfo.currentRss, ProcessInfo.maxRss].join(','));
  } finally {
    builder.dispose();
  }
}
