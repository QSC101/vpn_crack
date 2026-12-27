ARCHS = arm64 arm64e
TARGET := iphone:clang:15.5:14.0
THEOS_PACKAGE_SCHEME = rootless

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = VPNMasterVIP

VPNMasterVIP_FILES = Tweak.x
VPNMasterVIP_CFLAGS = -fobjc-arc
VPNMasterVIP_FRAMEWORKS = NetworkExtension

include $(THEOS_MAKE_PATH)/tweak.mk
