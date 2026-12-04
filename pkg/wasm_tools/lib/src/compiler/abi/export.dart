import '../components/component.dart';
import '../components/index_space.dart';
import '../components/type.dart';
import 'canonical_options.dart';
import 'interface.dart';
import 'linker.dart';
import 'resource_wrapper.dart';

/// One flat core position whose value crosses between the canonical handle
/// the host sees and the rep the program uses, for a resource this
/// component defines.
typedef HandleBoundary = (int flat, AbiType resource);

final class ExportedInterface {
  /// The interface implemented by the component.
  final AbiInterface interface;

  /// Map from interface method names to exported functions.
  final Map<String, ExportedFunction> functions;

  new({required this.interface, required this.functions});

  ComponentInstanceIndex instantiate(Linker linker) {
    final inlineExports = <(String, Sort, Index)>[];

    for (final MapEntry(:key, :value) in interface.exportedTypes.entries) {
      if (value is ImportedAbiType) continue;

      final typeIndex = linker.mapType(value).index;
      inlineExports.add((key, .componentType, typeIndex));
    }

    // Functions whose signatures carry handles of resources this component
    // defines are wrapped: the wrapper module translates between the
    // canonical handle and the program's rep at the boundary, because the
    // guest itself only ever sees reps.
    final wrapper = ResourceWrapperBuilder(linker, interface.fullName);
    for (final function in functions.values) {
      wrapper.register(function);
    }
    final wrappedFunctions = wrapper.instantiate();

    for (final MapEntry(:key, :value) in functions.entries) {
      final core =
          wrappedFunctions[value.name] ?? linker.programExport(value.name);
      inlineExports.add((
        key,
        .componentFunction,
        value.lift(linker, core: core),
      ));
    }

    return linker.component.instance(inlineExports: inlineExports);
  }
}

final class ExportedFunction {
  /// The core WebAssembly export name of the function.
  final String name;

  /// Options to lift the exported function into a component model function.
  final CanonicalOptions options;
  final AbiFunction function;

  /// Flat core parameter positions carrying a `borrow<T>` of a resource this
  /// component defines: the wrapper translates handle -> rep before calling
  /// the program's function.
  final List<HandleBoundary> borrowParams;

  /// Flat core result positions carrying an `own<T>` of a resource this
  /// component defines: the wrapper translates rep -> handle after the
  /// program's function returns.
  final List<HandleBoundary> ownedResults;

  new({
    required this.name,
    required this.options,
    required this.function,
    this.borrowParams = const [],
    this.ownedResults = const [],
  });

  ComponentFunctionIndex lift(
    Linker linker, {
    required CoreFunctionIndex core,
  }) {
    options.requireDefinitions(linker);

    final lifted = linker.component.canonLift(
      core,
      linker.component.addType(
        FunctionType(
          async: function.async,
          parameters: [
            for (final (name, type) in function.parameters)
              .new(label: name, type: linker.mapType(type)),
          ],
          result: switch (function.result) {
            null => null,
            final result => linker.mapType(result),
          },
        ),
      ),
    );
    options.applyTo(linker, lifted);
    return lifted.createdFunction;
  }
}
