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
#define SYM_ACTION_FEED 1
#define SYM_ACTION_PLAY 2
#define SYM_ACTION_REST 3
#define SYM_ACTION_WAKE 4
void sym_engine_action(SymEngine *engine, int32_t action);

// events since the last call, as bits; the app turns them into need changes and haptics.
#define SYM_EVENT_ATE      1u   // Bubble finished eating a berry
#define SYM_EVENT_PETTED   2u   // a petting stroke landed
#define SYM_EVENT_PLAYED   4u   // Bubble caught or bumped the ball
#define SYM_EVENT_SLEPT    8u   // Bubble fell asleep
#define SYM_EVENT_WOKE     16u  // Bubble woke up
#define SYM_EVENT_POKED    32u  // Bubble was tapped
#define SYM_EVENT_SPLASH   64u  // Bubble walked into the pond
uint32_t sym_engine_take_events(SymEngine *engine);
// 1 while Bubble sleeps.
int32_t sym_engine_is_sleeping(SymEngine *engine);
// smoothed frames per second actually drawn (for the debug readout).
float sym_engine_fps(SymEngine *engine);

#ifdef __cplusplus
}
#endif
#endif
