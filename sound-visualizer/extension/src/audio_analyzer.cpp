#include "audio_analyzer.h"
#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/classes/engine.hpp>
#include <godot_cpp/classes/audio_server.hpp>
#include <godot_cpp/core/property_info.hpp>

#include <cmath>
#include <algorithm>

static constexpr float MIN_LEVEL = 1e-6;
static constexpr float PI = 3.14159265358979f;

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

static float calculate_loudness(const std::vector<float> &window, float db_floor)
{
    float sum = 0;
    for (float i : window)
    {
        sum += i * i;
    }

    float level_rms = std::sqrt(sum / (float)window.size());

    float level_dB = 20 * std::log10(std::max(level_rms, MIN_LEVEL));

    float level_normalized = std::clamp((level_dB - db_floor) / -db_floor, 0.f, 1.f);

    return level_normalized;
}

AudioAnalyzer::AudioAnalyzer()
{
    window.resize(window_size);
    build_hann();
}

void AudioAnalyzer::set_db_floor(float value)
{
    ERR_FAIL_COND_MSG(value < -100.f || value > -10.f,
                      "db_floor must be between -100 and -10 dB.");
    db_floor = value;
}

void AudioAnalyzer::set_bus_name(const String &n)
{
    // Ignores redundant bus changes
    if (bus_name == n)
    {
        return;
    }

    // Clears cached capture and stale audio values
    bus_name = n;
    capture.unref();
    peak = 0.f;
    loudness = 0.f;
    std::fill(window.begin(), window.end(), 0.f);
}

void AudioAnalyzer::set_window_size(int size)
{
    bool in_range = size >= 512 && size <= 8192;
    bool power_of_two = size > 0 && (size & (size - 1)) == 0;

    ERR_FAIL_COND_MSG(!in_range || !power_of_two,
                      "window_size must be a power of two between 512 and 8192.");

    window_size = size;
    build_hann();
    window.assign(window_size, 0.f);
}

void AudioAnalyzer::_bind_methods()
{
    ClassDB::bind_method(D_METHOD("get_loudness"), &AudioAnalyzer::get_loudness);
    ClassDB::bind_method(D_METHOD("get_peak"), &AudioAnalyzer::get_peak);

    ClassDB::bind_method(D_METHOD("set_bus_name", "name"), &AudioAnalyzer::set_bus_name);
    ClassDB::bind_method(D_METHOD("get_bus_name"), &AudioAnalyzer::get_bus_name);
    ADD_PROPERTY(
        PropertyInfo(Variant::STRING, "bus_name"),
        "set_bus_name", "get_bus_name");
    ClassDB::bind_method(D_METHOD("set_window_size", "size"), &AudioAnalyzer::set_window_size);
    ClassDB::bind_method(D_METHOD("get_window_size"), &AudioAnalyzer::get_window_size);
    ADD_PROPERTY(
        PropertyInfo(Variant::INT, "window_size", PROPERTY_HINT_ENUM, "512:512,1024:1024,2048:2048,4096:4096,8192:8192"),
        "set_window_size", "get_window_size");

    ClassDB::bind_method(D_METHOD("set_db_floor", "db"), &AudioAnalyzer::set_db_floor);
    ClassDB::bind_method(D_METHOD("get_db_floor"), &AudioAnalyzer::get_db_floor);
    ADD_PROPERTY(
        PropertyInfo(Variant::FLOAT, "db_floor", PROPERTY_HINT_RANGE, "-100,-10,1,suffix:dB"),
        "set_db_floor", "get_db_floor");
}

void AudioAnalyzer::_ready()
{
    // Refreshes Inspector bus dropdown when buses change in editor
    if (Engine::get_singleton()->is_editor_hint())
    {
        AudioServer *as = AudioServer::get_singleton();
        if (as != nullptr)
        {
            // Avoids duplicate connections if _ready runs again
            Callable cb(this, "notify_property_list_changed");
            if (!as->is_connected("bus_layout_changed", cb))
            {
                as->connect("bus_layout_changed", cb);
            }
        }
    }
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
    loudness = calculate_loudness(window, db_floor);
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

void AudioAnalyzer::build_hann()
{
    hann_coefficients.resize(window_size);

    for (int i = 0; i < window_size; i++)
    {
        hann_coefficients[i] = 0.5f * (1 - std::cos(2 * PI * (float)i / (window_size - 1)));
    }
}

void AudioAnalyzer::_validate_property(PropertyInfo &p_property) const
{
    if (p_property.name == StringName("bus_name"))
    {
        // Checks AudioServer instance
        AudioServer *as = AudioServer::get_singleton();
        if (as == nullptr)
        {
            return;
        }

        // Creates bus list
        String options;
        int bus_count = as->get_bus_count();
        for (int i = 0; i < bus_count; i++)
        {
            if (i > 0)
            {
                options += ",";
            }
            options += as->get_bus_name(i);
        }

        // Applies bus list as enum hint
        p_property.hint = PROPERTY_HINT_ENUM;
        p_property.hint_string = options;
    }
}
