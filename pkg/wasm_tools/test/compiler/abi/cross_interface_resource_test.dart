import 'package:logging/logging.dart';
import 'package:test/test.dart';

import 'package:wasm_tools/src/compiler/abi/abi.dart';
import 'package:wasm_tools/src/compiler/abi/linker.dart';
import 'package:wasm_tools/src/compiler/abi/reader.dart';
import 'package:wasm_tools/src/compiler/components/component.dart';
import 'package:wasm_tools/src/compiler/components/definition.dart';
import 'package:wasm_tools/src/compiler/transform.dart';
import 'package:wasm_tools/src/third_party/wasm_builder/wasm_builder.dart' as w;

import '../components/utils.dart';

/// A component-defined resource used across interfaces: `consumer` has a
/// `use registry.{token}` and its `describe` takes a `borrow<token>`. The
/// bindgen emits the boundary for it exactly like for `registry`'s own
/// functions, so the componentizer must resolve the `use` alias to the
/// resource this component defines instead of importing the defining
/// interface (which the world imports nowhere).
void main() {
  test('cross-interface borrow of a component-defined resource', () async {
    final abi = ProgramAbi();
    readAbi(abi, _crossAbi);

    final transformer = ModuleTransformer(
      _programModule().build(),
      Logger.detached('test'),
      implicitWasiDependencies: false,
    );
    transformer.transform(abi);

    final component = ComponentBuilder();
    final programDef = component.defineModule(transformer.module);
    final programExportTypes = <String, w.FunctionType>{
      for (final export in transformer.module.exports.exported)
        if (export is w.FunctionExport) export.name: export.function.type,
    };

    final linker = Linker(
      component,
      resourceDtorExports: abi.resourceDtorExports,
      programExportTypes: programExportTypes,
    );
    linker.program = component.coreInstantiate(.moduleAndArgs(programDef, {}));

    for (final export in abi.exports) {
      final instance = export.instantiate(linker);
      component.export(
        Export(export.interface.fullName, .componentInstance, instance),
      );
    }

    // The resource is defined once, with its drop export as the destructor,
    // and the component imports nothing: the defining interface is exported,
    // not imported. (The WIT round trip is not usable here: the `token`
    // resource is referenced from two interfaces through `use`, which the
    // wasm-tools WIT printer cannot name — `componentToWat` validates the
    // same binary and shows the structure instead.)
    final wat = stripWatIdAnnotations(await componentToWat(component));
    expect(wat, contains('(resource (rep i32) (dtor'));
    expect(wat, contains('canon resource.new'));
    expect(wat, contains('describe'));
    expect(wat, isNot(contains('(import "demo:cross/registry')));
    expect(wat, isNot(contains("(import 'demo:cross/registry")));
    // M2 note: ExportedInterface.instantiate (export.dart) skips
    // ImportedAbiType on the consuming instance, so consumer's
    // `use registry.{token}` is not re-exported as a `token` aliased from
    // registry's instance - fine for M1's single-interface plugins, where a
    // host never needs the aliased type export. A WIT host that expects the
    // consumer instance to export the use-aliased type needs that re-export
    // added; deferred to M2 by review (do not attempt here).
  });
}

/// Builds the program module: plain rep traffic for all three functions, no
/// resource intrinsics — the componentizer performs the handle <-> rep
/// translation.
w.ModuleBuilder _programModule() {
  final module = w.ModuleBuilder('program', null);
  final i32ToI32 = module.types.defineFunction(
    const [w.NumType.i32],
    const [w.NumType.i32],
  );
  final i32ToVoid = module.types.defineFunction(const [
    w.NumType.i32,
  ], const []);

  // A `main`-shaped entry point for the transformer (see
  // resource_export_test.dart).
  final noArgsToVoid = module.types.defineFunction(const [], const []);
  final argsArray = module.types.defineArray(
    'args',
    elementType: w.FieldType(w.NumType.i32, mutable: false),
  );
  final invokeMainType = module.types.defineFunction([
    w.RefType.def(argsArray, nullable: false),
  ], const []);
  final invokeMain = module.functions.define(invokeMainType, 'invokeMain');
  invokeMain.body.end();
  invokeMain.build();
  module.exports.export('\$invokeMain', invokeMain.function);

  const repTraffic = <(String, int)>[
    ('component_0', 1000),
    ('component_1', 0),
    ('component_2', 0),
  ];
  for (final (name, offset) in repTraffic) {
    final function = module.functions.define(i32ToI32, name);
    function.body
      ..local_get(function.locals[0])
      ..i32_const(offset)
      ..i32_add()
      ..end();
    function.build();
    module.exports.export(name, function.function);
  }

  final dtor = module.functions.define(i32ToVoid, 'component_resource0_dtor');
  dtor.body.end();
  dtor.build();
  module.exports.export('component_resource0_dtor', dtor.function);

  // Keeps the `() -> ()` type alive for the transformer's start function.
  final keepAlive = module.functions.define(noArgsToVoid, 'keepAlive');
  keepAlive.body.end();
  keepAlive.build();

  return module;
}

