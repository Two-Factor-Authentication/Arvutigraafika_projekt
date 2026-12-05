#include "audio_analyzer.h"
#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/classes/engine.hpp>
#include <godot_cpp/classes/audio_server.hpp>
#include <godot_cpp/core/property_info.hpp>

#include <cmath>
#include <algorithm>
#include <complex>
#include <vector>
#include <utility>

// Smallest audio level used before log10 to avoid -inf
static constexpr float MIN_LEVEL = 1e-6f;
static constexpr float MIN_POWER = MIN_LEVEL * MIN_LEVEL;
static constexpr float PI = 3.14159265358979f;

// Band edges in Hz
static constexpr float BASS_LOW_HZ = 20.f;
static constexpr float BASS_HIGH_HZ = 250.f;
static constexpr float MID_LOW_HZ = BASS_HIGH_HZ;
static constexpr float MID_HIGH_HZ = 4000.f;
static constexpr float TREBLE_LOW_HZ = MID_HIGH_HZ;
static constexpr float TREBLE_HIGH_HZ = 16000.f;

// FFT, buffer must be power of two
static void fft(std::vector<std::complex<float>> &buf)
{
    // Checks if buffer size is valid
    size_t batch_size = buf.size();
    bool power_of_two = batch_size > 0 && (batch_size & (batch_size - 1)) == 0;
    if (batch_size == 0 || !power_of_two)
    {
        // Leaves the buffer unchanged
        return;
    }

    // Bit-Reversal Permutation
    size_t j = 0;
    // Reorders samples so the pieces merged in each stage sit next to each other
    for (size_t i = 0; i < batch_size; i++)
    {
        // Swaps once per pair
        if (i < j) {
            std::swap(buf[i], buf[j]);
        }

        // Adds 1 to j, counting backwards from the top bit
        size_t bit = batch_size >> 1;
        while ((j & bit) != 0)
        {
            j ^= bit;   // Flips 1 to 0
            bit >>= 1;  // Moves to next bit right
        }
        j |= bit;   // Flips 0 to 1
    }

    // Butterfly operation
    // Each stage merges neighboring finished groups into groups twice as big
    // Grows group size from 2 up to the full buffer size
    for (size_t len = 2; len <= batch_size; len *= 2)
    {
        // Size of each already finished half
        size_t half = len / 2;

        // Goes through every group of this stage
        for (size_t i = 0; i < batch_size; i += len)
        {
            // Pairs element k of the first half with element k of the second half
            for (size_t k = 0; k < half; k++)
            {
                // Rotation that lines up the second half with the first
                float angle = (-2 * PI * (float)k) / (float)len;
                std::complex<float> twiddle = std::polar(1.f, angle);

                // Reads both inputs
                std::complex<float> u = buf[i + k];
                std::complex<float> v = buf[i + k + half] * twiddle;

                // Sum goes in first half
                buf[i + k] = u + v;
                // Difference in second
                buf[i + k + half] = u - v;

            }
        }
    }
}

// Averages left and right
static float stereo_to_mono(Vector2 s)
{
    return (s.x + s.y) / 2;
}

// dB -> 0...1
static float normalize_db(float db, float db_floor)
{
    return std::clamp((db - db_floor) / -db_floor, 0.f, 1.f);
}

// Loudest single sample in the batch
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

// Overall level of the window 0...1
static float calculate_loudness(const std::vector<float> &window, float db_floor)
{
    float sum = 0;
    for (float sample : window)
    {
        sum += sample * sample;
    }

    float level_rms = std::sqrt(sum / (float)window.size());

    float level_dB = 20 * std::log10(std::max(level_rms, MIN_LEVEL));

    float level_normalized = normalize_db(level_dB, db_floor);

    return level_normalized;
}

// Sums power over bins [first_bin, last_bin)
static float sum_of_bins(const std::vector<float> &magnitudes, int first_bin, int last_bin)
{
    float sum = 0;
    int end = std::min(last_bin, (int)magnitudes.size());
    for (int k = first_bin; k < end; k++)
    {
        sum += magnitudes[k] * magnitudes[k];
    }
    return sum;
}

// Average frequency weighted by each bin's strength
static float spectral_centroid(const std::vector<float> &magnitudes, float bin_hz)
{
    float total_magnitude = 0.f;
    float weighted_freq_sum = 0.f;
    for (size_t k = 1; k < magnitudes.size(); k++)
    {
        float bin_freq = k * bin_hz;
        total_magnitude += magnitudes[k];
        weighted_freq_sum += bin_freq * magnitudes[k];
    }
    if ( total_magnitude <= MIN_LEVEL ) { return 0;}
    return weighted_freq_sum / total_magnitude;
}

// Converts a frequency to its nearest bin
int AudioAnalyzer::hz_to_bin(float freq) const
{
    if (sample_rate <= 0) { return 1;}
    float bin_width = get_bin_hz();
    int max_bin = window_size / 2 - 1;
    int bin = std::lround(freq / bin_width);
    return std::clamp(bin, 1, max_bin);
}

AudioAnalyzer::AudioAnalyzer()
{
    resize_buffers();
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
    reset_state();
}

void AudioAnalyzer::set_db_floor(float value)
{
    ERR_FAIL_COND_MSG(value < -100.f || value > -10.f,
                      "db_floor must be between -100 and -10 dB.");
    db_floor = value;
}

