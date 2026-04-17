import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/creature.dart';
import '../services/database_service.dart';

final creatureListProvider = StateNotifierProvider<CreatureListNotifier, List<Creature>>((ref) {
  return CreatureListNotifier();
});

class CreatureListNotifier extends StateNotifier<List<Creature>> {
  CreatureListNotifier() : super(DatabaseService.getAllCreatures());

  void refresh() {
    state = DatabaseService.getAllCreatures();
  }

  Future<void> addCreature(Creature creature) async {
    await DatabaseService.addCreature(creature);
    refresh();
  }

  Future<void> updateCreature(Creature creature) async {
    await DatabaseService.updateCreature(creature);
    refresh();
  }

  Future<void> deleteCreature(Creature creature) async {
    await DatabaseService.deleteCreature(creature);
    refresh();
  }
}

final activeCreatureProvider = StateProvider<Creature?>((ref) {
  final list = ref.watch(creatureListProvider);
  return list.isNotEmpty ? list.first : null;
});
