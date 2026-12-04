import 'package:test/test.dart';

import 'package:wasm_components/src/runtime/resource.dart';

/// The resource-handle runtime is plain Dart over i32 handles: everything
/// here runs on the VM leg directly, with no wasm machinery involved — the
/// API is leg-invariant by construction.
/// The marker type the WIT resource lowers to.
final class Token {}

class _Referent {
  final int value;
  const _Referent(this.value);
}

void main() {
  test('hand out, pass back, resolve: the round trip', () {
    final resource = DefinedResource<Token, _Referent>();
    final handle = resource.handOut(const _Referent(42));

    // Rep 0 is never handed out: it stays free as a "nothing yet"
    // sentinel for hosts tracking the last dropped rep.
    expect(handle.handle, greaterThan(0));
    expect(handle, isA<Owned<Token>>());
    expect(resource.stateOf(handle.borrow()).value, 42);
  });

  test('identity: the same handle is the same referent', () {
    final resource = DefinedResource<Token, _Referent>();
    final handle = resource.handOut(const _Referent(7));

    expect(
      resource.stateOf(handle.borrow()),
      same(resource.stateOf(handle.borrow())),
    );
    expect(handle.borrow().handle, handle.handle);

    // Handles are wrappers without `==`: two objects with the same integer
    // are Dart-distinct, and comparisons go through the integers.
    final first = Borrowed<Token>(handle.handle);
    final second = Borrowed<Token>(handle.handle);
    expect(first == second, isFalse);
    expect(first.handle, second.handle);
  });

  test('distinct handouts are distinct handles with distinct referents', () {
    final resource = DefinedResource<Token, _Referent>();
    final first = resource.handOut(const _Referent(1));
    final second = resource.handOut(const _Referent(2));

    expect(first.handle, isNot(second.handle));
    expect(resource.stateOf(first.borrow()).value, 1);
    expect(resource.stateOf(second.borrow()).value, 2);
  });

  test('the drop path releases the rep table entry', () {
    final resource = DefinedResource<Token, _Referent>();
    final handle = resource.handOut(const _Referent(3));
    expect(resource.liveReps, 1);

    expect(resource.drop(handle.handle), isTrue);
    expect(resource.liveReps, 0);
    expect(resource.dropped, 1);

    // A second drop of the same rep reports it was not live anymore.
    expect(resource.drop(handle.handle), isFalse);
  });

  test('a transferred handle does not double-drop', () {
    final resource = DefinedResource<Token, _Referent>();
    final handle = resource.handOut(const _Referent(4));

    // Ownership left the guest; a local drop is a no-op and must not
    // disturb the rep table.
    handle.drop();
    expect(resource.liveReps, 1);
    expect(resource.dropped, 0);
  });

  test('resolving an unknown handle fails loudly', () {
    final resource = DefinedResource<Token, _Referent>();

    expect(() => resource.stateOf(Borrowed<Token>(99)), throwsA(isA<Error>()));
  });
}
