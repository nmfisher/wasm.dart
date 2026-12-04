/// Handles for WIT resources: [Owned] models `own<T>`, [Borrowed] models
/// `borrow<T>`, and [DefinedResource] is the guest-side runtime for a
/// resource type the component itself defines.
///
/// # Handle identity
///
/// A handle is a plain Dart wrapper over one i32, and the handle classes
/// deliberately do not override `==` or `hashCode`: two handle objects are
/// distinct Dart objects even when their integers match, so comparing
/// handles with `==` compares wrappers, not handles. Compare the
/// [ResourceHandle.handle] integers instead.
///
/// The integer of an `own<T>` handle identifies a single live handle
/// allocation, not a referent: the Canonical ABI gives `own<T>` unique
/// ownership, so handing the same referent out twice allocates two handles
/// with distinct integers and two rep-table entries, and once the host has
/// dropped a handle its index can be recycled for a later allocation. Two
/// live handles of the same resource type denote the same referent exactly
/// when their integers are equal; a guest-side confirm path exists for
/// tests through [DefinedResource.stateOf].
///
/// For a resource the component defines, the integer a guest-side handle
/// carries is the *rep* index into that resource's rep table (the
/// componentizer translates between the host-visible handle and the rep at
/// the boundary), so on the guest leg "same rep" is "same live handle
/// allocation" as well.
///
/// These types are deliberately leg-invariant: no conditional imports, no
/// `dart:_wasm` in any public signature. They exist and behave the same on
/// every target, like `WeakReference` in the case suite.
library;

sealed class ResourceHandle<T> {
  final int handle;

  new(this.handle);
}

final class Owned<T> extends ResourceHandle<T> {
  final void Function(int) _drop;

  new(super.handle, this._drop);

  /// An owned handle whose ownership has left this guest — handed out to
  /// the host through a [DefinedResource].
  ///
  /// The host now owns the handle: when the host drops it, the resource's
  /// drop path removes the referent from the guest's rep table. Dropping
  /// the handle locally must therefore do nothing instead of double-dropping
  /// a handle this guest no longer owns.
  Owned.transferred(super.handle) : _drop = _transferredNoDrop;

  void drop() {
    _drop(handle);
  }

  Borrowed<T> borrow() => Borrowed(handle);

  static void _transferredNoDrop(int handle) {}
}

final class Borrowed<T> extends ResourceHandle<T> {
  new(super.handle);
}

/// The guest-side runtime for one resource type this component defines.
///
/// A component that hands `own<T>` out to its host stores the referent for
/// each handle it creates in a rep table — a `Map` from a rep index chosen
/// by this guest to the referent. [handOut] allocates a rep and returns the
/// handle to give the host; [stateOf] resolves a handle the host passed back
/// (a `borrow<T>`) to the referent; [drop] is the drop path the host
/// triggers when it releases an owned handle — it removes the rep from the
/// table, which is what releases the referent.
///
/// [T] is the marker type the WIT resource lowers to (what `own<T>` /
/// `borrow<T>` reference in signatures); [S] is the per-rep state this guest
/// chooses to store, so the rep table never needs a dynamic cast: pick [S]
/// to be your referent type.
///
/// One instance serves one resource type. The generated world glue provides
/// a subclass per resource (its drop export forwards into [drop]), so the
/// host dropping a handle releases the referent even without any further
/// guest code running.
base class DefinedResource<T, S> {
  final Map<int, S> _reps = {};

  /// Rep 0 is never handed out, so it stays free as a "nothing yet"
  /// sentinel (the integration demo's `lastDroppedRep` starts there).
  int _nextRep = 1;
  int _dropped = 0;

  /// Hands [state] out to the host as an owned handle.
  ///
  /// Ownership leaves the guest: the returned [Owned] handle is
  /// transferred (its local `drop` is a no-op). The host holds it, can
  /// compare its integer against other live handles of this resource type,
  /// passes it back as a `borrow<T>`, and eventually drops it — at which
  /// point [drop] removes [state] from the rep table.
  ///
  /// Each call allocates a fresh rep: `own<T>` is unique ownership, so
  /// handing the same [state] out twice yields two independent handles
  /// (and two independent drops), not two handles onto one referent.
  Owned<T> handOut(S state) {
    final rep = _nextRep++;
    _reps[rep] = state;
    return Owned<T>.transferred(rep);
  }

  /// Resolves a handle the host passed back — a `borrow<T>` argument — to
  /// the state [handOut] stored for it.
  ///
  /// This is the guest-side confirm path for handle identity: the same
  /// handle always resolves to the same state, and two distinct handles
  /// resolve to distinct handouts.
  S stateOf(Borrowed<T> handle) => _reps[handle.handle]!;

  /// The drop path for this resource: the host dropped an owned handle, so
  /// the referent must go.
  ///
  /// Returns whether the rep was live (the host dropped a handle this
  /// resource had handed out).
  bool drop(int rep) {
    _dropped++;
    return _reps.remove(rep) != null;
  }

  /// The number of live reps: handles handed out and not yet dropped.
  int get liveReps => _reps.length;

  /// The number of owned handles the host has dropped.
  int get dropped => _dropped;
}
