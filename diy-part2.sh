#!/bin/bash
#
# Copyright (c) 2019-2020 P3TERX <https://p3terx.com>
#
# This is free software, licensed under the MIT License.
# See /LICENSE for more information.
#
# https://github.com/P3TERX/Actions-OpenWrt
# File name: diy-part2.sh
# Description: OpenWrt DIY script part 2 (After Update feeds)
#

# Modify default IP
# sed -i 's/192.168.1.1/192.168.8.1/g' package/base-files/files/bin/config_generate
echo "before:"
grep 192.168 package/base-files/files/bin/config_generate
sed -i 's/192.168.1.1/192.168.8.1/g' package/base-files/files/bin/config_generate
echo "after:"
grep 192.168 package/base-files/files/bin/config_generate


# Use destan19/OpenAppFilter instead of duplicate coolsnowwolf/packages version
echo "===== Fix OpenAppFilter duplicate packages ====="

echo "Before:"
ls -ld package/feeds/packages/open-app-filter 2>/dev/null || true
ls -ld package/feeds/openappfilter/open-app-filter 2>/dev/null || true
ls -ld package/feeds/openappfilter/oaf 2>/dev/null || true
ls -ld package/feeds/openappfilter/luci-app-oaf 2>/dev/null || true

# Remove coolsnowwolf/packages version
rm -rf package/feeds/packages/open-app-filter

# feeds install -a skips this source because appfilter was already provided
# by packages feed, so explicitly install the destan19 version.
rm -rf package/feeds/openappfilter/open-app-filter

ln -s ../../../feeds/openappfilter/open-app-filter \
      package/feeds/openappfilter/open-app-filter

echo "After:"
ls -ld package/feeds/openappfilter/open-app-filter
ls -ld package/feeds/openappfilter/oaf
ls -ld package/feeds/openappfilter/luci-app-oaf

echo "===== Verify appfilter Makefile ====="
test -f package/feeds/openappfilter/open-app-filter/Makefile || {
    echo "ERROR: destan19 appfilter package is missing!"
    exit 1
}

grep -E '^PKG_NAME|^PKG_VERSION' \
    package/feeds/openappfilter/open-app-filter/Makefile || true

# Append at the end of diy-part2.sh. Run from the LEDE root after feeds install.
# Only the WRT32X firmware using the verified vlmcsd init file is eligible.
(
    set -euo pipefail
    if ! grep -qxF 'CONFIG_TARGET_mvebu_cortexa9_DEVICE_linksys_wrt32x=y' .config; then
        echo '[vlmcsd] SKIP other target'
        exit 0
    fi
    if ! grep -qxF 'CONFIG_PACKAGE_vlmcsd=y' .config; then
        echo '[vlmcsd] SKIP package not explicitly selected'
        exit 0
    fi

    src=feeds/packages/net/vlmcsd/files/vlmcsd.init
    used=package/feeds/packages/vlmcsd/files/vlmcsd.init
    stock=e85be75b2cc02fb6372541f09259483d957f563ba513cca429cff9c1b39add55
    fixed=2c04cac29bda3c4fdb23054db9856e5901ab1a26dbb3291f4bfb1f53d0d9f8eb

    if [[ ! -f "$src" || -L "$src" || ! "$used" -ef "$src" ]] ||
       [[ "$(realpath -e -- "$src")" != "$(pwd -P)/$src" ]]; then
        echo '::warning::[vlmcsd] SKIP feed path or selected package changed. Review upstream.'
        exit 0
    fi

    actual=$(sha256sum "$src")
    actual=${actual%% *}
    case "$actual" in
        "$fixed") echo '[vlmcsd] SKIP already patched'; exit 0 ;;
        "$stock") ;;
        *) echo "::warning::[vlmcsd] SKIP unknown upstream SHA256=$actual. Review sync_dns_srv()."; exit 0 ;;
    esac

    # Work on a sibling file. Publish only the exact version tested on WRT32X.
    tmp=$(mktemp "$src.tmp.XXXXXX")
    trap 'rm -f -- "$tmp"' EXIT
    cp -p -- "$src" "$tmp"
    patch --silent --batch --forward --fuzz=0 --no-backup-if-mismatch --reject-file=- "$tmp" <<'WRT32X_SRV_PATCH'
--- vlmcsd.init
+++ vlmcsd.init
@@ -57 +56,0 @@
-	uci -q delete "dhcp.${DHCP_SECTION}"
@@ -71,0 +71,11 @@
+		# WRT32X: skip identical SRV records before creating any UCI deltas.
+		if [ "$(uci -q get "dhcp.${DHCP_SECTION}")" = srvhost ] &&
+		   [ "$(uci -q get "dhcp.${DHCP_SECTION}.srv")" = "$srv" ] &&
+		   [ "$(uci -q get "dhcp.${DHCP_SECTION}.target")" = "$target" ] &&
+		   [ "$(uci -q get "dhcp.${DHCP_SECTION}.port")" = "$KMS_PORT" ]; then
+			return 0
+		fi
+	fi
+
+	uci -q delete "dhcp.${DHCP_SECTION}"
+	if [ "$enabled" = "1" ]; then
WRT32X_SRV_PATCH
    sh -n "$tmp"
    printf '%s  %s\n' "$fixed" "$tmp" | sha256sum -c -
    printf '%s  %s\n' "$stock" "$src" | sha256sum -c -
    mv -f -- "$tmp" "$src"
    printf '%s  %s\n' "$fixed" "$used" | sha256sum -c -
    echo "[vlmcsd] APPLIED WRT32X SRV guard SHA256=$fixed"
)
