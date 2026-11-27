#include "audio_analyzer.h"
#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/classes/engine.hpp>
#include <godot_cpp/classes/audio_server.hpp>

#include <cmath>

void AudioAnalyzer::_bind_methods() {
    ClassDB::bind_method(D_METHOD("get_peak"), &AudioAnalyzer::get_peak);
}

void AudioAnalyzer::_process(double delta) {
    if (Engine::get_singleton()->is_editor_hint()) { return; }
    if (capture.is_null()) 
    { 
        find_capture();
        if (capture.is_null()) { return; }
    }
    float frame_max = 0;
    int waiting = capture->get_frames_available();
    if (waiting == 0) { return; }
    PackedVector2Array frames = capture->get_buffer(waiting);
    for (int i = 0; i < frames.size(); i++) 
    {
        Vector2 frame = frames[i].abs();
        if (frame.x > frame_max) { frame_max = frame.x; }
        if (frame.y > frame_max) { frame_max = frame.y; }
    }
    peak = frame_max;
}

void AudioAnalyzer::find_capture() 
{
    AudioServer *as = AudioServer::get_singleton();
    int bus = as->get_bus_index(bus_name);
    if (bus < 0) { return; }
    int effect_count = as->get_bus_effect_count(bus);
    for (int i = 0; i < effect_count; i++) {
        Ref<AudioEffectCapture> c = as->get_bus_effect(bus, i);
        if (c.is_valid()) {
            capture = c;
            break;
        }
    }
}