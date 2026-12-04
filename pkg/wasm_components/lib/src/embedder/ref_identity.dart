// ignore: import_internal_library
import 'dart:_wasm';

import 'package:meta/meta.dart';

/// Identity comparison for internal references: `WasmAnyRef` has no `==`,
/// so box the references and use Dart object identity.
///
/// This is the one identity rule for references in the embedder — the
/// weak-ref/expando stubs (`weak.dart`) and the public typed-ref host API
/// (`runtime/typed_ref.dart`) both route through it, so a reference a host
/// holds under [TypedRef] is found again by an `Expando` lookup and vice
/// versa. Boxing (`WasmAnyRef.toObject`) is value-preserving for the
/// references the component model hands around: Dart heap objects box to
/// themselves, `i31ref`s box to their canonical (identical) small ints.
@internal
bool sameAnyRef(WasmAnyRef? a, WasmAnyRef? b) =>
    identical(a?.toObject(), b?.toObject());
