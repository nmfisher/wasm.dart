/// Backend-neutral probe for the typed-ref host API, one result per facet.
///
/// Backend dispatch follows the case runner's own pattern
/// (`test_runner.dart`): the default leg is the wasm component backend,
/// which gets the real reference probe; `dart.library.io` backends (the
/// native/VM leg) get the fallback probe. Both legs return the same
/// number of results — the case's golden depends on it.
library;

export 'probe_wasm.dart' if (dart.library.io) 'probe_native.dart';
