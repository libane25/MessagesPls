TARGET := iphone:clang:latest:14.0
ARCHS := arm64 arm64e
THEOS_PACKAGE_SCHEME := rootless

include $(THEOS)/makefiles/common.mk

TWEAK_NAME := MessagesPls
MessagesPls_FILES := Tweak.xm FilesPicker.xm
MessagesPls_CFLAGS := -fobjc-arc -Wall
MessagesPls_FRAMEWORKS := UIKit UniformTypeIdentifiers
MessagesPls_PRIVATE_FRAMEWORKS := ChatKit

include $(THEOS_MAKE_PATH)/tweak.mk

after-install::
	install.exec "killall -9 MobileSMS || true"
