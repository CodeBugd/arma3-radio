/* Hand-made config for building RNNoise 0.2 with MSVC (no autotools). Plain C, no CPU dispatch. */
#define OPUS_BUILD 1
#ifndef restrict
#define restrict __restrict
#endif
