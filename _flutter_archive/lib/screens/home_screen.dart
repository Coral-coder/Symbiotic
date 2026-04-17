import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../providers/creatures_provider.dart';
import '../widgets/creature_avatar.dart';
import '../models/creature.dart';
import 'collection_screen.dart';

class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final creature = ref.watch(activeCreatureProvider);

    if (creature == null) {
      return const Scaffold(body: Center(child: Text('No creatures yet!')));
    }

    return Scaffold(
      backgroundColor: Theme.of(context).colorScheme.background,
      body: Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              Theme.of(context).colorScheme.primary.withOpacity(0.1),
              Theme.of(context).colorScheme.secondary.withOpacity(0.1),
              Theme.of(context).colorScheme.tertiary.withOpacity(0.1),
            ],
          ),
        ),
        child: SafeArea(
          child: Column(
            children: [
              _buildAppBar(context, creature),
              const Spacer(),
              CreatureAvatar(creature: creature, size: 250),
              const Spacer(),
              _buildStatsCard(context, creature, ref),
              _buildActionButtons(context, creature, ref),
              const SizedBox(height: 20),
            ],
          ),
        ),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => Navigator.push(
          context,
          MaterialPageRoute(builder: (context) => const CollectionScreen()),
        ),
        label: const Text('Collection'),
        icon: const Icon(Icons.grid_view_rounded),
        backgroundColor: Colors.white,
        foregroundColor: Colors.black87,
      ),
    );
  }

  Widget _buildAppBar(BuildContext context, Creature creature) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                creature.name,
                style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                  fontWeight: FontWeight.bold,
                  color: Colors.black87,
                ),
              ),
              Text(
                'Healthy & Happy',
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: Colors.black54,
                ),
              ),
            ],
          ),
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withOpacity(0.05),
                  blurRadius: 10,
                )
              ],
            ),
            child: const Icon(Icons.settings_rounded, color: Colors.black54),
          )
        ],
      ),
    );
  }

  Widget _buildStatsCard(BuildContext context, Creature creature, WidgetRef ref) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            children: [
              _buildStatRow(context, 'Hunger', creature.hunger, const Color(0xFFFFB7B2)),
              const SizedBox(height: 16),
              _buildStatRow(context, 'Energy', creature.energy, const Color(0xFFB2E2F2)),
              const SizedBox(height: 16),
              _buildStatRow(context, 'Mood', creature.happiness, const Color(0xFFE2F0CB)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildStatRow(BuildContext context, String label, double value, Color color) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(label, style: const TextStyle(fontWeight: FontWeight.w600, color: Colors.black87)),
            Text('${(value * 100).toInt()}%', style: const TextStyle(color: Colors.black54)),
          ],
        ),
        const SizedBox(height: 8),
        ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: LinearProgressIndicator(
            value: value,
            minHeight: 10,
            backgroundColor: color.withOpacity(0.2),
            valueColor: AlwaysStoppedAnimation<Color>(color),
          ),
        ),
      ],
    );
  }

  Widget _buildActionButtons(BuildContext context, Creature creature, WidgetRef ref) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
        children: [
          _ActionButton(
            icon: Icons.restaurant_rounded,
            label: 'Feed',
            color: const Color(0xFFFFB7B2),
            onPressed: () {
              creature.feed();
              ref.read(creatureListProvider.notifier).updateCreature(creature);
            },
          ),
          _ActionButton(
            icon: Icons.videogame_asset_rounded,
            label: 'Play',
            color: const Color(0xFFE2F0CB),
            onPressed: () {
              creature.play();
              ref.read(creatureListProvider.notifier).updateCreature(creature);
            },
          ),
          _ActionButton(
            icon: Icons.nightlight_round,
            label: 'Rest',
            color: const Color(0xFFB2E2F2),
            onPressed: () {
              creature.rest();
              ref.read(creatureListProvider.notifier).updateCreature(creature);
            },
          ),
        ],
      ),
    );
  }
}

class _ActionButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback onPressed;

  const _ActionButton({
    required this.icon,
    required this.label,
    required this.color,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        InkWell(
          onTap: onPressed,
          borderRadius: BorderRadius.circular(20),
          child: Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: color.withOpacity(0.3),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: color.withOpacity(0.5), width: 2),
            ),
            child: Icon(icon, color: Colors.black87, size: 28),
          ),
        ),
        const SizedBox(height: 4),
        Text(label, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.black54)),
      ],
    );
  }
}
