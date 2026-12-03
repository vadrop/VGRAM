load("@rules_cc//cc:cc_library.bzl", "cc_library")

# MARK: VGRAM — whisper.cpp v1.5.4 (MIT, Georgi Gerganov, see LICENSE): speech recognition on the phone, used to
# read the words of songs that have no lyrics anywhere (item 193). CPU build with Accelerate, no Metal or Core ML.
cc_library(
    name = "whisper",
    srcs = glob([
        "Sources/*.c",
        "Sources/*.cpp",
        "Sources/*.h",
    ]),
    hdrs = [
        "include/ggml.h",
        "include/whisper.h",
    ],
    includes = [
        "include",
    ],
    copts = [
        "-w",
        "-O3",
        "-DNDEBUG",
        "-DGGML_USE_ACCELERATE",
        "-D_XOPEN_SOURCE=600",
        "-D_DARWIN_C_SOURCE",
        "-pthread",
    ],
    conlyopts = [
        "-std=c11",
    ],
    cxxopts = [
        "-std=c++17",
    ],
    linkopts = [
        "-framework Accelerate",
    ],
    visibility = [
        "//visibility:public",
    ],
)
