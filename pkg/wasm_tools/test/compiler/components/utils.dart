import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:wasm_tools/src/compiler/components/component.dart';

Future<String> componentToWat(ComponentBuilder builder) async {
  final bytes = builder.serializeToBytes();

  await validateComponent(.value(bytes));

  final (exitCode, stdout, stderr) = await _runWasmTool([
    'print',
  ], .value(bytes));
  if (exitCode != 0) {
    throw ArgumentError('Could not print to WAT: $stderr');
  }

  return stdout;
}

Future<String> componentToWit(ComponentBuilder builder) async {
  final bytes = builder.serializeToBytes();
  final (exitCode, stdout, stderr) = await _runWasmTool([
    'component',
    'wit',
  ], .value(bytes));
  if (exitCode != 0) {
    throw ArgumentError('wasm-tools component wit failed: $stderr');
  }

  return stdout;
}

Future<void> validateComponent(Stream<Uint8List> component) async {
  final (exitCode, _, stderr) = await _runWasmTool([
    'validate',
    '--features',
    'all',
  ], component);
  if (exitCode != 0) {
    throw ArgumentError('wasm-tools validate failed: $stderr');
  }
}

/// wasm-tools' printer annotates definitions with their binary ids —
/// `(func (;16;) …)` — but exactly which constructs carry an annotation
/// varies between wasm-tools versions (CI's printer annotates resource
/// declarations where older ones did not). Strip the annotations so
/// assertions can match on the structural text alone.
String stripWatIdAnnotations(String wat) => wat
    .replaceAll(RegExp(r'\(;[0-9]+;\) '), '')
    .replaceAll(RegExp(r'\(;[0-9]+;\)'), '');

/// A resource declaration carrying its destructor, tolerating the dtor
/// reference syntax drift between wasm-tools versions: older printers emit
/// `(resource (rep i32) (dtor 0))`, newer ones qualify the reference as
/// `(dtor (func 0))`. The index is binary-derived (the drop export's core
/// function in its instance), so it is matched loosely.
final RegExp resourceWithDtorPattern = RegExp(
  r'\(resource \(rep i32\) \(dtor (?:\d+|\(func \d+\))\)\)',
);

Future<(int, String, String)> _runWasmTool(
  List<String> args,
  Stream<Uint8List> stdin,
) async {
  final toWat = await Process.start('wasm-tools', args);
  final stdoutFuture = utf8.decodeStream(toWat.stdout);
  final stderrFuture = utf8.decodeStream(toWat.stderr);

  stdin.cast<List<int>>().pipe(toWat.stdin);
  return await (toWat.exitCode, stdoutFuture, stderrFuture).wait;
}
