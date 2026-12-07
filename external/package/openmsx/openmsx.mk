################################################################################
#
# openmsx
#
################################################################################

OPENMSX_VERSION = RELEASE_22_0
OPENMSX_SITE = $(call github,openMSX,openMSX,$(OPENMSX_VERSION))
OPENMSX_LICENSE = GPL-2.0, BSD-2-Clause (C-BIOS), MIT (Dear ImGui, ImGuiFileDialog)
OPENMSX_LICENSE_FILES = doc/GPL.txt doc/authors.txt Contrib/README.cbios src/3rdparty/imgui/LICENSE.txt src/3rdparty/ImGuiFileDialog/LICENSE

OPENMSX_DEPENDENCIES = \
	alsa-lib \
	freetype \
	host-patchelf \
	libegl \
	libgles \
	libpng \
	sdl2 \
	sdl2_ttf \
	tcl \
	zlib

OPENMSX_CONF_OPTS = \
	-Dglrenderer=enabled \
	-Dgles2=true \
	-Dlaserdisc=disabled \
	-Dalsamidi=disabled

define OPENMSX_UPDATE_MESON_SOURCES
	cd $(@D) && python3 build/meson_update_sources.py && \
	sed -i "/'laserdisc\//d; /'video\/ld\//d; /MidiSessionALSA/d" src/meson.build
endef

OPENMSX_PRE_CONFIGURE_HOOKS += OPENMSX_UPDATE_MESON_SOURCES

define OPENMSX_INSTALL_SHARE_DATA
	mkdir -p $(TARGET_DIR)/usr/share/openmsx
	cp -a $(@D)/share/* $(TARGET_DIR)/usr/share/openmsx/
	cp -a $(@D)/Contrib/cbios/*.xml $(TARGET_DIR)/usr/share/openmsx/machines/
	cp -a $(@D)/Contrib/cbios/*.rom $(TARGET_DIR)/usr/share/openmsx/systemroms/
	rm -rf $(TARGET_DIR)/usr/share/openmsx/doc
	mkdir -p $(TARGET_DIR)/usr/share/openmsx/doc $(TARGET_DIR)/usr/share/licenses/openmsx
	install -m 0644 $(@D)/doc/GPL.txt $(TARGET_DIR)/usr/share/licenses/openmsx/GPL.txt
	install -m 0644 $(@D)/doc/authors.txt $(TARGET_DIR)/usr/share/licenses/openmsx/authors.txt
	install -m 0644 $(@D)/Contrib/README.cbios $(TARGET_DIR)/usr/share/licenses/openmsx/cbios.txt
	install -m 0644 $(@D)/src/3rdparty/imgui/LICENSE.txt $(TARGET_DIR)/usr/share/licenses/openmsx/imgui-LICENSE.txt
	install -m 0644 $(@D)/src/3rdparty/ImGuiFileDialog/LICENSE $(TARGET_DIR)/usr/share/licenses/openmsx/ImGuiFileDialog-LICENSE.txt
	install -m 0644 $(@D)/doc/GPL.txt $(TARGET_DIR)/usr/share/openmsx/doc/GPL.txt
	install -m 0644 $(@D)/doc/authors.txt $(TARGET_DIR)/usr/share/openmsx/doc/authors.txt
	install -m 0644 $(@D)/Contrib/README.cbios $(TARGET_DIR)/usr/share/openmsx/doc/cbios.txt
	chmod u+w $(TARGET_DIR)/usr/lib/libtcl8.6.so
	$(HOST_DIR)/bin/patchelf --set-soname libtcl8.6.so $(TARGET_DIR)/usr/lib/libtcl8.6.so
	$(HOST_DIR)/bin/patchelf --replace-needed $(STAGING_DIR)/usr/lib/libtcl8.6.so libtcl8.6.so $(TARGET_DIR)/usr/bin/openmsx
endef

OPENMSX_POST_INSTALL_TARGET_HOOKS += OPENMSX_INSTALL_SHARE_DATA

$(eval $(meson-package))
