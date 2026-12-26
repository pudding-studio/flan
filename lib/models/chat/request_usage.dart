import 'chat_message.dart';
import 'chat_model.dart';

/// One row per provider attempt. Missing usage and unknown prices stay null.
class RequestMeasurement {
  final int elapsedMs;
  final bool success;
  final int? input;
  final int? output;
  final double? cost;
  const RequestMeasurement._(
    this.elapsedMs,
    this.success,
    this.input,
    this.output,
    this.cost,
  );

  factory RequestMeasurement({
    required int elapsedMs,
    required bool success,
    required ModelPricing pricing,
    UsageMetadata? usage,
  }) {
    if (usage == null ||
        usage.promptTokenCount < 0 ||
        usage.candidatesTokenCount < 0 ||
        (usage.thoughtsTokenCount ?? 0) < 0 ||
        usage.promptTokenCount +
                usage.candidatesTokenCount +
                (usage.thoughtsTokenCount ?? 0) ==
            0) {
      return RequestMeasurement._(elapsedMs, success, null, null, null);
    }
    final input = usage.promptTokenCount;
    final cached = (usage.cachedContentTokenCount ?? 0).clamp(0, input).toInt();
    final reasoning = usage.thoughtsTokenCount ?? 0;
    final output = usage.candidatesTokenCount;
    final price =
        pricing.inputPrice == 0 &&
                pricing.outputPrice == 0 &&
                pricing.cachedInputPrice == 0
            ? null
            : pricing.calculateCost(
              promptTokens: input,
              cachedTokens: cached,
              outputTokens: output,
              thinkingTokens: reasoning,
            );
    return RequestMeasurement._(
      elapsedMs,
      success,
      input,
      output + reasoning,
      price != null && price.isFinite && price >= 0 ? price : null,
    );
  }

  Map<String, Object?> toMap() => {
    'request_ok': success ? 1 : 0,
    'elapsed_ms': elapsedMs,
    'input_tokens': input,
    'output_tokens': output,
    'estimated_cost': cost,
  };
}

class RequestUsage {
  final String type;
  final int count;
  final int failures;
  final int? input;
  final int? output;
  final double? cost;
  final double meanMs;
  final bool partial;

  RequestUsage.fromRow(Map<String, Object?> row)
    : type = row['type'] as String,
      count = row['attempts'] as int,
      failures = row['failures'] as int,
      input = row['input'] as int?,
      output = row['output'] as int?,
      cost = (row['cost'] as num?)?.toDouble(),
      meanMs = (row['mean'] as num).toDouble(),
      partial = (row['priced'] as int) < (row['attempts'] as int);
}
