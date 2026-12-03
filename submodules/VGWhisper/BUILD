load("@rules_cc//cc:objc_library.bzl", "objc_library")

# MARK: VGRAM — Objective-C wrapper around whisper.cpp for the song words (item 193)
objc_library(
    name = "VGWhisper",
    module_name = "VGWhisper",
    enable_modules = True,
    srcs = glob([
        "Sources/**/*.mm",
        "Sources/**/*.h",
    ], allow_empty=True),
    hdrs = glob([
        "Public/**/*.h",
    ]),
    includes = [
        "Public",
    ],
    copts = [
        "-w",
    ],
    cxxopts = [
        "-std=c++17",
    ],
    deps = [
        "//third-party/whisper:whisper",
    ],
    sdk_frameworks = [
        "Foundation",
        "Accelerate",
    ],
    visibility = [
        "//visibility:public",
    ],
)
