import '../../third_party/wasm_builder/wasm_builder.dart' as w;

import '../components/component.dart';
import '../components/index_space.dart';
import 'export.dart';
import 'interface.dart';
import 'linker.dart';

/// Builds the core module translating between the canonical handle the host
/// sees and the rep the program uses, for resources this component defines.
///
/// The guest itself only ever sees reps: the bindgen generates plain rep
/// traffic and no intrinsics. At the component boundary the translation is
/// this wrapper's job, and the canonical ABI already does half of it:
/// passing a `borrow<T>` of a resource the callee itself defines hands the
/// rep over raw (no handle, no borrow tracking). The remaining half is the
/// wrapper's: an `own<T>` result must become a real handle, so it calls
/// `canon resource.new` on the rep the program returns.
///
/// One wrapper module is built per exported interface that needs it. The
/// module imports the program's functions plus the resource intrinsics and
/// exports the wrapped functions under their original names; [instantiate]
/// returns the core functions to lift instead of the program's exports.
final class ResourceWrapperBuilder {
  final Linker _linker;
  final String _debugName;

  w.ModuleBuilder? _module;
  final Map<AbiType, int> _resourceIds = {};
  final Map<AbiType, w.ImportedFunction> _newImports = {};
  final List<String> _wrappedFunctions = [];

  ResourceWrapperBuilder(this._linker, this._debugName);

  /// Registers [function] for wrapping if its signature carries an
  /// `own<T>` result of a resource this component defines.
  ///
  /// Borrow parameters of such resources are rep traffic already (the
  /// canonical ABI hands the rep over raw when the callee defines the
  /// resource), so only their shape is validated here.
  void register(ExportedFunction function) {
    if (function.ownedResults.isEmpty) {
      if (function.borrowParams.isNotEmpty) {
        _checkBoundaries(function, _linker.programExportType(function.name));
      }
      return;
    }

    final module = _module ??= w.ModuleBuilder('$_debugName-resources', null);
    final programType = _linker.programExportType(function.name);

    _checkBoundaries(function, programType);

    // The wrapper function has the program's core signature; the type is
    // re-declared here because types belong to their module.
    final wrapperType = module.types.defineFunction(
      programType.inputs,
      programType.outputs,
    );
    final program = module.functions.import('p', function.name, wrapperType);
    final wrapped = module.functions.define(wrapperType, function.name);

    final body = wrapped.body;

    for (final local in wrapped.locals) {
      body.local_get(local);
    }
    body.call(program);

    // The converted result must be the only result: the value can only be
    // transformed while it is on top of the stack.
    for (final (_, resource) in function.ownedResults) {
      body.call(_newImport(resource));
    }

    body.end();
    wrapped.build();
    module.exports.export(function.name, wrapped.function);
    _wrappedFunctions.add(function.name);
  }

  /// Instantiates the wrapper module and returns the core functions to
  /// lift, keyed by the program export names they replace. Empty when no
  /// function of the interface needed wrapping.
  Map<String, CoreFunctionIndex> instantiate() {
    final module = _module;
    if (module == null) {
      return const {};
    }

    // The intrinsics: a `canon resource.new` core function per resource
    // type, exported from a core instance the wrapper module imports.
    final intrinsicExports = <(String, Sort, Index)>[];
    _resourceIds.forEach((resource, id) {
      final type = _linker.mapType(resource).index;
      intrinsicExports.add((
        'resource$id.new',
        .coreFunction,
        _linker.resourceNew(type),
      ));
    });
    final intrinsics = _linker.component.coreInstantiate(
      .inlineExports(intrinsicExports),
    );

    final program = _linker.program;
    if (program == null) {
      throw StateError(
        'Cannot instantiate the resource wrapper before the program.',
      );
    }

    final wrapperModule = _linker.component.defineModule(module.build());
    final instance = _linker.component.coreInstantiate(
      .moduleAndArgs(wrapperModule, {'p': program, 'c': intrinsics}),
    );

    return {
      for (final name in _wrappedFunctions)
        name: _linker.component.alias(
          .coreFunction,
          .coreInstanceExport(instance, name),
        ),
    };
  }

  w.ImportedFunction _newImport(AbiType resource) {
    return _newImports.putIfAbsent(resource, () {
      _resourceIds.putIfAbsent(resource, () => _resourceIds.length);
      return _module!.functions.import(
        'c',
        'resource${_resourceIds[resource]}.new',
        _newSignature(),
      );
    });
  }

  w.FunctionType _newSignature() {
    return _module!.types.defineFunction(
      const [w.NumType.i32],
      const [w.NumType.i32],
    );
  }

  void _checkBoundaries(ExportedFunction function, w.FunctionType type) {
    for (final (flat, _) in function.borrowParams) {
      if (flat >= type.inputs.length) {
        throw ArgumentError.value(
          flat,
          'flat',
          'Borrow boundary of "${function.name}" is outside its core '
              'signature',
        );
      }
      _requireI32(type.inputs[flat], function.name, flat);
    }

    if (function.ownedResults.isNotEmpty) {
      if (type.outputs.length != 1) {
        throw UnsupportedError(
          'Converting an owned handle result of "${function.name}" requires '
          'a single core result, got ${type.outputs.length}.',
        );
      }
      final flat = function.ownedResults.single.$1;
      if (flat != 0) {
        throw ArgumentError.value(
          flat,
          'flat',
          'Owned handle results are translated at core result 0',
        );
      }
      _requireI32(type.outputs[flat], function.name, flat);
    }
  }

  void _requireI32(w.ValueType type, String function, int flat) {
    if (type != w.NumType.i32) {
      throw UnsupportedError(
        'The resource handle at flat position $flat of "$function" is not '
        'an i32 in the program\'s core signature.',
      );
    }
  }
}
