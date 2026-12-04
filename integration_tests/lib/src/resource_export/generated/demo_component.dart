// ignore_for_file: type=warning
import r'package:wasm_components/wasm_components.dart' as i0;

final class RegistryToken {}

abstract interface class Registry {
  /// Hands a token out to the host as an owned handle: the host can hold,
  /// identity-compare and pass it back, and the referent never serializes
  /// through linear memory.
  i0.Owned<RegistryToken> create({required int value});

  /// Reads a token the host passes back (a borrow) and reports the value
  /// it was created with.
  int read({required i0.Borrowed<RegistryToken> value});

  /// The rep of the owned handle the host dropped last, for tests.
  int lastDroppedRep();

  /// How many owned handles the host has dropped, for tests.
  int droppedCount();
}
