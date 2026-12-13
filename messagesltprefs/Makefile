TARGET := iphone:clang:latest:14.0
ARCHS := arm64 arm64e

include $(THEOS)/makefiles/common.mk

BUNDLE_NAME := MessagesLTPrefs
MessagesLTPrefs_FILES := MLTRootListController.m
MessagesLTPrefs_FRAMEWORKS := UIKit
MessagesLTPrefs_PRIVATE_FRAMEWORKS := Preferences
MessagesLTPrefs_INSTALL_PATH := /Library/PreferenceBundles
MessagesLTPrefs_CFLAGS := -fobjc-arc

include $(THEOS_MAKE_PATH)/bundle.mk
