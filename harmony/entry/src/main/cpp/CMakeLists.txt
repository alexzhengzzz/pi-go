cmake_minimum_required(VERSION 3.16)
project(screen_share LANGUAGES CXX)

add_library(screen_share SHARED ScreenShare.cpp)
target_compile_features(screen_share PRIVATE cxx_std_17)
target_link_libraries(screen_share PRIVATE libace_napi.z.so libnative_avscreen_capture.so
    libnative_media_core.so libnative_buffer.so)

add_library(river SHARED River.cpp)
target_compile_features(river PRIVATE cxx_std_17)
target_compile_options(river PRIVATE -O3)
target_link_libraries(river PRIVATE libace_napi.z.so libohaudio.so)
