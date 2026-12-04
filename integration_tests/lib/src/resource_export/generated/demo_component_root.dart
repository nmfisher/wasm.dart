// ignore_for_file: type=warning
import r'package:wasm_components/wasm_components.dart' as i0;

import r'demo_component.dart' as i1;

// ignore: import_internal_library
import r'dart:_wasm' as i2;

import r'package:meta/meta.dart' as i3;

late i1.Registry _unnamedExport0;

/// Drop hook for the `token` resource this component defines.
void Function(int rep)? _registryTokenDrop;

/// The drop path for the `token` resource: the componentizer
/// attaches this export to the resource type, and the host runtime calls it
/// with the rep when it drops an owned handle - which is what releases the
/// referent from the rep table.
@pragma('wasm:export', r'component_resource0_dtor')
i2.WasmVoid _resourceDtor0(i2.WasmI32 rep) {
  _registryTokenDrop?.call(rep.toIntUnsigned());
  return i2.WasmVoid();
}

/// Guest-side glue for the `token` resource this component
/// defines.
///
/// Instantiate once with the state stored per handle (for example
/// `RegistryTokenResource<MyState>()`) and keep the instance for the component's
/// lifetime: handing out `own<i1.RegistryToken>`, resolving `borrow<i1.RegistryToken>` the
/// host passes back, and the drop path are all wired through it. See the
/// `DefinedResource` documentation for the semantics.
base class RegistryTokenResource<S>
    extends i0.DefinedResource<i1.RegistryToken, S> {
  RegistryTokenResource() {
    if (_registryTokenDrop != null) {
      throw StateError(
        'RegistryTokenResource was instantiated twice: instantiate it once and keep '
        'the instance for the component lifetime.',
      );
    }
    _registryTokenDrop = drop;
  }
}

final class RootImports {
  const RootImports._();
}

@i3.RecordUse()
void rootComponent(i1.Registry Function(RootImports) defineComponent) {
  final res = defineComponent(const RootImports._());
  _unnamedExport0 = res;
}

@pragma('wasm:export', r'component_0')
i2.WasmI32 _component_0(i2.WasmI32 p0) {
  final tmp0 = _unnamedExport0.create(value: p0.toIntUnsigned());
  return i2.WasmI32.fromInt(tmp0.handle);
}

@pragma('wasm:export', r'component_1')
i2.WasmI32 _component_1(i2.WasmI32 p0) {
  final tmp0 = i0.Borrowed<i1.RegistryToken>(p0.toIntUnsigned());
  final tmp1 = _unnamedExport0.read(value: tmp0);
  return i2.WasmI32.fromInt(tmp1);
}

@pragma('wasm:export', r'component_2')
i2.WasmI32 _component_2() {
  final tmp0 = _unnamedExport0.lastDroppedRep();
  return i2.WasmI32.fromInt(tmp0);
}

@pragma('wasm:export', r'component_3')
i2.WasmI32 _component_3() {
  final tmp0 = _unnamedExport0.droppedCount();
  return i2.WasmI32.fromInt(tmp0);
}
