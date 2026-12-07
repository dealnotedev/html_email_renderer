/// Settings shared by the test runner, including browser and CI runs.
abstract final class HtmlTestEnvironment {
  static double get goldenTolerance => _decimal(
    'HTML_EMAIL_RENDERER_GOLDEN_TOLERANCE',
    const String.fromEnvironment(
      'HTML_EMAIL_RENDERER_GOLDEN_TOLERANCE',
      defaultValue: '0.005',
    ),
    maximum: 1,
  );

  static int get fuzzSeeds => _integer(
    'HTML_EMAIL_RENDERER_FUZZ_SEEDS',
    const String.fromEnvironment(
      'HTML_EMAIL_RENDERER_FUZZ_SEEDS',
      defaultValue: '50',
    ),
    minimum: 1,
  );

  static int? get fuzzSeed {
    const value = String.fromEnvironment('HTML_EMAIL_RENDERER_FUZZ_SEED');
    return value.isEmpty
        ? null
        : _integer('HTML_EMAIL_RENDERER_FUZZ_SEED', value, minimum: 0);
  }

  static int get fuzzMaxBytes => _integer(
    'HTML_EMAIL_RENDERER_FUZZ_MAX_BYTES',
    const String.fromEnvironment(
      'HTML_EMAIL_RENDERER_FUZZ_MAX_BYTES',
      defaultValue: '24576',
    ),
    minimum: 256,
  );

  static String? get perfReportPath {
    const value = String.fromEnvironment('HTML_EMAIL_RENDERER_PERF_REPORT');
    return value.isEmpty ? null : value;
  }

  static double get perfBudgetScale => _decimal(
    'HTML_EMAIL_RENDERER_PERF_BUDGET_SCALE',
    const String.fromEnvironment(
      'HTML_EMAIL_RENDERER_PERF_BUDGET_SCALE',
      defaultValue: '1',
    ),
    minimum: 0,
    exclusiveMinimum: true,
  );

  static bool get trackAllLeaks {
    const value = String.fromEnvironment(
      'HTML_EMAIL_RENDERER_LEAK_TRACKING',
      defaultValue: 'false',
    );
    return switch (value) {
      'true' => true,
      'false' => false,
      _ => throw FormatException(
        'Invalid HTML_EMAIL_RENDERER_LEAK_TRACKING: $value',
      ),
    };
  }

  static int _integer(String name, String value, {required int minimum}) {
    final parsed = int.tryParse(value);
    if (parsed == null || parsed < minimum) {
      throw FormatException('Invalid $name: $value');
    }
    return parsed;
  }

  static double _decimal(
    String name,
    String value, {
    double minimum = 0,
    double maximum = double.infinity,
    bool exclusiveMinimum = false,
  }) {
    final parsed = double.tryParse(value);
    if (parsed == null ||
        !parsed.isFinite ||
        (exclusiveMinimum ? parsed <= minimum : parsed < minimum) ||
        parsed > maximum) {
      throw FormatException('Invalid $name: $value');
    }
    return parsed;
  }
}
