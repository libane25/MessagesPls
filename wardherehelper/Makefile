TARGET := iphone:clang:16.5:15.0
ARCHS := arm64 arm64e
THEOS_PACKAGE_SCHEME := rootless

include $(THEOS)/makefiles/common.mk

TOOL_NAME := wardhere-adblock-helper
wardhere-adblock-helper_FILES := helper.c
wardhere-adblock-helper_INSTALL_PATH := /usr/bin
wardhere-adblock-helper_CODESIGN_FLAGS := -S$(CURDIR)/entitlements.plist

include $(THEOS_MAKE_PATH)/tool.mk

before-all::
	@echo "::notice::building helper"
