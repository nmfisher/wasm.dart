import 'package:collection/collection.dart';
import 'package:logging/logging.dart';

import '../../third_party/wasm_builder/wasm_builder.dart' as w;
import '../components/component.dart';
import '../components/definition.dart';
import '../components/index_space.dart';
import '../components/type.dart' as types;
import '../components/type.dart';
import 'interface.dart';

final class Linker {
  final Logger logger;
  final ComponentBuilder component;
  final CoreInstanceIndex? libc;

  /// The drop export names for resources this component defines, keyed by
  /// their resource type. The linker defines such resources itself (instead
  /// of importing them) and attaches the drop export as the resource type's
  /// destructor, which the host runtime calls when it drops an owned
  /// handle.
  final Map<AbiType, String> resourceDtorExports;

  /// Core signatures of the program module's exports, keyed by export name.
  /// Needed to build the resource wrapper modules, which import the
  /// program's functions.
  final Map<String, w.FunctionType> programExportTypes;

  final Map<AbiType, ComponentTypeIndex> _topLevelTypes = {};
  final Map<AbiInterface, ComponentTypeIndex> _interfaces = {};
  final Map<AbiInterface, ComponentInstanceIndex> _importedInstances = {};
  final Map<AbiType, ComponentTypeIndex> _definedResources = {};
  final Map<ComponentTypeIndex, CoreFunctionIndex> _resourceNewPrimitives = {};
  CoreMemoryIndex? _libcMemory;
  CoreFunctionIndex? _libcRealloc;

  CoreInstanceIndex? _program;
  final Map<String, CoreFunctionIndex> _programExports = {};

  new(
    this.component, {
    this.libc,
    Logger? logger,
    this.resourceDtorExports = const {},
    this.programExportTypes = const {},
  }) : logger = .detached('Linker');

  /// The instantiated program, whose core exports back the lifted
  /// functions and the resources' drop exports.
  CoreInstanceIndex? get program => _program;

  set program(CoreInstanceIndex value) {
    _program = value;
  }

  CoreMemoryIndex get libcMemory {
    if (_libcMemory case final memory?) return memory;

    return _libcMemory = component.alias(
      .coreMemory,
      .coreInstanceExport(_requireLibc(), 'memory'),
    );
  }

  CoreFunctionIndex get libcRealloc {
    if (_libcRealloc case final realloc?) return realloc;

    return _libcRealloc = component.alias(
      .coreFunction,
      .coreInstanceExport(_requireLibc(), 'dart_realloc'),
    );
  }

  CoreInstanceIndex _requireLibc() => ArgumentError.checkNotNull(libc, 'libc');

  CoreInstanceIndex _requireProgram() {
    if (_program case final program?) return program;

    throw StateError('Cannot use instantiated program, not instantiated yet.');
  }

  CoreFunctionIndex programExport(String name) {
    return _programExports.putIfAbsent(name, () {
      final program = _requireProgram();
      return component.alias(.coreFunction, .coreInstanceExport(program, name));
    });
  }

  ComponentInstanceIndex importInstance(AbiInterface interface) {
    return _importedInstances.putIfAbsent(interface, () {
      final type = interfaceType(interface);
      return component.importInstance(interface.fullName, type);
    });
  }

  ComponentTypeIndex importType(ImportedAbiType import) {
    final instance = importInstance(import.definingInterface);
    return component.alias(
      .componentType,
      .instanceExport(instance, import.name),
    );
  }

  ModelTypeReference mapType(AbiType type) {
    return ModelTypeReference(
      _addType(
        definitions: component,
        existing: _topLevelTypes,
        type: type,
        resolveImport: resolveUsedType,
        resolveResource: resolveResource,
      ),
    );
  }

  /// Resolves a type referenced through another interface's `use` for a
  /// top-level signature (a lifted function's parameters or result).
  ///
  /// A `use` of a *resource* is the resource itself: a handle of it must
  /// reference the resource type — defined here with its drop export when
  /// this component defines the resource, aliased from the importing
  /// instance otherwise. Going through [importType] instead would import the
  /// defining interface, which for a resource this component itself exports
  /// is an interface the component imports nowhere.
  ComponentTypeIndex resolveUsedType(ImportedAbiType import) {
    final target = import.definingInterface.exportedTypes[import.name];
    if (target is ResourceAbiType) {
      return resolveResource(target);
    }

    return importType(import);
  }

  ComponentTypeIndex resolveResource(ResourceAbiType res) {
    // A resource this component defines is defined here, as a resource type
    // carrying its drop export as the destructor; a resource defined by an
    // imported interface is aliased from that instance.
    final dtorExport = resourceDtorExports[res];
    if (dtorExport != null) {
      return _definedResources.putIfAbsent(res, () {
        if (_program == null) {
          throw StateError(
            'Resource types this component defines can only be referenced '
            'by exported functions (or by their drop exports); "$res" is '
            'referenced before the program is instantiated.',
          );
        }

        return component.addType(
          ResourceType(false, programExport(dtorExport)),
        );
      });
    }

    final instance = importInstance(res.owner);
    final name = res.owner.exportedTypes.entries.firstWhereOrNull(
      (e) => e.value == res,
    );
    if (name == null) {
      throw ArgumentError('Illegal reference to unexported resource type');
    }

    return component.alias(.componentType, .instanceExport(instance, name.key));
  }

