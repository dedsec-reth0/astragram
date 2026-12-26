load("@rules_cc//cc:cc_test.bzl", "cc_test")
load("@rules_cc//cc:objc_library.bzl", "objc_library")

objc_library(
    name = "AstraVoice",
    enable_modules = True,
    module_name = "AstraVoice",
    srcs = [
        "Sources/AstraSoundpad.c",
        "Sources/AstraSoundpadSounds.c",
        "Sources/AstraVoiceDSP.c",
        "Sources/AstraVoiceProcessor.m",
    ],
    hdrs = glob([
        "PublicHeaders/**/*.h",
    ]),
    includes = [
        "PublicHeaders",
    ],
    sdk_frameworks = [
        "Foundation",
        "CoreMedia",
        "CoreAudio",
    ],
    visibility = [
        "//visibility:public",
    ],
)

# Host test of the effects, no simulator needed: bazel test //submodules/AstraVoice:AstraVoiceDSPTest
cc_test(
    name = "AstraVoiceDSPTest",
    srcs = [
        "PublicHeaders/AstraVoice/AstraVoiceDSP.h",
        "Sources/AstraVoiceDSP.c",
        "Tests/AstraVoiceDSPTest.c",
    ],
    includes = [
        "PublicHeaders",
    ],
)

# Host test of the soundpad's mixing and built-in sounds: bazel test //submodules/AstraVoice:AstraSoundpadTest
cc_test(
    name = "AstraSoundpadTest",
    srcs = [
        "PublicHeaders/AstraVoice/AstraSoundpad.h",
        "Sources/AstraSoundpad.c",
        "Sources/AstraSoundpadSounds.c",
        "Tests/AstraSoundpadTest.c",
    ],
    includes = [
        "PublicHeaders",
    ],
)
