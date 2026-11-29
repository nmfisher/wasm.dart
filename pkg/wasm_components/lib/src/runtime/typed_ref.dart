/// Host-visible typed references — the public M1 surface, "host-visible
/// typed refs (opaque anyref first)".
///
/// A [TypedRef] lets a host hold, identity-compare and hand back
/// references to module-side objects without serializing through linear
/// memory; it is opaque by design (no inspection, no struct narrowing —
/// later milestones). [TypedRefCapability] is the capability check hosts
/// probe before relying on it.
///
/// Backend dispatch follows the case runner's own pattern
/// (`test_runner.dart`): the default leg is the wasm component backend,
/// which gets the real implementation; `dart.library.io` backends (the
/// native/VM leg, which has no module to reference into) get the
/// capability-only degradation, where the API fails loudly instead of
/// silently. Import this library, never a leg file.
library;

export 'typed_ref_wasm.dart' if (dart.library.io) 'typed_ref_fallback.dart';
