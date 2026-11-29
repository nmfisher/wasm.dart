import 'package:test_runner/test_runner.dart';

// The typed-ref host API is backend-conditional, so this case follows the
// suite's leg-invariant discipline (see `weak.dart`: record facts that are
// true on every leg) through a probe: on the wasm leg the probe exercises
// the real reference round trip; on the native/VM leg it verifies the loud
// fallback. Both legs record the same number of booleans, all true — each
// position means "this backend handles the facet correctly", which is the
// only answer that is invariant across legs. The wasm leg, which CI's
// component runner exercises, carries the real checks.
import 'typed_refs/probe.dart';

void main() {
  defineTests(const [_typedRefs]);
}

void _typedRefs(BaseResultCollector collector) {
  for (final result in probeTypedRefs()) {
    collector.recordBool(e: result);
  }
}
