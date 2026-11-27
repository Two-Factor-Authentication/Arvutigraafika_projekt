#pragma once
#include <godot_cpp/classes/node.hpp>
#include <godot_cpp/classes/audio_effect_capture.hpp>

using namespace godot;

class AudioAnalyzer : public Node {
    GDCLASS(AudioAnalyzer, Node)

private:
    String bus_name = "Music";
    Ref<AudioEffectCapture> capture;
    float peak = 0.f;

    void find_capture();

protected:
    static void _bind_methods();

public:
    void _process(double delta) override;

    void set_bus_name(const String &n) { bus_name = n; capture.unref(); }
    String get_bus_name() const { return bus_name; }
    float get_peak() const { return peak; }
};