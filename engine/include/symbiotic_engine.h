// Symbiotic engine: the code-generated meadow island and Bubble, drawn with wgpu on Metal.
// Built by engine/build-ios.sh into libsymbiotic_engine.a and called from Swift through the
// bridging header. All functions must be called on the main thread.
#ifndef SYMBIOTIC_ENGINE_H
#define SYMBIOTIC_ENGINE_H
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct SymEngine SymEngine;

// quality: 0 high, 1 medium, 2 low. world_seed picks the island's layout (keep it per creature).
// metal_layer is the CAMetalLayer the engine draws into (a UIView's layer); it must outlive the engine.
// width_px / height_px are the drawable size in pixels. Returns NULL if no GPU device is available.
SymEngine *sym_engine_create(void *metal_layer, uint32_t width_px, uint32_t height_px, uint32_t quality, uint32_t world_seed);
void sym_engine_destroy(SymEngine *engine);
void sym_engine_resize(SymEngine *engine, uint32_t width_px, uint32_t height_px);
// the view size in points (screen positions from sym_engine_play_state use it)
void sym_engine_set_view_size(SymEngine *engine, float width_pt, float height_pt);

// Bubble's colours as hues in degrees (0-360): body top, body bottom, accent.
void sym_engine_set_creature(SymEngine *engine, float hue1, float hue2, float hue3);
// needs, each 0..1 (1 = fully fed / rested / happy). Drives mood: walk pace, eyes, glow.
void sym_engine_set_needs(SymEngine *engine, float hunger, float energy, float happiness);
// local time of day in hours, 0..24 (fractional). Drives sun, sky, stars and fireflies.
void sym_engine_set_clock(SymEngine *engine, float hour_of_day);

// advances the world by dt seconds and draws one frame.
void sym_engine_frame(SymEngine *engine, double dt);

// touch input in view points, origin top left, with the view size in points.
// phase: 0 began, 1 moved, 2 ended, 3 cancelled. id: a stable id per finger.
// One finger: drag on Bubble pets, drag elsewhere orbits the camera, a tap on the ground calls
// Bubble over, a tap on Bubble pokes it. Two fingers: ignored here (use sym_engine_zoom).
void sym_engine_touch(SymEngine *engine, int32_t phase, int64_t id, float x, float y, float view_w, float view_h);
// pinch zoom: factor > 1 zooms in (pass the gesture's incremental scale).
void sym_engine_zoom(SymEngine *engine, float factor);

// care actions: 1 feed (drops a berry Bubble walks to and eats), 2 play (throws a ball),
// 3 rest (Bubble curls up and sleeps), 4 wake.
// mini-games: 5 Berry Rush, 6 Hide and Seek, 7 stop game, 8 celebrate,
// 9 Butterfly Flutter, 10 Pond Fishing.
// tricks: 11 Spin Hop, 12 Sing, 13 Sniff & Dig, 14 Jelly Boing, 15 Happy Zoomies.
#define SYM_ACTION_FEED 1
#define SYM_ACTION_PLAY 2
#define SYM_ACTION_REST 3
#define SYM_ACTION_WAKE 4
#define SYM_ACTION_RUSH 5
#define SYM_ACTION_SEEK 6
#define SYM_ACTION_STOP_GAME 7
#define SYM_ACTION_CELEBRATE 8
#define SYM_ACTION_FLUTTER 9
#define SYM_ACTION_FISH 10
#define SYM_ACTION_TRICK_SPIN 11
#define SYM_ACTION_TRICK_SING 12
#define SYM_ACTION_TRICK_SNIFF 13
#define SYM_ACTION_TRICK_BOING 14
#define SYM_ACTION_TRICK_ZOOM 15
void sym_engine_action(SymEngine *engine, int32_t action);

