import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../providers/creatures_provider.dart';
import '../models/creature.dart';
import '../widgets/creature_avatar.dart';

class BreedingScreen extends ConsumerStatefulWidget {
  const BreedingScreen({super.key});

  @override
  ConsumerState<BreedingScreen> createState() => _BreedingScreenState();
}

class _BreedingScreenState extends ConsumerState<BreedingScreen> {
  Creature? parent1;
  Creature? parent2;
  bool isBreeding = false;

  @override
  Widget build(BuildContext context) {
    final creatures = ref.watch(creatureListProvider);

    return Scaffold(
      backgroundColor: const Color(0xFFF7F7F7),
      appBar: AppBar(
        title: const Text('Breeding Center'),
        backgroundColor: Colors.transparent,
        elevation: 0,
      ),
      body: isBreeding ? _buildBreedingAnimation() : Column(
        children: [
          const Padding(
            padding: EdgeInsets.all(24),
            child: Text(
              'Select two parents to create a new creature!',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 18, color: Colors.black54),
            ),
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              _ParentSlot(
                creature: parent1,
                label: 'Parent 1',
                onTap: () => _selectParent(1, creatures),
              ),
              const Icon(Icons.add, size: 32, color: Colors.grey),
              _ParentSlot(
                creature: parent2,
                label: 'Parent 2',
                onTap: () => _selectParent(2, creatures),
              ),
            ],
          ),
          const Spacer(),
          Padding(
            padding: const EdgeInsets.all(32),
            child: ElevatedButton(
              onPressed: (parent1 != null && parent2 != null) ? _startBreeding : null,
              style: ElevatedButton.styleFrom(
                primary: const Color(0xFFFFB7B2),
                onPrimary: Colors.white,
                minimumSize: const Size(double.infinity, 60),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
              ),
              child: const Text('BREED OFFSPRING', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
            ),
          ),
        ],
      ),
    );
  }

  void _selectParent(int slot, List<Creature> creatures) {
    showModalBottomSheet(
      context: context,
      builder: (context) => ListView.builder(
        itemCount: creatures.length,
        itemBuilder: (context, index) {
          final c = creatures[index];
          // Don't select the same creature for both slots
          if (slot == 1 && c.id == parent2?.id) return const SizedBox.shrink();
          if (slot == 2 && c.id == parent1?.id) return const SizedBox.shrink();

          return ListTile(
            leading: CreatureAvatar(creature: c, size: 40),
            title: Text(c.name),
            onTap: () {
              setState(() {
                if (slot == 1) parent1 = c;
                else parent2 = c;
              });
              Navigator.pop(context);
            },
          );
        },
      ),
    );
  }

  void _startBreeding() async {
    setState(() => isBreeding = true);
    
    // Simulate animation delay
    await Future.delayed(const Duration(seconds: 3));
    
    final offspring = Creature.offspring(
      'Newbie ${ref.read(creatureListProvider).length}',
      parent1!,
      parent2!,
    );

    await ref.read(creatureListProvider.notifier).addCreature(offspring);
    
    if (mounted) {
      showDialog(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Congratulations!'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('A new creature has been born!'),
              const SizedBox(height: 20),
              CreatureAvatar(creature: offspring, size: 120),
              const SizedBox(height: 10),
              Text(offspring.name, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 18)),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () {
                Navigator.pop(context); // Close dialog
                Navigator.pop(context); // Back to Collection
              },
              child: const Text('OK'),
            )
          ],
        ),
      );
      setState(() => isBreeding = false);
    }
  }

  Widget _buildBreedingAnimation() {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: const [
          CircularProgressIndicator(color: Color(0xFFFFB7B2)),
          SizedBox(height: 24),
          Text('Mixing Genes...', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: Colors.grey)),
        ],
      ),
    );
  }
}

class _ParentSlot extends StatelessWidget {
  final Creature? creature;
  final String label;
  final VoidCallback onTap;

  const _ParentSlot({this.creature, required this.label, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Container(
        width: 140,
        height: 180,
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: Colors.black12, width: 2),
        ),
        child: creature == null
          ? Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Icon(Icons.add_circle_outline, size: 40, color: Colors.grey),
                const SizedBox(height: 8),
                Text(label, style: const TextStyle(color: Colors.grey)),
              ],
            )
          : Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                CreatureAvatar(creature: creature!, size: 100),
                const SizedBox(height: 8),
                Text(creature!.name, style: const TextStyle(fontWeight: FontWeight.bold)),
              ],
            ),
      ),
    );
  }
}
