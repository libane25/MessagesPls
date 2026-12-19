TARGET := iphone:clang:16.5:15.0
ARCHS := arm64 arm64e
THEOS_PACKAGE_SCHEME := rootless

include $(THEOS)/makefiles/common.mk

BUNDLE_NAME := WardhereAdBlockCC
WardhereAdBlockCC_FILES := WAControlCenterModule.m
WardhereAdBlockCC_FRAMEWORKS := UIKit
WardhereAdBlockCC_PRIVATE_FRAMEWORKS := ControlCenterUIKit
WardhereAdBlockCC_INSTALL_PATH := /Library/ControlCenter/Bundles
WardhereAdBlockCC_CFLAGS := -fobjc-arc -Wall -Wno-deprecated-declarations

include $(THEOS_MAKE_PATH)/bundle.mk

before-all::
	@echo "::notice::building cc"
