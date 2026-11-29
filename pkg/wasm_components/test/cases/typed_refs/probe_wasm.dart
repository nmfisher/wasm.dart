// ignore: import_internal_library
import 'dart:_wasm';

import 'package:wasm_components/src/runtime/typed_ref_wasm.dart';

/// One boolean per typed-ref facet, on the backend that supports them.
///
/// The 13 positions (keep in sync with `probe_native.dart` — the case's
/// golden depends on the counts matching):
///
/// 1. the capability is reported as supported
/// 2. equality across two handles to one referent
/// 3. equality is symmetric
/// 4. equal handles hash equally
/// 5. a distinct referent never compares equal
/// 6. a handle never masquerades as its referent or an unrelated object
/// 7. the nullable companion preserves `null`
/// 8. the nullable companion wraps like the plain constructor
/// 9. round trip: the host holds a reference and passes it back; the
///    module confirms the identity
/// 10. round trip through a second handle to the same referent
/// 11. the embedder's expando agrees on identity (same shared rule)
/// 12. an unrelated expando key misses
/// 13. the handle stays opaque in its string form
List<bool> probeTypedRefs() {
  final referent = Object();
  final first = TypedRef(WasmAnyRef.fromObject(referent));
  final second = TypedRef(WasmAnyRef.fromObject(referent));
  final expando = Expando<Object>();
  final key = Object();
  const marker = 'marker';
  expando[key] = marker;

  return [
    TypedRefCapability.supported,
    first == second,
    second == first,
    first.hashCode == second.hashCode,
    first != TypedRef(WasmAnyRef.fromObject(Object())),
    first != referent && first != Object(),
    TypedRef.wrapNullable(null) == null,
    TypedRef.wrapNullable(WasmAnyRef.fromObject(referent)) == first,
    _moduleConfirms(first.toRef, referent),
    _moduleConfirms(second.toRef, referent),
    identical(expando[key], marker),
    expando[Object()] == null,
    first.toString() == 'TypedRef(opaque)',
  ];
}

/// The module side of the round trip: confirms the reference the host
/// passed back still denotes [referent]. An `anyref` parameter is the
/// existing plumbing a host call lands on — no linear-memory crossing.
bool _moduleConfirms(WasmAnyRef ref, Object referent) =>
    identical(ref.toObject(), referent);