  /// The core function type of the program export [name], needed to wrap
  /// functions whose signatures carry resource handles.
  w.FunctionType programExportType(String name) {
    return programExportTypes[name] ??
        (throw StateError(
          'Missing core signature for program export "$name"; the '
          'componentizer needs it to build a resource wrapper.',
        ));
  }

  /// The `canon resource.new` core function for the resource [type]:
  /// creates an owned handle for a rep the program hands out.
  ///
  /// The reverse direction needs no primitive: the canonical ABI hands the
  /// rep over raw when a borrow of a resource the callee defines is passed
  /// back in.
  CoreFunctionIndex resourceNew(ComponentTypeIndex type) {
    return _resourceNewPrimitives.putIfAbsent(type, () {
      return component
          .addCanonPrimitive(
            (index) => ResourceNew(index, ModelTypeReference(type)),
          )
          .createdCoreFunction;
    });
  }

  ComponentTypeIndex interfaceType(AbiInterface interface) {
    return _interfaces.putIfAbsent(interface, () {
      final typeEntries = <AbiType, ComponentTypeIndex>{};
      final mapped = types.InstanceType();

      ComponentTypeIndex importFromOuter(ImportedAbiType import) {
        if (import.definingInterface == interface) {
          return typeEntries[import.inSameInterface!]!;
        }

        // We can't import types in an interface type, but we can import it
        // into the outer component and then use a alias.
        final outer = importType(import);
        return mapped.alias(.componentType, .outer(1, outer));
      }

      ComponentTypeIndex addType(AbiType type) {
        return _addType(
          definitions: mapped,
          existing: typeEntries,
          type: type,
          resolveImport: (import) => importFromOuter(import),
          resolveResource: (_) => throw UnsupportedError(
            'Resources should have been defined here, or be represented as an '
            'imported type.',
          ),
        );
      }

      interface.exportedTypes.forEach((name, type) {
        final ComponentTypeIndex exported;

        if (type is ResourceAbiType) {
          exported = mapped.exportTypeSubResource(name);
        } else {
          final existing = type is ImportedAbiType
              ? importFromOuter(type)
              : addType(type);

          exported = mapped.exportTypeEq(name, existing);
        }

        typeEntries[type] = exported;
      });

      interface.exportedFunctions.forEach((name, function) {
        mapped.exportFunction(
          name,
          mapped.addType(
            types.FunctionType(
              async: function.async,
              parameters: [
                for (final (name, paramType) in function.parameters)
                  .new(
                    label: name,
                    type: ModelTypeReference(addType(paramType)),
                  ),
              ],
              result: switch (function.result) {
                null => null,
                final type => ModelTypeReference(addType(type)),
              },
            ),
          ),
        );
      });

      return component.addType(mapped);
    });
  }
}

ComponentTypeIndex _addType({
  required HasDefinitions definitions,
  required Map<AbiType, ComponentTypeIndex> existing,
  required AbiType type,
  required ComponentTypeIndex Function(ImportedAbiType) resolveImport,
  required ComponentTypeIndex Function(ResourceAbiType) resolveResource,
}) {
  types.ModelTypeReference innerType(AbiType inner) {
    return types.ModelTypeReference(
      _addType(
        definitions: definitions,
        existing: existing,
        type: inner,
        resolveImport: resolveImport,
        resolveResource: resolveResource,
      ),
    );
  }

  return existing.putIfAbsent(type, () {
    if (type is ImportedAbiType) {
      return resolveImport(type);
    } else if (type is ResourceAbiType) {
      return resolveResource(type);
    }

    return definitions.addType(switch (type) {
      SimpleAbiType(:final type) => type,
      EnumAbiType(:final cases) => types.EnumType(cases),
      StreamAbiType(:final element) => types.StreamType(
        element != null ? innerType(element) : null,
      ),
      FutureAbiType(:final element) => types.FutureType(
        element != null ? innerType(element) : null,
      ),
      ResultAbiType(:final ok, :final error) => types.ResultType(
        ok: ok != null ? innerType(ok) : null,
        error: error != null ? innerType(error) : null,
      ),
      OptionAbiType(:final element) => types.OptionType(innerType(element)),
      RecordAbiType(:final fields) => types.RecordType([
        for (final (name, type) in fields)
          .new(label: name, type: innerType(type)),
      ]),
      VariantAbiType(:final variants) => types.VariantType([
        for (final (name, type) in variants)
          .new(label: name, type: type == null ? null : innerType(type)),
      ]),
      VariableLengthListAbiType(:final element) => types.VariableLengthListType(
        elementType: innerType(element),
      ),
      TupleAbiType(:final fields) => types.TupleType([
        for (final field in fields) innerType(field),
      ]),
      FlagsAbiType(:final flags) => types.FlagsType(flags),
      HandleAbiType(:final isOwned, :final resource) =>
        isOwned
            ? types.OwnType(innerType(resource).index)
            : types.BorrowType(innerType(resource).index),
      ImportedAbiType() ||
      ResourceAbiType() => throw AssertionError('handled above'),
    });
  });
}
