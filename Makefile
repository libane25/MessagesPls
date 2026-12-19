TARGET := iphone:clang:latest:15.0
ARCHS := arm64 arm64e
THEOS_PACKAGE_SCHEME := rootless
DEBUG = 0
FINALPACKAGE = 1

include $(THEOS)/makefiles/common.mk

SUBPROJECTS += wardhereprefs wardherecc wardherehelper
include $(THEOS_MAKE_PATH)/aggregate.mk
