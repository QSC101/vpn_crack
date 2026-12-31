ARCHS = arm64
TARGET := iphone:clang:15.5:14.0

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = VPNMasterVIP

VPNMasterVIP_FILES = Tweak.x
VPNMasterVIP_CFLAGS = -fobjc-arc
VPNMasterVIP_FRAMEWORKS = NetworkExtension
VPNMasterVIP_LOGOS_DEFAULT_GENERATOR = internal
VPNMasterVIP_INSTALL_PATH = @rpath

include $(THEOS_MAKE_PATH)/tweak.mk
