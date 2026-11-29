import 'package:test/test.dart';

import 'package:wasm_components/src/runtime/typed_ref.dart';

/// The capability fallback leg of the typed-ref host API. The test runs on
/// the VM (`dart test`, the native leg of the suite), where
/// `dart.library.io` selects `typed_ref_fallback.dart`: there is no module
/// and no wasm-GC heap, so nothing could back a [TypedRef] — the API must
/// say so loudly instead of silently pretending to hold references.
///
/// The supporting-backend behaviour (round trip, identity across handles)
/// is proven on the wasm leg by `test/cases/typed_refs.dart`, which runs
/// under the component runner.
void main() {
  test('the native backend reports no typed-ref support', () {
    expect(TypedRefCapability.supported, isFalse);
  });

  test('the capability check fails loudly, never silently', () {
    expect(
      TypedRefCapability.ensureSupported,
      throwsA(
        isA<UnsupportedError>().having(
          (error) => error.message,
          'message',
          allOf(contains('wasm'), contains('reference')),
        ),
      ),
    );
  });
}
