import 'package:flutter/material.dart';

import '../domain/energy.dart';
import '../domain/micros.dart';
import '../theme.dart';

/// Vitamine und Mineralstoffe mit Balken gegen den Tagesreferenzwert.
/// [counts]/[entries]: wie viele Einträge einen Wert angeben – Open Food Facts kennt sie nur bei einem Teil der
/// Produkte, die Summe ist also eine Untergrenze.
class MicroList extends StatelessWidget {
  const MicroList({super.key, required this.values, required this.sex, this.counts, this.entries});

  final Micros values;
  final Sex? sex;
  final Map<Micro, int>? counts;
  final int? entries;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final children = <Widget>[];
    for (final group in MicroGroup.values) {
      final micros = [
        for (final m in Micro.values)
          if (m.group == group && values.containsKey(m)) m,
      ];
      if (micros.isEmpty) continue;
      children.add(
        Padding(
          padding: EdgeInsets.only(top: children.isEmpty ? 0 : 12, bottom: 4),
          child: Text(group.label, style: theme.textTheme.labelLarge?.copyWith(color: scheme.primary)),
        ),
      );
      for (final m in micros) {
        children.add(_MicroRow(micro: m, grams: values[m]!, reference: m.reference(sex), partial: _partial(m)));
      }
    }
    if (children.isEmpty) {
      return Text(
        'Für diese Lebensmittel sind keine Vitamine oder Mineralstoffe angegeben.',
        style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
      );
    }
    children.add(
      Padding(
        padding: const EdgeInsets.only(top: 12),
        child: Text(
          [
            'Balken: Anteil am Tagesreferenzwert der DGE für Erwachsene.',
            if (entries != null) '* nur aus einem Teil der Einträge bekannt – tatsächlich eher mehr.',
          ].join(' '),
          style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
        ),
      ),
    );
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children);
  }

  bool _partial(Micro m) {
    final n = entries;
    return n != null && (counts?[m] ?? 0) < n;
  }
}

class _MicroRow extends StatelessWidget {
  const _MicroRow({required this.micro, required this.grams, required this.reference, required this.partial});
  final Micro micro;
  final double grams;
  final double reference;
  final bool partial;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final share = micro.display(grams) / reference;
    final percent = (share * 100).round();
    return Semantics(
      label: '${micro.label}: ${formatMicro(micro, grams)}, $percent Prozent des Referenzwerts',
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          children: [
            SizedBox(width: 104, child: Text(micro.label, style: theme.textTheme.bodyMedium)),
            Expanded(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                  value: share.clamp(0, 1).toDouble(),
                  minHeight: 6,
                  backgroundColor: scheme.surfaceContainerHighest,
                  color: share >= 1 ? scheme.primary : scheme.primary.withValues(alpha: 0.6),
                ),
              ),
            ),
            SizedBox(
              width: 112,
              child: Text(
                '${formatMicro(micro, grams)} · $percent %${partial ? '*' : ''}',
                textAlign: TextAlign.end,
                style: theme.textTheme.bodySmall?.copyWith(fontFeatures: tabularFigures),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
