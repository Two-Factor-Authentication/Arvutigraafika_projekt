#include "fft.hpp"
#include <cmath>

static constexpr float PI = 3.14159265358979f;

static bool is_power_of_two(int n)
{
    return n > 0 && (n & (n - 1)) == 0;
}

static inline std::complex<float> complex_multiply(
    const std::complex<float> &a, const std::complex<float> &b)
{
    const float c_real = a.real() * b.real() - a.imag() * b.imag();
    const float c_imag = a.real() * b.imag() + a.imag() * b.real();

    std::complex<float> c(c_real, c_imag);
    return c;
}

// Precomputed rotations for the FFT
void Fft::build_twiddles()
{
    twiddles.resize(size / 2);
    for (size_t k = 0; k < twiddles.size(); k++)
    {
        // Rotation that lines up the second half with the first
        float angle = (-2 * PI * (float)k) / (float)size;
        std::complex<float> twiddle = std::polar(1.f, angle);
        twiddles[k] = twiddle;
    }
}

// Precomputated indices for bit reversal
void Fft::build_bit_reverse()
{
    bit_reverse.resize(size);

    size_t j = 0;

    // Precomputes the reversed index of each sample
    for (size_t i = 0; i < bit_reverse.size(); i++)
    {
        bit_reverse[i] = j;

        // Adds 1 to j, counting backwards from the top bit
        size_t bit = size >> 1;
        while ((j & bit) != 0)
        {
            j ^= bit;   // Flips 1 to 0
            bit >>= 1;  // Moves to next bit right
        }
        j |= bit;       // Flips 0 to 1
    }
}

void Fft::resize(int new_size)
{
    if (new_size == size || !is_power_of_two(new_size))
    { return; }
    size = new_size;
    build_twiddles();
    build_bit_reverse();
    fft_buf.resize(size);
}

void Fft::transform()
{
    if (size == 0)
    { return; }

    const size_t batch_size = fft_buf.size();

    // Butterfly operation
    // Each stage merges neighboring finished groups into groups twice as big
    // Grows group size from 2 up to the full buffer size
    for (size_t len = 2; len <= batch_size; len *= 2)
    {
        // Size of each already finished half
        size_t half = len / 2;
        // Rotation for this step
        size_t stride = batch_size / len;

        // Goes through every group of this stage
        for (size_t i = 0; i < batch_size; i += len)
        {
            // Pairs element k of the first half with element k of the second half
            for (size_t k = 0; k < half; k++)
            {
                std::complex<float> twiddle = twiddles[k * stride];

                // Reads both inputs
                std::complex<float> u = fft_buf[i + k];
                std::complex<float> v = complex_multiply(fft_buf[i + k + half], twiddle);

                // Sum goes in first half
                fft_buf[i + k] = u + v;
                // Difference in second
                fft_buf[i + k + half] = u - v;

            }
        }
    }
}

const std::vector<std::complex<float>> &Fft::get_buffer() const
{
    return fft_buf;
}