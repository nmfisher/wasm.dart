/// The typed-ref host API on a backend without wasm-GC references: the
/// degradation leg.
///
/// The native/VM leg of the case suite (and any non-wasm embedder) has no
/// module and no `WasmAnyRef` — there is nothing a host could hold a
/// reference to. The API therefore degrades *loudly* here: the capability
/// probe reports `false`, [TypedRefCapability.ensureSupported] throws an
/// error that names what is missing, and code that still references the
/// [TypedRef] type fails to compile against this leg. Nothing ever
/// silently pretends to hold a reference.
///
/// This is the fallback leg of `runtime/typed_ref.dart` — import that
/// library, not this file.
library;

/// Capability probe for the typed-ref host API on this backend.
abstract final class TypedRefCapability {
  /// Always `false` here: this backend cannot hold module-side
  /// references.
  static const bool supported = false;

  /// Fails loudly, naming the missing capability. Hosts that cannot take
  /// a serializing fallback call this at the seam instead of letting an
  /// unsupported backend proceed without references.
  static Never ensureSupported() => throw UnsupportedError(
    'TypedRef: this backend has no wasm-GC references to hold; '
    'the typed-ref host API needs the wasm component backend',
  );
}