void AudioAnalyzer::set_window_size(int size)
{
    bool in_range = size >= 512 && size <= 8192;
    bool power_of_two = size > 0 && (size & (size - 1)) == 0;

    ERR_FAIL_COND_MSG(!in_range || !power_of_two,
                      "window_size must be a power of two between 512 and 8192.");

    window_size = size;
    resize_buffers();
}

void AudioAnalyzer::_bind_methods()
{
    // Properties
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
    
    // Levels
    ClassDB::bind_method(D_METHOD("get_loudness"), &AudioAnalyzer::get_loudness);
    ClassDB::bind_method(D_METHOD("get_peak"), &AudioAnalyzer::get_peak);

    // Spectrum
    ClassDB::bind_method(D_METHOD("get_magnitudes"), &AudioAnalyzer::get_magnitudes);
    ClassDB::bind_method(D_METHOD("get_bin_hz"), &AudioAnalyzer::get_bin_hz);
    ClassDB::bind_method(D_METHOD("get_centroid"), &AudioAnalyzer::get_centroid);

    // Bands
    ClassDB::bind_method(D_METHOD("get_bass"), &AudioAnalyzer::get_bass);
    ClassDB::bind_method(D_METHOD("get_mid"), &AudioAnalyzer::get_mid);
    ClassDB::bind_method(D_METHOD("get_treble"), &AudioAnalyzer::get_treble);
}

void AudioAnalyzer::_ready()
{
    // Stops if the audio server isn't available
    AudioServer *as = AudioServer::get_singleton();
    if (as == nullptr)
    { return; }

    // Refreshes Inspector bus dropdown when buses change in editor
    if (Engine::get_singleton()->is_editor_hint())
    {
            // Avoids duplicate connections if _ready runs again
            Callable cb(this, "notify_property_list_changed");
            if (!as->is_connected("bus_layout_changed", cb))
            {
                as->connect("bus_layout_changed", cb);
            }
    }
    sample_rate = as->get_mix_rate();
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

    // Updates spectrum from new window
    compute_spectrum();

    // Spectral calculations
    centroid = spectral_centroid(magnitudes, get_bin_hz());

    // Band levels
    bass = band_level(BASS_LOW_HZ, BASS_HIGH_HZ);
    mid = band_level(MID_LOW_HZ, MID_HIGH_HZ);
    treble = band_level(TREBLE_LOW_HZ, TREBLE_HIGH_HZ);

    // Levels
    peak = calculate_peak(frames);
    loudness = calculate_loudness(window, db_floor);
}

// Looks for AudioEffectCapture on the bus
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

// Slides newest samples into the window
void AudioAnalyzer::push_samples(const PackedVector2Array &frames)
{
    int batch_size = (int)frames.size();

    // Batch fills the whole window
    if (batch_size >= window_size)
    {
        // Keeps only the newest samples
        int skipped = batch_size - window_size;
        for (int i = 0; i < window_size; i++)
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

// Hann window, smooths samples to 0 at both edges
void AudioAnalyzer::build_hann()
{
    hann_coefficients.resize(window_size);
    float sum = 0.f;

    for (int i = 0; i < window_size; i++)
    {
        hann_coefficients[i] = 0.5f * (1 - std::cos(2 * PI * (float)i / (window_size - 1)));
        sum += hann_coefficients[i];
    }

    // Hann shrinks the signal, this brings magnitudes back
    if (sum > 0) 
    {
        spectrum_scale = 2 / sum;
    }
}

// Resizes everything that depends on window_size
void AudioAnalyzer::resize_buffers()
{
    build_hann();
    fft_buf.resize(window_size);
    magnitudes.resize(window_size / 2);
    window.assign(window_size, 0.f); // Window restarts as silence

    reset_state();
}

// Clears cache and results
void AudioAnalyzer::reset_state()
{
    peak = 0.f;
    loudness = 0.f;
    bass = 0.f;
    mid = 0.f;
    treble = 0.f;

    centroid = 0.f;
    std::fill(magnitudes.begin(), magnitudes.end(), 0.f);
    std::fill(window.begin(), window.end(), 0.f);
}

void AudioAnalyzer::compute_spectrum()
{
    // Applies Hann window
    for (int i = 0; i < window_size; i++)
    {
        fft_buf[i] = window[i] * hann_coefficients[i];
    }
    // Turns samples into frequency bins
    fft(fft_buf);
    // Keeps first half only (mirror of second half)
    for (int k = 0; k < window_size / 2; k++)
    {
        // Bin k is at k * sample_rate / window_size Hz
        magnitudes[k] = std::abs(fft_buf[k]) * spectrum_scale;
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

// Copies into Godot array (Godot doesnt support c++ type vectors)
PackedFloat32Array AudioAnalyzer::get_magnitudes() const
{
    PackedFloat32Array PF32A_magnitudes;
    PF32A_magnitudes.resize(magnitudes.size());
    for (size_t i = 0; i < magnitudes.size(); i++)
    {
        PF32A_magnitudes[i] = magnitudes[i];
    }
    return PF32A_magnitudes;
}

// Level of one frequency band 0...1
float AudioAnalyzer::band_level(float low_freq, float high_freq) const
{
    int low_bin = hz_to_bin(low_freq);
    int high_bin = hz_to_bin(high_freq);
    float sum = sum_of_bins(magnitudes, low_bin, high_bin);
    float level_db = 10 * std::log10(std::max(sum, MIN_POWER));
    float normalized_db = normalize_db(level_db, db_floor);
    return normalized_db;
}
