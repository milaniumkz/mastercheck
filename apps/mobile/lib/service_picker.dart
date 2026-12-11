import 'package:flutter/material.dart';

typedef Service = ({String id, String name, String group, String searchTerms});

Future<Service?> showServicePicker(
        BuildContext context, List<Service> services) =>
    showModalBottomSheet<Service>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (context) => _ServicePicker(services: services),
    );

class _ServicePicker extends StatefulWidget {
  const _ServicePicker({required this.services});
  final List<Service> services;

  @override
  State<_ServicePicker> createState() => _ServicePickerState();
}

class _ServicePickerState extends State<_ServicePicker> {
  String query = '';

  String normalize(String value) =>
      value.toLowerCase().replaceAll('ё', 'е').trim();

  Widget entry(Service service) => ListTile(
        title: Text(service.name),
        subtitle: query.isEmpty ? null : Text(service.group),
        onTap: () => Navigator.of(context).pop(service),
      );

  @override
  Widget build(BuildContext context) {
    final groups = <String, List<Service>>{};
    final terms = query.split(RegExp(r'\s+'));
    for (final service in widget.services) {
      final text =
          normalize('${service.group} ${service.name} ${service.searchTerms}');
      if (terms.every(text.contains)) {
        groups.putIfAbsent(service.group, () => []).add(service);
      }
    }
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: FractionallySizedBox(
        heightFactor: 0.85,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          child: Column(
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text('Каталог услуг',
                      style: Theme.of(context).textTheme.titleLarge),
                  IconButton(
                    tooltip: 'Закрыть каталог',
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
              TextField(
                decoration: const InputDecoration(
                  labelText: 'Поиск услуг',
                  prefixIcon: Icon(Icons.search),
                ),
                onChanged: (value) => setState(() => query = normalize(value)),
              ),
              Expanded(
                child: groups.isEmpty
                    ? const Center(child: Text('Услуги не найдены'))
                    : ListView(
                        key: ValueKey(query),
                        children: query.isEmpty
                            ? [
                                for (final group in groups.entries)
                                  ExpansionTile(
                                    key: ValueKey(group.key),
                                    title: Text(group.key),
                                    children: group.value.map(entry).toList(),
                                  ),
                              ]
                            : groups.values
                                .expand((items) => items)
                                .map(entry)
                                .toList(),
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
