/// The typed-ref host API on its supporting backend: a Dart component with
/// a wasm-GC heap, where every module-side object is reachable as a
/// `WasmAnyRef`.
///
/// This is the wasm leg of `runtime/typed_ref.dart` — import that library,
/// not this file, unless the importing code runs on the wasm leg only
/// (the case-suite cases and the runner's `run_components.dart` do exactly
/// that).
library;

// ignore: import_internal_library
import 'dart:_wasm';

import '../embedder/ref_identity.dart';

/// Whether this backend can hold module-side references at all.
///
/// The wasm leg always can. Backends without a wasm-GC heap (the native/VM
/// leg) report `false` and make every typed-ref operation fail loudly —
/// hosts probe this once and take a serializing fallback instead of
/// discovering the gap per operation.
abstract final class TypedRefCapability {
  /// Always `true` here: references exist and the API is real.
  static const bool supported = true;

  /// A no-op on a supporting backend, so hosts can guard unconditionally:
  /// the same call fails loudly where [supported] is `false`.
  static void ensureSupported() {}
}

/// An opaque reference to a module-side object, held on the host side.
///
/// M1 host API ("host-visible typed refs, opaque anyref first"): a host
/// can store these in its own structures, compare them by identity, keep
/// the referent alive, and pass the reference back into the module — all
/// without serializing the referent through linear memory and without any
/// way to inspect it. Inspection and struct narrowing are deliberately
/// absent; they are the next milestone.
///
/// The handle wraps the internal reference representation, [WasmAnyRef] —
/// the same representation the embedder's weak-ref and expando stubs use —
/// and nothing else, so handle identity is reference identity: two handles
/// compare equal exactly when their referents are the same object, using
/// the embedder's shared identity rule ([sameAnyRef]).
///
/// The handle holds the reference strongly, like the embedder's expando
/// entries: as long as a host structure keeps the handle, the module-side
/// referent stays alive. Weak semantics exist only through the SDK's
/// `WeakReference` machinery, not through this type.
final class TypedRef {
  final WasmAnyRef _ref;

  /// Wraps [ref], a reference the module handed out — a host-import
  /// argument, a call result, a field the module exposed. Storing the
  /// handle keeps the referent alive.
  TypedRef(WasmAnyRef ref) : _ref = ref;

  /// Wraps [ref] or preserves `null`, for host structures that hold
  /// optional references (a null weak-ref target, an absent expando
  /// value).
  static TypedRef? wrapNullable(WasmAnyRef? ref) =>
      ref == null ? null : TypedRef(ref);

  /// The internal reference, for passing the referent back into the
  /// module: every existing call plumbing that takes a `WasmAnyRef`
  /// argument — embedder callbacks (`scheduleOnce` and friends),
  /// module-level functions with reference parameters — accepts it. No
  /// conversion, no linear-memory crossing: the reference is the value.
  WasmAnyRef get toRef => _ref;

  /// Identity comparison with `identical` semantics: equal exactly when
  /// [other] wraps the same reference.
  @override
  bool operator ==(Object other) =>
      other is TypedRef && sameAnyRef(_ref, other._ref);

  /// Consistent with [==]: equal handles hash equally, distinct referents
  /// (almost) never collide.
  @override
  int get hashCode => identityHashCode(_ref.toObject());

  /// Opaque on purpose: no referent details leak into host logs.
  @override
  String toString() => 'TypedRef(opaque)';
}
