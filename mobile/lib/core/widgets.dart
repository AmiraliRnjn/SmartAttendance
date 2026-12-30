import 'package:flutter/material.dart';

/// Loading, error, empty and pull-to-refresh states for any list request.
class AsyncList<T> extends StatefulWidget {
  const AsyncList({super.key, required this.load, required this.itemBuilder, required this.emptyText, this.header});
  final Future<List<T>> Function() load;
  final Widget Function(BuildContext context, T item, Future<void> Function() reload) itemBuilder;
  final String emptyText;
  final Widget? header;

  @override
  State<AsyncList<T>> createState() => _AsyncListState<T>();
}

class _AsyncListState<T> extends State<AsyncList<T>> {
  late Future<List<T>> _future = widget.load();

  Future<void> _reload() async {
    if (!mounted) return;
    final next = widget.load();
    setState(() {
      _future = next;
    });
    try {
      await next;
    } catch (_) {
      // Shown by the builder.
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<List<T>>(
        future: _future,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          final items = snapshot.data ?? <T>[];
          return RefreshIndicator(
            onRefresh: _reload,
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.all(16),
              children: [
                ?widget.header,
                if (snapshot.hasError)
                  Message(icon: Icons.cloud_off, text: '${snapshot.error}', onRetry: _reload)
                else if (items.isEmpty)
                  Message(icon: Icons.inbox_outlined, text: widget.emptyText, onRetry: _reload)
                else
                  for (final item in items) widget.itemBuilder(context, item, _reload),
              ],
            ),
          );
        },
      );
}

class Message extends StatelessWidget {
  const Message({super.key, required this.icon, required this.text, this.onRetry});
  final IconData icon;
  final String text;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.all(32),
        child: Column(children: [
          Icon(icon, size: 56, color: Theme.of(context).colorScheme.outline),
          const SizedBox(height: 12),
          Text(text, textAlign: TextAlign.center),
          if (onRetry != null) TextButton(onPressed: onRetry, child: const Text('تلاش دوباره')),
        ]),
      );
}

void showError(BuildContext context, Object error) =>
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$error')));
