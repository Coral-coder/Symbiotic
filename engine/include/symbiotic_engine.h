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
// Bubble over, a tap on Bubble pokes it. Two fingers: ignored here (use sym_engine_zoom and sym_engine_pan).
void sym_engine_touch(SymEngine *engine, int32_t phase, int64_t id, float x, float y, float view_w, float view_h);
// pinch zoom: factor > 1 zooms in (pass the gesture's incremental scale).
void sym_engine_zoom(SymEngine *engine, float factor);
// his home: on = 1 for the little cave, 0 for the nest.
void sym_engine_set_cave(SymEngine *engine, int32_t on);
// two-finger drag: free-roam the camera across the island; dx, dy are the drag's incremental movement in view points.
void sym_engine_pan(SymEngine *engine, float dx, float dy);
// Clear view: 1 hides trees, bushes and rocks between the camera and Bubble while zoomed in (default on), 0 shows them.
void sym_engine_set_clear_view(SymEngine *engine, int32_t on);

// care actions: 1 feed (drops a berry Bubble walks to and eats), 2 play (throws a ball),
// 3 rest (Bubble curls up and sleeps), 4 wake.
// mini-games: 5 starts Berry Rush, 6 starts Hide and Seek, 7 stops the game being played (no score),
// 8 makes Bubble celebrate (hops, sparkles and hearts; use it for a level up).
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

// events since the last call, as bits; the app turns them into need changes and haptics.
#define SYM_EVENT_ATE      1u   // Bubble finished eating a berry
#define SYM_EVENT_PETTED   2u   // a petting stroke landed
#define SYM_EVENT_PLAYED   4u   // Bubble caught or bumped the ball
#define SYM_EVENT_SLEPT    8u   // Bubble fell asleep
#define SYM_EVENT_WOKE     16u  // Bubble woke up
#define SYM_EVENT_POKED    32u  // Bubble was tapped
#define SYM_EVENT_SPLASH   64u  // Bubble walked into the pond
#define SYM_EVENT_CAUGHT   128u  // Berry Rush / Flutter: a good catch
#define SYM_EVENT_SOUR     256u  // Berry Rush: a sour berry eaten
#define SYM_EVENT_FOUND    512u  // Hide and Seek: Bubble was found
#define SYM_EVENT_GAME_OVER 1024u // a mini-game ran its course; read the final score with sym_engine_play_state
#define SYM_EVENT_GOLD     2048u // a golden/rare/perfect catch
#define SYM_EVENT_MISSED   4096u // Berry Rush: a good berry spoiled on the ground
#define SYM_EVENT_PAL_PETTED  8192u   // a pal was tapped (sym_engine_take_pal_slot says which)
#define SYM_EVENT_CUDDLED     16384u  // a cuddle with a pal finished (time for an egg)
#define SYM_EVENT_HATCHED     32768u  // an egg became a baby
#define SYM_EVENT_PAL_ARRIVED 65536u  // a visitor reached Bubble
#define SYM_EVENT_PAL_LEFT    131072u // a visitor walked off; its slot is empty again
#define SYM_EVENT_GIGGLE      262144u   // Hide and Seek: Bubble giggled (hint_proximity says how close)
#define SYM_EVENT_TRICK       524288u   // Bubble performed a trick
#define SYM_EVENT_FORAGE      1048576u  // Bubble collected an island forageable (last_item = id)
#define SYM_EVENT_DIG         2097152u  // Bubble dug up a buried treasure (last_item = id)
#define SYM_EVENT_BUTTERFLY   4194304u  // Caught/tapped a butterfly or firefly (last_item = id)
#define SYM_EVENT_FISH_BITE   8388608u  // Pond Fishing: a fish bit the bobber
#define SYM_EVENT_FISH_CAUGHT 16777216u // Pond Fishing: reeled in a fish (last_item = id)
#define SYM_EVENT_FISH_MISS   33554432u // Pond Fishing: missed or tapped too early
#define SYM_EVENT_FISH_CAST   67108864u // Pond Fishing: cast bobber into the pond
#define SYM_EVENT_RALLY       134217728u // Ball Fetch: Bubble bumped the ball (rally = streak)
#define SYM_EVENT_FISH_NIBBLE 268435456u // Pond Fishing: tiny nibble ripple
uint32_t sym_engine_take_events(SymEngine *engine);
// 1 while Bubble sleeps.
int32_t sym_engine_is_sleeping(SymEngine *engine);
// smoothed frames per second actually drawn (for the debug readout).
float sym_engine_fps(SymEngine *engine);

// what Bubble wears on his head: 0 nothing, 1 sprout, 2 daisy, 3 bow, 4 party hat, 5 crown, 6 wizard, 7 halo, 8 mushroom.
void sym_engine_set_accessory(SymEngine *engine, int32_t accessory);
// trainable stat multipliers (speed, bounce, charm).
void sym_engine_set_stats(SymEngine *engine, float speed_mult, float bounce_mult, float charm_mult);
// bitmask of built island landmarks (1 campfire, 2 lanterns, 4 dock, 8 arch, 16 canopy, 32 chimes).
void sym_engine_set_decor(SymEngine *engine, uint32_t decor_mask);

// how grown Bubble is and what care has given him. size: 1 is the size of earlier builds (0.5..1.3).
// plump, ears, tuft, antenna, tail: 0..1. pattern: 0 none, 1 spots, 2 stripes, 3 clouds, 4 hearts; pattern_amount 0..1.
void sym_engine_set_growth(SymEngine *engine, float size, float plump, float ears, float tuft, float antenna, float tail,
                           int32_t pattern, float pattern_amount);

// other blobs on the island, in slots 0..3. kind: 0 empty, 1 partner, 2 baby, 3 visitor (walks in from a few steps
// away), 4 egg (sits beside the nest), 5 family (a grown child). Hues in degrees; the rest as sym_engine_set_growth.
// Calling again with the same kind only updates looks; turning an egg into a baby hatches it.
void sym_engine_set_pal(SymEngine *engine, int32_t slot, int32_t kind, float h1, float h2, float h3, float size, float plump,
                        float ears, float tuft, float antenna, float tail, int32_t pattern, float pattern_amount);
// how close an egg is to hatching, 0..1 (it rocks more as it nears 1).
void sym_engine_set_pal_hatch(SymEngine *engine, int32_t slot, float progress);
// action: 1 cuddle with Bubble (ends with SYM_EVENT_CUDDLED), 2 leave (a visitor walks off), 3 say hello.
void sym_engine_pal_action(SymEngine *engine, int32_t slot, int32_t action);
// the slot behind the last pal event, then -1.
int32_t sym_engine_take_pal_slot(SymEngine *engine);
// the kind in a slot now (0 when empty).
int32_t sym_engine_pal_kind(SymEngine *engine, int32_t slot);

// the mini-game being played. game: 0 none, 1 Berry Rush, 2 Hide and Seek, 3 Butterfly Flutter, 4 Pond Fishing.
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
