# Ecoute Lyrics — Theos tweak (iOS 6.1, armv7)
#
# Build inside WSL2 (Ubuntu 24.04):
#   cd tweak && THEOS=/root/theos make package
#
# The iPhoneOS6.1.sdk must be installed at $(THEOS)/sdks/iPhoneOS6.1.sdk.
# Theos no longer publishes it; the verified mirror is
# github.com/EachAndOther/Legacy-iOS-SDKs (sparse-checkout iPhoneOS6.1.sdk).

ifeq ($(THEOS),)
$(error THEOS is not set. Try: make THEOS=/root/theos package)
endif

TARGET := iphone:clang:6.1:6.0
ARCHS = armv7
INSTALL_TARGET_PROCESSES = Ecoute

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = EcouteLyrics

# Pull in every source in tweak/ so ECLyricsParser.m, ECSyncedLyricsView.m and
# ECLyricsController.m are picked up automatically once they land. ECProbe.xm is
# the Milestone 0 diagnostic tweak and must stay out of the shipping dylib.
ifeq ($(PROBE),1)
EcouteLyrics_FILES = ECProbe.xm
else
EcouteLyrics_FILES = $(filter-out ECProbe.xm,$(wildcard *.xm)) $(wildcard *.m)
endif
EcouteLyrics_FRAMEWORKS = UIKit Foundation MediaPlayer QuartzCore CoreGraphics

# ECLyricsParser and tests/ are written for ARC (tests use -fobjc-arc).
EcouteLyrics_CFLAGS = -fobjc-arc

include $(THEOS_MAKE_PATH)/tweak.mk
