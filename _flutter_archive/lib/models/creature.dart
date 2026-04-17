import 'dart:math';
import 'package:flutter/material.dart';
import 'package:hive/hive.dart';
import 'package:uuid/uuid.dart';

part 'creature.g.dart';

@HiveType(typeId: 0)
enum PatternType {
  @HiveField(0)
  plain,
  @HiveField(1)
  spots,
  @HiveField(2)
  stripes,
  @HiveField(3)
  nebula,
}

@HiveType(typeId: 1)
enum ShapeType {
  @HiveField(0)
  round,
  @HiveField(1)
  star,
  @HiveField(2)
  bloby,
  @HiveField(3)
  crystal,
}

@HiveType(typeId: 2)
class Genetics extends HiveObject {
  @HiveField(0)
  final double hue; // 0.0 - 360.0

  @HiveField(1)
  final PatternType pattern;

  @HiveField(2)
  final ShapeType shape;

  @HiveField(3)
  final int strength;

  @HiveField(4)
  final int speed;

  @HiveField(5)
  final int vitality;

  Genetics({
    required this.hue,
    required this.pattern,
    required this.shape,
    required this.strength,
    required this.speed,
    required this.vitality,
  });

  factory Genetics.random() {
    final random = Random();
    return Genetics(
      hue: random.nextDouble() * 360,
      pattern: PatternType.values[random.nextInt(PatternType.values.length)],
      shape: ShapeType.values[random.nextInt(ShapeType.values.length)],
      strength: 10 + random.nextInt(20),
      speed: 10 + random.nextInt(20),
      vitality: 10 + random.nextInt(20),
    );
  }

  static Genetics breed(Genetics p1, Genetics p2) {
    final random = Random();
    
    // Mix Hue with slight mutation
    double mixedHue = (p1.hue + p2.hue) / 2;
    if (random.nextDouble() < 0.1) {
      mixedHue = (mixedHue + (random.nextDouble() * 40 - 20)) % 360;
    }

    // Dominant/Recessive simple logic for enums
    PatternType mixedPattern = random.nextBool() ? p1.pattern : p2.pattern;
    ShapeType mixedShape = random.nextBool() ? p1.shape : p2.shape;

    // Mutate enums (5% chance)
    if (random.nextDouble() < 0.05) {
      mixedPattern = PatternType.values[random.nextInt(PatternType.values.length)];
    }
    if (random.nextDouble() < 0.05) {
      mixedShape = ShapeType.values[random.nextInt(ShapeType.values.length)];
    }

    // Stats: Average + small bonus/penalty
    int mixStat(int s1, int s2) {
      int avg = (s1 + s2) ~/ 2;
      return avg + (random.nextInt(5) - 2); // -2 to +2 variation
    }

    return Genetics(
      hue: mixedHue,
      pattern: mixedPattern,
      shape: mixedShape,
      strength: mixStat(p1.strength, p2.strength),
      speed: mixStat(p1.speed, p2.speed),
      vitality: mixStat(p1.vitality, p2.vitality),
    );
  }
}

@HiveType(typeId: 3)
class Creature extends HiveObject {
  @HiveField(0)
  final String id;

  @HiveField(1)
  final String name;

  @HiveField(2)
  final Genetics genetics;

  @HiveField(3)
  double hunger; // 0.0 - 1.0

  @HiveField(4)
  double energy; // 0.0 - 1.0

  @HiveField(5)
  double happiness; // 0.0 - 1.0

  @HiveField(6)
  final DateTime birthday;

  Creature({
    required this.id,
    required this.name,
    required this.genetics,
    this.hunger = 1.0,
    this.energy = 1.0,
    this.happiness = 1.0,
    required this.birthday,
  });

  factory Creature.initial(String name) {
    return Creature(
      id: const Uuid().v4(),
      name: name,
      genetics: Genetics.random(),
      birthday: DateTime.now(),
    );
  }

  factory Creature.offspring(String name, Creature p1, Creature p2) {
    return Creature(
      id: const Uuid().v4(),
      name: name,
      genetics: Genetics.breed(p1.genetics, p2.genetics),
      birthday: DateTime.now(),
    );
  }

  // Care actions
  void feed() {
    hunger = min(1.0, hunger + 0.2);
    happiness = min(1.0, happiness + 0.05);
  }

  void play() {
    if (energy > 0.1) {
      energy -= 0.15;
      happiness = min(1.0, happiness + 0.2);
    }
  }

  void rest() {
    energy = min(1.0, energy + 0.3);
    hunger -= 0.05;
  }

  // Update loop (simulated time)
  void update() {
    hunger = max(0.0, hunger - 0.01);
    energy = max(0.0, energy - 0.005);
    if (hunger < 0.2 || energy < 0.2) {
      happiness = max(0.0, happiness - 0.02);
    }
  }

  Color get color => HSVColor.fromAHSV(1.0, genetics.hue, 0.4, 0.9).toColor();
}
