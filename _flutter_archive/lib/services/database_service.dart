import 'package:hive_flutter/hive_flutter.dart';
import '../models/creature.dart';

class DatabaseService {
  static const String creatureBoxName = 'creatures';

  static Future<void> init() async {
    await Hive.initFlutter();
    
    // Register Adapters (These will be generated)
    Hive.registerAdapter(PatternTypeAdapter());
    Hive.registerAdapter(ShapeTypeAdapter());
    Hive.registerAdapter(GeneticsAdapter());
    Hive.registerAdapter(CreatureAdapter());

    await Hive.openBox<Creature>(creatureBoxName);
  }

  static Box<Creature> getCreatureBox() {
    return Hive.box<Creature>(creatureBoxName);
  }

  static Future<void> addCreature(Creature creature) async {
    final box = getCreatureBox();
    await box.add(creature);
  }

  static Future<void> updateCreature(Creature creature) async {
    await creature.save();
  }

  static Future<void> deleteCreature(Creature creature) async {
    await creature.delete();
  }

  static List<Creature> getAllCreatures() {
    return getCreatureBox().values.toList();
  }
}
