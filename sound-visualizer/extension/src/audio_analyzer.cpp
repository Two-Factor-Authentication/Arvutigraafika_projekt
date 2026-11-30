#include "audio_analyzer.h"
#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/classes/engine.hpp>
#include <godot_cpp/classes/audio_server.hpp>

#include <cmath>
#include <algorithm>

static float stereo_to_mono(Vector2 s)
{
    return (s.x + s.y) / 2;
}

static float calculate_peak(const PackedVector2Array &frames)
{
    float frame_max = 0;

    for (int i = 0; i < frames.size(); i++)
    {
        Vector2 frame = frames[i].abs();
        if (frame.x > frame_max)
        {
            frame_max = frame.x;
        }
        if (frame.y > frame_max)
        {
            frame_max = frame.y;
        }
    }

    return frame_max;
}

static float calculate_loudness(const std::vector<float> &window)
{
    float sum = 0;
    for (float i : window)
    {
        sum += std::fabs(i);
    }

    return sum / (float)window.size();
}

AudioAnalyzer::AudioAnalyzer()
{
    window.resize(window_size);
}

void AudioAnalyzer::set_window_size(int size)
{
    bool in_range = size >= 512 && size <= 8192;
    bool power_of_two = size > 0 && (size & (size - 1)) == 0;

    ERR_FAIL_COND_MSG(!in_range || !power_of_two,
                      "window_size must be a power of two between 512 and 8192.");

    window_size = size;
    window.assign(window_size, 0.f);
}

void AudioAnalyzer::_bind_methods()
{
    ClassDB::bind_method(D_METHOD("get_loudness"), &AudioAnalyzer::get_loudness);
    ClassDB::bind_method(D_METHOD("get_peak"), &AudioAnalyzer::get_peak);
    ClassDB::bind_method(D_METHOD("set_window_size", "size"), &AudioAnalyzer::set_window_size);
    ClassDB::bind_method(D_METHOD("get_window_size"), &AudioAnalyzer::get_window_size);
    ADD_PROPERTY(
        PropertyInfo(Variant::INT, "window_size", PROPERTY_HINT_ENUM, "512:512,1024:1024,2048:2048,4096:4096,8192:8192"),
        "set_window_size", "get_window_size");
}

void AudioAnalyzer::_process(double delta)
{
    // Skip in the editor
    if (Engine::get_singleton()->is_editor_hint())
    {
        return;
    }

    // Finds audio capture
    if (capture.is_null())
    {
        find_capture();
        if (capture.is_null())
        {
            return;
        }
    }

    // Gets frames
    int waiting = capture->get_frames_available();
    if (waiting == 0)
    {
        return;
    }
    PackedVector2Array frames = capture->get_buffer(waiting);

    // Pushes samples to window
    push_samples(frames);

    // Calculations
    peak = calculate_peak(frames);
    loudness = calculate_loudness(window);
}

void AudioAnalyzer::find_capture()
{
    AudioServer *as = AudioServer::get_singleton();
    int bus = as->get_bus_index(bus_name);
    if (bus < 0)
    {
        return;
    }
    int effect_count = as->get_bus_effect_count(bus);
    for (int i = 0; i < effect_count; i++)
    {
        Ref<AudioEffectCapture> c = as->get_bus_effect(bus, i);
        if (c.is_valid())
        {
            capture = c;
            break;
        }
    }
}

void AudioAnalyzer::push_samples(const PackedVector2Array &frames)
{
    int batch_size = (int)frames.size();

    // Batch fills the whole window
    if (batch_size >= window_size)
    {
        int skipped = batch_size - window_size;
        for (auto i = 0; i < window_size; i++)
        {
            window[i] = stereo_to_mono(frames[skipped + i]);
        }
    }

    // Batch fills some of the window
    else if (batch_size < window_size)
    {
        int kept = window_size - batch_size;
        // Shifts old samples back
        for (auto i = 0; i < kept; i++)
        {
            window[i] = window[i + batch_size];
        }
        // Appends new samples
        for (auto j = 0; j < batch_size; j++)
        {
            window[kept + j] = stereo_to_mono(frames[j]);
        }
    }
}