const Map<String, Object?> _crossAbi = {
  'imports': <Object>[],
  'exports': <Map<String, Object?>>[
    <String, Object?>{
      'implements': 0,
      'functions': {
        'create': {
          'exported_name': 'component_0',
          'options': <String, Object?>{
            'uses_memory': false,
            'uses_strings': false,
            'uses_realloc': false,
            'is_async': false,
            'uses_callback': false,
          },
          'parameters': <Map<String, Object?>>[
            {'name': 'value', 'type': 'u32'},
          ],
          'result': 4,
          'handle_boundaries': <String, Object?>{
            'owned_results': <Map<String, Object?>>[
              {'flat': 0, 'resource': 0},
            ],
          },
        },
        'read': {
          'exported_name': 'component_1',
          'options': <String, Object?>{
            'uses_memory': false,
            'uses_strings': false,
            'uses_realloc': false,
            'is_async': false,
            'uses_callback': false,
          },
          'parameters': <Map<String, Object?>>[
            {'name': 'value', 'type': 1},
          ],
          'result': 'u32',
          'handle_boundaries': <String, Object?>{
            'borrow_params': <Map<String, Object?>>[
              {'flat': 0, 'resource': 0},
            ],
          },
        },
      },
      'resources': <String, Object?>{
        '0': {'dtor': 'component_resource0_dtor'},
      },
    },
    <String, Object?>{
      'implements': 1,
      'functions': {
        'describe': {
          'exported_name': 'component_2',
          'options': <String, Object?>{
            'uses_memory': false,
            'uses_strings': false,
            'uses_realloc': false,
            'is_async': false,
            'uses_callback': false,
          },
          'parameters': <Map<String, Object?>>[
            {'name': 'value', 'type': 3},
          ],
          'result': 'u32',
          'handle_boundaries': <String, Object?>{
            'borrow_params': <Map<String, Object?>>[
              {'flat': 0, 'resource': 0},
            ],
          },
        },
      },
    },
  ],
  'world': <String, Object?>{
    'worlds': <Map<String, Object?>>[
      <String, Object?>{
        'name': 'root',
        'imports': <String, Object?>{},
        'exports': <String, Object?>{
          'interface-0': <String, Object?>{
            'interface': <String, Object?>{'id': 0},
          },
          'interface-1': <String, Object?>{
            'interface': <String, Object?>{'id': 1},
          },
        },
        'package': 1,
      },
    ],
    'interfaces': <Map<String, Object?>>[
      <String, Object?>{
        'name': 'registry',
        'types': <String, Object?>{'token': 0},
        'functions': <String, Object?>{
          'create': <String, Object?>{
            'name': 'create',
            'kind': 'freestanding',
            'params': <Map<String, Object?>>[
              {'name': 'value', 'type': 'u32'},
            ],
            'result': 4,
          },
          'read': <String, Object?>{
            'name': 'read',
            'kind': 'freestanding',
            'params': <Map<String, Object?>>[
              {'name': 'value', 'type': 1},
            ],
            'result': 'u32',
          },
        },
        'package': 0,
      },
      <String, Object?>{
        'name': 'consumer',
        'types': <String, Object?>{'token': 2},
        'functions': <String, Object?>{
          'describe': <String, Object?>{
            'name': 'describe',
            'kind': 'freestanding',
            'params': <Map<String, Object?>>[
              {'name': 'value', 'type': 3},
            ],
            'result': 'u32',
          },
        },
        'package': 0,
      },
    ],
    'types': <Map<String, Object?>>[
      <String, Object?>{
        'name': 'token',
        'kind': 'resource',
        'owner': <String, Object?>{'interface': 0},
      },
      <String, Object?>{
        'name': null,
        'kind': <String, Object?>{
          'handle': <String, Object?>{'borrow': 0},
        },
        'owner': null,
      },
      <String, Object?>{
        'name': 'token',
        'kind': <String, Object?>{'type': 0},
        'owner': <String, Object?>{'interface': 1},
      },
      <String, Object?>{
        'name': null,
        'kind': <String, Object?>{
          'handle': <String, Object?>{'borrow': 2},
        },
        'owner': null,
      },
      <String, Object?>{
        'name': null,
        'kind': <String, Object?>{
          'handle': <String, Object?>{'own': 0},
        },
        'owner': null,
      },
    ],
    'packages': <Map<String, Object?>>[
      <String, Object?>{
        'name': 'demo:cross@0.1.0',
        'interfaces': <String, Object?>{'registry': 0, 'consumer': 1},
        'worlds': <String, Object?>{},
      },
      <String, Object?>{
        'name': 'root:component',
        'interfaces': <String, Object?>{},
        'worlds': <String, Object?>{'root': 0},
      },
    ],
  },
};
