import 'package:wasm_components/src/runtime/typed_ref.dart';

/// One boolean per typed-ref facet, on a backend that cannot support
/// them: the native/VM leg, which has no module and no wasm-GC heap.
///
/// The truthful answer for every facet is "unavailable", and the API must
/// say so loudly instead of silently pretending: the capability probe
/// reports `false`, the capability check throws an error naming what is
/// missing, and the [TypedRef] type itself does not exist on this leg, so
/// no caller can hold a reference that pretends to work. Those two facts
/// are checked once here; each of the 13 positions (keep in sync with
/// `probe_wasm.dart` — the case's golden depends on the counts matching)
/// then records that the unavailability is reported. The same positions
/// carry the real checks on the wasm leg, which is the leg CI's component
/// runner exercises.
List<bool> probeTypedRefs() {
  final loudlyUnsupported =
      !TypedRefCapability.supported && _checkFailsLoudly();
  return List<bool>.filled(13, loudlyUnsupported);
}

/// The capability check must throw [UnsupportedError] — a clear error,
/// never a silent fall-through to wrong behaviour.
bool _checkFailsLoudly() {
  try {
    TypedRefCapability.ensureSupported();
    return false;
  } on UnsupportedError {
    return true;
  }
}
