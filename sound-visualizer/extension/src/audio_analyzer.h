#pragma once
#include <godot_cpp/classes/node.hpp>
#include <godot_cpp/classes/audio_effect_capture.hpp>
#include <vector>

using namespace godot;

class AudioAnalyzer : public Node {
    GDCLASS(AudioAnalyzer, Node)

private:
    String bus_name = "Music";
    Ref<AudioEffectCapture> capture;

    float peak = 0.f;
    float loudness = 0.f;

    float db_floor = -60.f;
    int window_size = 2048;
    std::vector<float> window;
    std::vector<float> hann_coefficients;

    void find_capture();
    void push_samples(const PackedVector2Array &frames);
    void build_hann();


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

    void set_db_floor(float value);
    float get_db_floor() const { return db_floor; }

    void set_window_size(int size);
    int get_window_size() const { return window_size; }
};