import 'package:flutter/material.dart';

import '../theme/glass_tokens.dart';

/// Shared building blocks for the ROUND3 stage-3 global settings pages.
///
/// Visual only: they borrow the frozen tokens ([GlassScale]) and never create
/// a new backdrop layer.
class SettingsSectionTitle extends StatelessWidget {
  const SettingsSectionTitle(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8, left: 4),
      child: Text(
        text,
        style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
      ),
    );
  }
}

class SettingsRowLabel extends StatelessWidget {
  const SettingsRowLabel(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
    );
  }
}

/// Small `未接入` pill: used on every row / page whose capability is missing.
class UnwiredBadge extends StatelessWidget {
  const UnwiredBadge({super.key, this.label = '未接入'});

  final String label;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: GlassScale.s2,
        vertical: 2,
      ),
      decoration: BoxDecoration(
        color: scheme.errorContainer.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(GlassScale.rXs),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w700,
          color: scheme.onErrorContainer,
        ),
      ),
    );
  }
}

/// Explanatory paragraph (never fakes a runtime fact).
class SettingsNote extends StatelessWidget {
  const SettingsNote(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: TextStyle(
        fontSize: 12,
        height: 1.35,
        color: Theme.of(context).colorScheme.onSurfaceVariant,
      ),
    );
  }
}

/// A wrap of [ChoiceChip]s bound to a typed value.
class SettingsChipGroup<T> extends StatelessWidget {
  const SettingsChipGroup({
    super.key,
    required this.values,
    required this.selected,
    required this.labelOf,
    required this.onSelected,
  });

  final List<T> values;
  final T selected;
  final String Function(T value) labelOf;
  final ValueChanged<T> onSelected;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: GlassScale.s2,
      runSpacing: GlassScale.s2,
      children: <Widget>[
        for (final T value in values)
          ChoiceChip(
            label: Text(labelOf(value)),
            selected: value == selected,
            onSelected: (_) => onSelected(value),
          ),
      ],
    );
  }
}

/// `label : value` line used inside the compact summaries.
textValue(BuildContext context, String label, String value) {
  return SettingsNote('$label：$value');
}
