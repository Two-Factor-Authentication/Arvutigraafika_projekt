#pragma once
#include <godot_cpp/classes/node.hpp>
#include <godot_cpp/classes/audio_effect_capture.hpp>
#include <vector>
#include <complex>

using namespace godot;

class AudioAnalyzer : public Node {
    GDCLASS(AudioAnalyzer, Node)

private:
    // Audio source
    String bus_name = "Music";
    Ref<AudioEffectCapture> capture;

    // Latest results, all 0...1
    float peak = 0.f; // except for this mf, if the music clips this exceeds 1.0f
    float loudness = 0.f;
    float bass = 0.f;
    float mid = 0.f;
    float treble = 0.f;

    float centroid = 0.f;   // Hz

    // Settings
    float db_floor = -60.f; // Level in dB that counts as silence
    int window_size = 2048; // Samples per FFT, always a power of two

    // Analysis state
    std::vector<float> window;                  // Newest window_size mono samples, oldest first
    std::vector<float> hann_coefficients;       // Weights that fade the window edges to 0
    std::vector<std::complex<float>> fft_buf;   // Complex buffer for the FFT
    std::vector<float> magnitudes;              // Strength of each frequency bin (first half)
    float sample_rate = 0.f;                    // Hz
    float spectrum_scale = 1.f;                 // Counteracts window_size and hann smoothing for accurate magnitude

    void find_capture();
    void push_samples(const PackedVector2Array &frames);
    void build_hann();
    void resize_buffers();
    void compute_spectrum();
    void reset_state();

    int hz_to_bin(float) const;
    float band_level(float, float) const;

protected:
    static void _bind_methods();
    void _validate_property(PropertyInfo &p_property) const;

public:
    void _ready() override;
    void _process(double delta) override;
    AudioAnalyzer();

    void set_bus_name(const String &n);
    String get_bus_name() const { return bus_name; }

    float get_loudness() const { return loudness; }
    float get_peak() const { return peak; }
    float get_bass() const { return bass; }
    float get_mid() const { return mid; }
    float get_treble() const { return treble; }

    float get_centroid() const { return centroid; }

    PackedFloat32Array get_magnitudes() const;
    // Width of one frequency bin in Hz
    float get_bin_hz() const { return sample_rate / window_size; }

    void set_db_floor(float value);
    float get_db_floor() const { return db_floor; }

    void set_window_size(int size);
    int get_window_size() const { return window_size; }
};