// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'creature.dart';

// **************************************************************************
// TypeAdapterGenerator
// **************************************************************************

class GeneticsAdapter extends TypeAdapter<Genetics> {
  @override
  final int typeId = 2;

  @override
  Genetics read(BinaryReader reader) {
    final numOfFields = reader.readByte();
    final fields = <int, dynamic>{
      for (int i = 0; i < numOfFields; i++) reader.readByte(): reader.read(),
    };
    return Genetics(
      hue: fields[0] as double,
      pattern: fields[1] as PatternType,
      shape: fields[2] as ShapeType,
      strength: fields[3] as int,
      speed: fields[4] as int,
      vitality: fields[5] as int,
    );
  }

  @override
  void write(BinaryWriter writer, Genetics obj) {
    writer
      ..writeByte(6)
      ..writeByte(0)
      ..write(obj.hue)
      ..writeByte(1)
      ..write(obj.pattern)
      ..writeByte(2)
      ..write(obj.shape)
      ..writeByte(3)
      ..write(obj.strength)
      ..writeByte(4)
      ..write(obj.speed)
      ..writeByte(5)
      ..write(obj.vitality);
  }

  @override
  int get hashCode => typeId.hashCode;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is GeneticsAdapter &&
          runtimeType == other.runtimeType &&
          typeId == other.typeId;
}

class CreatureAdapter extends TypeAdapter<Creature> {
  @override
  final int typeId = 3;

  @override
  Creature read(BinaryReader reader) {
    final numOfFields = reader.readByte();
    final fields = <int, dynamic>{
      for (int i = 0; i < numOfFields; i++) reader.readByte(): reader.read(),
    };
    return Creature(
      id: fields[0] as String,
      name: fields[1] as String,
      genetics: fields[2] as Genetics,
      hunger: fields[3] as double,
      energy: fields[4] as double,
      happiness: fields[5] as double,
      birthday: fields[6] as DateTime,
    );
  }

  @override
  void write(BinaryWriter writer, Creature obj) {
    writer
      ..writeByte(7)
      ..writeByte(0)
      ..write(obj.id)
      ..writeByte(1)
      ..write(obj.name)
      ..writeByte(2)
      ..write(obj.genetics)
      ..writeByte(3)
      ..write(obj.hunger)
      ..writeByte(4)
      ..write(obj.energy)
      ..writeByte(5)
      ..write(obj.happiness)
      ..writeByte(6)
      ..write(obj.birthday);
  }

  @override
  int get hashCode => typeId.hashCode;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is CreatureAdapter &&
          runtimeType == other.runtimeType &&
          typeId == other.typeId;
}

class PatternTypeAdapter extends TypeAdapter<PatternType> {
  @override
  final int typeId = 0;

  @override
  PatternType read(BinaryReader reader) {
    switch (reader.readByte()) {
      case 0:
        return PatternType.plain;
      case 1:
        return PatternType.spots;
      case 2:
        return PatternType.stripes;
      case 3:
        return PatternType.nebula;
      default:
        return PatternType.plain;
    }
  }

  @override
  void write(BinaryWriter writer, PatternType obj) {
    switch (obj) {
      case PatternType.plain:
        writer.writeByte(0);
        break;
      case PatternType.spots:
        writer.writeByte(1);
        break;
      case PatternType.stripes:
        writer.writeByte(2);
        break;
      case PatternType.nebula:
        writer.writeByte(3);
        break;
    }
  }

  @override
  int get hashCode => typeId.hashCode;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is PatternTypeAdapter &&
          runtimeType == other.runtimeType &&
          typeId == other.typeId;
}

class ShapeTypeAdapter extends TypeAdapter<ShapeType> {
  @override
  final int typeId = 1;

  @override
  ShapeType read(BinaryReader reader) {
    switch (reader.readByte()) {
      case 0:
        return ShapeType.round;
      case 1:
        return ShapeType.star;
      case 2:
        return ShapeType.bloby;
      case 3:
        return ShapeType.crystal;
      default:
        return ShapeType.round;
    }
  }

  @override
  void write(BinaryWriter writer, ShapeType obj) {
    switch (obj) {
      case ShapeType.round:
        writer.writeByte(0);
        break;
      case ShapeType.star:
        writer.writeByte(1);
        break;
      case ShapeType.bloby:
        writer.writeByte(2);
        break;
      case ShapeType.crystal:
        writer.writeByte(3);
        break;
    }
  }

  @override
  int get hashCode => typeId.hashCode;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ShapeTypeAdapter &&
          runtimeType == other.runtimeType &&
          typeId == other.typeId;
}
