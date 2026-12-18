TARGET := iphone:clang:16.5:15.0
ARCHS := arm64 arm64e
THEOS_PACKAGE_SCHEME := rootless
DEBUG = 0
FINALPACKAGE = 1

include $(THEOS)/makefiles/common.mk

TWEAK_NAME := EdlevoModern
EdlevoModern_FILES := EdlevoModern.xm
EdlevoModern_FRAMEWORKS := UIKit WebKit QuartzCore
EdlevoModern_CFLAGS := -fobjc-arc -fblocks -Wall -Wno-deprecated-declarations

include $(THEOS_MAKE_PATH)/tweak.mk

after-install::
	install.exec "killall -9 'Edlevo App' || true"
