cmake_minimum_required(VERSION 3.20)
project(Arma3Radio C CXX)

set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_MSVC_RUNTIME_LIBRARY "MultiThreaded$<$<CONFIG:Debug>:Debug>")  # no VC++ redist needed
add_compile_definitions(NOMINMAX UNICODE _UNICODE)

# Opus (BSD licence, Xiph.org) from source, static, no neural-network extras.
set(OPUS_BUILD_SHARED_LIBRARY OFF CACHE BOOL "" FORCE)
set(OPUS_BUILD_TESTING OFF CACHE BOOL "" FORCE)
set(OPUS_BUILD_PROGRAMS OFF CACHE BOOL "" FORCE)
set(OPUS_DRED OFF CACHE BOOL "" FORCE)
set(OPUS_OSCE OFF CACHE BOOL "" FORCE)
set(OPUS_INSTALL_PKG_CONFIG_MODULE OFF CACHE BOOL "" FORCE)
set(OPUS_INSTALL_CMAKE_CONFIG_MODULE OFF CACHE BOOL "" FORCE)
set(OPUS_STATIC_RUNTIME ON CACHE BOOL "" FORCE)
add_subdirectory(third_party/opus EXCLUDE_FROM_ALL)

# RNNoise 0.2 (BSD, Xiph.org): noise removal + "is this speech?" for voice activation. Release tarball
# (it carries the trained model, rnnoise_data.c). Plain C build, hand-made config in third_party/shim.
set(RNN third_party/rnnoise/src)
add_library(rnnoise STATIC ${RNN}/denoise.c ${RNN}/rnn.c ${RNN}/pitch.c ${RNN}/kiss_fft.c ${RNN}/celt_lpc.c
  ${RNN}/nnet.c ${RNN}/nnet_default.c ${RNN}/parse_lpcnet_weights.c ${RNN}/rnnoise_data.c ${RNN}/rnnoise_tables.c)
target_include_directories(rnnoise PUBLIC third_party/rnnoise/include PRIVATE third_party/shim/rnnoise ${RNN})
target_compile_definitions(rnnoise PRIVATE HAVE_CONFIG_H _USE_MATH_DEFINES)
target_compile_options(rnnoise PRIVATE /w)

# SpeexDSP 1.2.1 (BSD, Xiph.org): echo canceller (mdf) and automatic gain (preprocess). Float, smallft FFT.
set(SPX third_party/speexdsp/libspeexdsp)
add_library(speexdsp STATIC ${SPX}/mdf.c ${SPX}/preprocess.c ${SPX}/filterbank.c ${SPX}/fftwrap.c ${SPX}/smallft.c)
target_include_directories(speexdsp PUBLIC third_party/speexdsp/include third_party/shim/speex PRIVATE ${SPX})
target_compile_definitions(speexdsp PRIVATE HAVE_CONFIG_H _USE_MATH_DEFINES)
target_compile_options(speexdsp PRIVATE /w)

add_compile_options($<$<COMPILE_LANGUAGE:CXX>:/W4> $<$<COMPILE_LANGUAGE:CXX>:/utf-8> $<$<COMPILE_LANGUAGE:CXX>:/EHsc>)

add_library(dr_core STATIC
  extension/src/dsp.cpp extension/src/util.cpp extension/src/devices.cpp
  extension/src/relay.cpp extension/src/voice.cpp extension/src/audio_win.cpp extension/src/crypto.cpp extension/src/micproc.cpp extension/src/netinfo.cpp)
target_include_directories(dr_core PUBLIC extension/src)
target_link_libraries(dr_core PUBLIC opus rnnoise speexdsp crypt32 shell32 ole32 oleaut32 ws2_32 bcrypt iphlpapi)

add_library(arma3radio_x64 SHARED extension/src/arma_ext.cpp)
target_link_libraries(arma3radio_x64 PRIVATE dr_core)

enable_testing()
add_executable(dsp_tests tests/dsp_tests.cpp)
target_link_libraries(dsp_tests PRIVATE dr_core)
add_test(NAME dsp_tests COMMAND dsp_tests)

add_executable(gen_sounds tools/gen_sounds.cpp)


add_executable(net_tests tests/net_tests.cpp)
target_link_libraries(net_tests PRIVATE dr_core ws2_32)
add_test(NAME net_tests COMMAND net_tests)

add_executable(ext_loader tests/ext_loader.cpp)
add_test(NAME ext_loader COMMAND ext_loader $<TARGET_FILE:arma3radio_x64>)

add_executable(mic_tests tests/mic_tests.cpp)
target_link_libraries(mic_tests PRIVATE dr_core)
add_test(NAME mic_tests COMMAND mic_tests)
