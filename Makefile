TARGET := iphone:clang:latest:15.0
ARCHS = arm64 arm64e

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = AppGravitation

AppGravitation_FILES = Tweak.xm
AppGravitation_CFLAGS = -fobjc-arc
AppGravitation_FRAMEWORKS = Foundation UIKit CoreMotion CoreGraphics QuartzCore

include $(THEOS_MAKE_PATH)/tweak.mk

SUBPROJECTS += appgravitationprefs
include $(THEOS_MAKE_PATH)/aggregate.mk
