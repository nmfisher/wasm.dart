import 'package:test/test.dart';

import 'package:wasm_tools/src/compiler/abi/abi.dart';
import 'package:wasm_tools/src/compiler/abi/linker.dart';
import 'package:wasm_tools/src/compiler/abi/reader.dart';
import 'package:wasm_tools/src/compiler/components/component.dart';
import 'package:wasm_tools/src/compiler/components/definition.dart';
import 'package:wasm_tools/src/third_party/wasm_builder/wasm_builder.dart' as w;

import '../components/utils.dart';

/// A component that defines a resource: the host-visible side is `own<T>` /
/// `borrow<T>` handles, the program passes reps, and the componentizer
/// translates between the two at the boundary.
void main() {
  test('exports a component-defined resource across the boundary', () async {
    final abi = ProgramAbi();
    readAbi(abi, _resourceAbi);

    final component = ComponentBuilder();
    final programDef = component.defineModule(_programModule().build());
    final programExportTypes = <String, w.FunctionType>{
      for (final export in _programModule().build().exports.exported)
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

    // The binary must validate, and the round-tripped WIT must keep the
    // resource and its own/borrow handles.
    final wit = await componentToWit(component);
    expect(wit, contains('resource token'));
    expect(wit, contains('create: func(value: u32) -> token'));
    expect(wit, contains('read: func(value: borrow<token>) -> u32'));

    final wat = await componentToWat(component);
    // The resource type is defined with the drop export as its destructor,
    // and the owned-handle results are translated with the canonical
    // resource.new intrinsic.
    expect(wat, contains('(resource (rep i32) (dtor 0))'));
    expect(wat, contains('canon resource.new'));
  });
}

/// Builds the program module: plain rep traffic, no resource intrinsics —
/// the componentizer performs the handle <-> rep translation.
w.ModuleBuilder _programModule() {
  final module = w.ModuleBuilder('program', null);
  final i32ToI32 = module.types.defineFunction(
    const [w.NumType.i32],
    const [w.NumType.i32],
  );
  final noArgsToI32 = module.types.defineFunction(const [], const [
    w.NumType.i32,
  ]);
  final i32ToVoid = module.types.defineFunction(const [
    w.NumType.i32,
  ], const []);

  final create = module.functions.define(i32ToI32, 'component_0');
  create.body
    ..local_get(create.locals[0])
    ..i32_const(1000)
    ..i32_add()
    ..end();
  create.build();
  module.exports.export('component_0', create.function);

  final read = module.functions.define(i32ToI32, 'component_1');
  read.body
    ..local_get(read.locals[0])
    ..end();
  read.build();
  module.exports.export('component_1', read.function);

  final lastDropped = module.functions.define(noArgsToI32, 'component_2');
  lastDropped.body
    ..i32_const(0)
    ..end();
  lastDropped.build();
  module.exports.export('component_2', lastDropped.function);

  final dtor = module.functions.define(i32ToVoid, 'component_resource0_dtor');
  dtor.body.end();
  dtor.build();
  module.exports.export('component_resource0_dtor', dtor.function);

  return module;
}

const Map<String, Object?> _resourceAbi = {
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
          'result': 1,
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
            {'name': 'value', 'type': 2},
          ],
          'result': 'u32',
          'handle_boundaries': <String, Object?>{
            'borrow_params': <Map<String, Object?>>[
              {'flat': 0, 'resource': 0},
            ],
          },
        },
        'last-dropped': {
          'exported_name': 'component_2',
          'options': <String, Object?>{
            'uses_memory': false,
            'uses_strings': false,
            'uses_realloc': false,
            'is_async': false,
            'uses_callback': false,
          },
          'parameters': <Map<String, Object?>>[],
          'result': 'u32',
        },
      },
      'resources': <String, Object?>{
        '0': {'dtor': 'component_resource0_dtor'},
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
            'result': 1,
          },
          'read': <String, Object?>{
            'name': 'read',
            'kind': 'freestanding',
            'params': <Map<String, Object?>>[
              {'name': 'value', 'type': 2},
            ],
            'result': 'u32',
          },
          'last-dropped': <String, Object?>{
            'name': 'last-dropped',
            'kind': 'freestanding',
            'params': <Map<String, Object?>>[],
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
          'handle': <String, Object?>{'own': 0},
        },
        'owner': null,
      },
      <String, Object?>{
        'name': null,
        'kind': <String, Object?>{
          'handle': <String, Object?>{'borrow': 0},
        },
        'owner': null,
      },
    ],
    'packages': <Map<String, Object?>>[
      <String, Object?>{
        'name': 'demo:component',
        'interfaces': <String, Object?>{'registry': 0},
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
