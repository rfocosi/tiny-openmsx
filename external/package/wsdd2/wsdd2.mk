################################################################################
#
# wsdd2
#
################################################################################

WSDD2_VERSION = 9b1911358e1929632b15e4fe8527fddc42dc139d
WSDD2_SITE = $(call github,kochinc,wsdd2,$(WSDD2_VERSION))
WSDD2_LICENSE = GPL-3.0-or-later
WSDD2_LICENSE_FILES = COPYING

define WSDD2_BUILD_CMDS
	$(TARGET_MAKE_ENV) $(MAKE) -C $(@D) \
		CC="$(TARGET_CC)" \
		CFLAGS="$(TARGET_CFLAGS)" \
		LDFLAGS="$(TARGET_LDFLAGS)" \
		wsdd2
endef

define WSDD2_INSTALL_TARGET_CMDS
	$(INSTALL) -D -m 0755 $(@D)/wsdd2 $(TARGET_DIR)/usr/sbin/wsdd2
endef

$(eval $(generic-package))
