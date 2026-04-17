import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../providers/creatures_provider.dart';
import '../widgets/creature_avatar.dart';
import '../models/creature.dart';
import 'breeding_screen.dart';

class CollectionScreen extends ConsumerWidget {
  const CollectionScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final creatures = ref.watch(creatureListProvider);

    return Scaffold(
      backgroundColor: const Color(0xFFFCFCFC),
      appBar: AppBar(
        title: const Text('Your Collection'),
        backgroundColor: Colors.transparent,
        elevation: 0,
      ),
      body: GridView.builder(
        padding: const EdgeInsets.all(24),
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 2,
          crossAxisSpacing: 16,
          mainAxisSpacing: 16,
          childAspectRatio: 0.8,
        ),
        itemCount: creatures.length,
        itemBuilder: (context, index) {
          final creature = creatures[index];
          return _buildCreatureCard(context, creature, ref);
        },
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () {
          Navigator.push(
            context,
            MaterialPageRoute(builder: (context) => const BreedingScreen()),
          );
        },
        label: const Text('Start Breeding'),
        icon: const Icon(Icons.favorite_rounded),
        backgroundColor: const Color(0xFFFFB7B2),
      ),
    );
  }

  Widget _buildCreatureCard(BuildContext context, Creature creature, WidgetRef ref) {
    final isActive = ref.watch(activeCreatureProvider)?.id == creature.id;

    return InkWell(
      onTap: () {
        ref.read(activeCreatureProvider.notifier).state = creature;
        Navigator.pop(context);
      },
      child: Card(
        color: isActive ? Theme.of(context).colorScheme.primary.withOpacity(0.2) : Colors.white,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Hero(
              tag: 'avatar_${creature.id}',
              child: CreatureAvatar(creature: creature, size: 80),
            ),
            const SizedBox(height: 12),
            Text(
              creature.name,
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
            ),
            Text(
              'Gen ${creature.genetics.strength}', // Simple indicator
              style: const TextStyle(color: Colors.black54, fontSize: 12),
            ),
          ],
        ),
      ),
    );
  }
}
