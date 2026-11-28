TARGET := iphone:clang:latest:15.0
ARCHS = arm64 arm64e

include $(THEOS)/makefiles/common.mk

BUNDLE_NAME = AppGravitationPrefs

AppGravitationPrefs_FILES = AGVRootListController.m
AppGravitationPrefs_FRAMEWORKS = Foundation UIKit CoreMotion
AppGravitationPrefs_INSTALL_PATH = /Library/PreferenceBundles
AppGravitationPrefs_CFLAGS = -fobjc-arc
AppGravitationPrefs_LDFLAGS = -Wl,-undefined,dynamic_lookup

include $(THEOS_MAKE_PATH)/bundle.mk
