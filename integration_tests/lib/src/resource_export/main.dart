import 'package:wasm_components/wasm_components.dart' show Borrowed, Owned;

import 'generated/demo_component.dart';
import 'generated/demo_component_root.dart';

/// A component defining a resource: the host holds `own<token>` handles,
/// passes them back as `borrow<token>`, and drops them - the referents never
/// serialize through linear memory.
void main() {
  rootComponent((_) => const _Registry());
}

final class _TokenState {
  const _TokenState(this.value);

  final int value;
}

/// The resource glue, with the drop path observed for the tests: the host
/// runtime calls the drop export with the rep when it releases a handle.
base class _TokenResource extends RegistryTokenResource<_TokenState> {
  int lastDroppedRep = 0;

  @override
  bool drop(int rep) {
    lastDroppedRep = rep;
    return super.drop(rep);
  }
}

final _tokens = _TokenResource();

final class _Registry implements Registry {
  const _Registry();

  @override
  Owned<RegistryToken> create({required int value}) =>
      _tokens.handOut(_TokenState(value));

  @override
  int read({required Borrowed<RegistryToken> value}) =>
      _tokens.stateOf(value).value;

  @override
  int lastDroppedRep() => _tokens.lastDroppedRep;

  @override
  int droppedCount() => _tokens.dropped;
}
