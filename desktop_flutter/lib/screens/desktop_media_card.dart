// ignore: deprecated_member_use
import 'package:flutter/material.dart';

class DesktopMediaCard extends StatelessWidget {
  const DesktopMediaCard({
    super.key,
    required this.title,
    required this.accountName,
    required this.labels,
    required this.poster,
    required this.selected,
    required this.actionLabel,
    required this.onActivate,
    required this.selectable,
    this.trailing,
    this.showPoster = true,
  });

  final String title;
  final String accountName;
  final List<String> labels;
  final Widget poster;
  final bool selected;
  final String actionLabel;
  final VoidCallback onActivate;
  final Widget Function(Widget child, String area) selectable;
  final Widget? trailing;
  final bool showPoster;

  @override
  Widget build(BuildContext context) {
    if (!showPoster) {
      return Card(
        color: selected ? Theme.of(context).colorScheme.primaryContainer : null,
        child: Row(
          children: [
            const SizedBox(width: 12),
            Expanded(
              child: selectable(
                Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
                'title',
              ),
            ),
            ?trailing,
            TextButton(onPressed: onActivate, child: Text(actionLabel)),
          ],
        ),
      );
    }
    return Card(
      clipBehavior: Clip.antiAlias,
      color: selected ? Theme.of(context).colorScheme.primaryContainer : null,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            selectable(poster, 'poster'),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: selectable(
                          Text(
                            title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          'title',
                        ),
                      ),
                      ?trailing,
                    ],
                  ),
                  selectable(
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          accountName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.bodyMedium
                              ?.copyWith(
                                color: Theme.of(context)
                                    .colorScheme
                                    .onSurfaceVariant,
                              ),
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 6,
                          runSpacing: 4,
                          children: [
                            for (final label in labels)
                              Chip(
                                visualDensity: VisualDensity.compact,
                                label: Text(
                                  label,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                          ],
                        ),
                      ],
                    ),
                    'details',
                  ),
                  const Spacer(),
                  Align(
                    alignment: Alignment.bottomLeft,
                    child: OutlinedButton(
                      onPressed: onActivate,
                      child: Text(actionLabel),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