// events since the last call, as bits; the app turns them into need changes, audio and haptics.
#define SYM_EVENT_ATE         1u       // Bubble finished eating a berry
#define SYM_EVENT_PETTED      2u       // a petting stroke landed
#define SYM_EVENT_PLAYED      4u       // Bubble caught or bumped the ball
#define SYM_EVENT_SLEPT       8u       // Bubble fell asleep
#define SYM_EVENT_WOKE        16u      // Bubble woke up
#define SYM_EVENT_POKED       32u      // Bubble was tapped
#define SYM_EVENT_SPLASH      64u      // Water splashed
#define SYM_EVENT_CAUGHT      128u     // Berry Rush / Flutter: a target caught
#define SYM_EVENT_SOUR        256u     // Berry Rush: a sour berry eaten
#define SYM_EVENT_FOUND       512u     // Hide and Seek: Bubble was found
#define SYM_EVENT_GAME_OVER   1024u    // a mini-game ran its course; read SymPlayState
#define SYM_EVENT_GOLD        2048u    // Catch was golden / rare
#define SYM_EVENT_MISSED      4096u    // Berry Rush: a good berry spoiled on the ground
#define SYM_EVENT_GIGGLE      8192u    // Bubble giggled (Hide and Seek hint or joyful zoomies)
#define SYM_EVENT_FORAGED     16384u   // Bubble foraged an island item or dug up a treasure
#define SYM_EVENT_CRITTER     32768u   // Bubble caught/befriended a butterfly or firefly
#define SYM_EVENT_FISH_BITE   65536u   // Pond Fishing: big bite on the bobber (tap now!)
#define SYM_EVENT_FISH_CAUGHT 131072u  // Pond Fishing: reeled in a catch
#define SYM_EVENT_FISH_MISS   262144u  // Pond Fishing: tapped too early or missed the bite
#define SYM_EVENT_TRICK       524288u  // Bubble performed a trick
#define SYM_EVENT_HOP         1048576u // Bubble hopped
#define SYM_EVENT_BALL_THROW  2097152u // Player tossed the ball interactively
#define SYM_EVENT_DIG         4194304u // Bubble started digging a treasure mound
#define SYM_EVENT_FISH_NIBBLE 8388608u // Pond Fishing: gentle nibble cue on the bobber
uint32_t sym_engine_take_events(SymEngine *engine);
// 1 while Bubble sleeps.
int32_t sym_engine_is_sleeping(SymEngine *engine);
// smoothed frames per second actually drawn (for the debug readout).
float sym_engine_fps(SymEngine *engine);

// what Bubble wears on his head: 0 none, 1 sprout, 2 daisy, 3 bow, 4 party hat, 5 crown,
// 6 wizard hat, 7 angel halo, 8 toadstool beret.
void sym_engine_set_accessory(SymEngine *engine, int32_t accessory);
// body pattern (0 plain, 1 spots, 2 stripes, 3 clouds, 4 hearts) and growth stage (0..3).
void sym_engine_set_appearance(SymEngine *engine, int32_t pattern, int32_t stage);
// stat multipliers from training (each ~1.0..1.5).
void sym_engine_set_stats(SymEngine *engine, float speed_mult, float bounce_mult, float charm_mult);
// built island landmarks bitmask:
// bit 0 campfire, bit 1 lanterns, bit 2 dock, bit 3 flower arch, bit 4 nest canopy, bit 5 wind chimes.
void sym_engine_set_decor(SymEngine *engine, uint32_t decor_mask);

// the mini-game being played. game: 0 none, 1 Berry Rush, 2 Hide and Seek, 3 Butterfly Flutter, 4 Pond Fishing.
// After SYM_EVENT_GAME_OVER, game is 0 and score, best_combo and caught hold the finished game's results.
typedef struct SymPlayState {
    int32_t game;
    int32_t score;
    int32_t combo;
    int32_t best_combo;
    int32_t caught;
    int32_t round;
    int32_t rounds;
    int32_t phase;
    int32_t last_gain;
    float time_left;
    float bubble_x;
    float bubble_y;
    int32_t bubble_visible;
    int32_t last_item;
    int32_t rally;
    float hint_proximity;
} SymPlayState;
void sym_engine_play_state(SymEngine *engine, SymPlayState *out);

#ifdef __cplusplus
}
#endif
#endif
