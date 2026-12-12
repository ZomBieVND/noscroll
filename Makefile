TARGET := iphone:clang:latest:14.0
ARCHS = arm64

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = NoAutoScroll
NoAutoScroll_FILES = Tweak.x
NoAutoScroll_CFLAGS = -fobjc-arc

include $(THEOS_MAKE_PATH)/tweak.mk
