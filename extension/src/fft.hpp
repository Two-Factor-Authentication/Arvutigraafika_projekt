#pragma once
#include <vector>
#include <complex>
#include <cstdint>

class Fft {
private:
    int size = 0;

    std::vector<std::complex<float>> twiddles;
    std::vector<uint32_t> bit_reverse;
    std::vector<std::complex<float>> fft_buf;

    void build_twiddles();
    void build_bit_reverse();

public:
    void resize(int new_size);
    
    void set_sample(int index, float sample)
    {
    const size_t reversed_index = bit_reverse[index];
    fft_buf[reversed_index] = sample;
    }

    void transform();

    const std::vector<std::complex<float>> &get_buffer() const;
};