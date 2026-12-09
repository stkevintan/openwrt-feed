#!/usr/bin/env bash
set -euo pipefail

PKG_FORMAT="${PKG_FORMAT:?PKG_FORMAT must be ipk or apk}"
SIGN_KEY_FILE="${SIGN_KEY_FILE:?SIGN_KEY_FILE must point to signing private key}"
USIGN_FP="${USIGN_FP:-$(tr -d '[:space:]' < /src/keys/opkg-usign.fingerprint)}"
APK_KEY_FILE="${APK_KEY_FILE:-openwrt-divcat-net.pem}"

if [ ! -s "${SIGN_KEY_FILE}" ]; then
	echo "ERROR: signing key missing or empty: ${SIGN_KEY_FILE}" >&2
	exit 1
fi

cd /builder
if [ ! -x ./scripts/feeds ]; then
	if [ -x /builder/setup.sh ]; then
		/builder/setup.sh
	else
		echo "ERROR: ./scripts/feeds not found and /builder/setup.sh missing" >&2
		exit 1
	fi
fi

# Discover packages either from PACKAGES env var or from /src/*/Makefile
if [ -n "${PACKAGES:-}" ]; then
	read -r -a PKG_LIST <<< "${PACKAGES}"
else
	PKG_LIST=()
	for mf in /src/*/Makefile; do
		[ -f "${mf}" ] || continue
		PKG_LIST+=("$(basename "$(dirname "${mf}")")")
	done
fi

if [ "${#PKG_LIST[@]}" -eq 0 ]; then
	echo "ERROR: no packages found to build" >&2
	exit 1
fi

echo "==> Feed packages to build (${PKG_FORMAT}): ${PKG_LIST[*]}"

# Copy package directories into SDK
for pkg in "${PKG_LIST[@]}"; do
	mkdir -p "/builder/package/${pkg}"
	tar -C "/src/${pkg}" -cf - . | tar -C "/builder/package/${pkg}" --no-same-owner -xf -
done

# Use GitHub mirrors for OpenWrt feeds to avoid slow/rate-limited git.openwrt.org clones in CI
if [ -f feeds.conf.default ]; then
	sed -i -E 's;git\.openwrt\.org/(feed|project|openwrt);github.com/openwrt;g' feeds.conf.default
fi

./scripts/feeds update base luci
./scripts/feeds install -p luci luci-base

cat > .config <<'EOF'
# CONFIG_ALL is not set
# CONFIG_ALL_KMODS is not set
# CONFIG_ALL_NONSHARED is not set
CONFIG_PACKAGE_luci-base=m
CONFIG_LUCI_JSMIN=y
# Disable unused host minifiers (no .css/.lua/.ut under htdocs/luasrc/ucode)
# to avoid compiling python3/scons/csstidy/cmake/ucode host toolchains in CI.
# CONFIG_LUCI_CSSTIDY is not set
# CONFIG_LUCI_SRCDIET is not set
# CONFIG_LUCI_UTMIN is not set
CONFIG_LUCI_LANG_zh_Hans=y
EOF

EXPECTED_PKGS=()
for pkg in "${PKG_LIST[@]}"; do
	echo "CONFIG_PACKAGE_${pkg}=m" >> .config
	EXPECTED_PKGS+=("${pkg}")
	if [ -d "/builder/package/${pkg}/po/zh_Hans" ]; then
		short="${pkg#luci-app-}"
		i18n_pkg="luci-i18n-${short}-zh-cn"
		echo "CONFIG_PACKAGE_${i18n_pkg}=m" >> .config
		EXPECTED_PKGS+=("${i18n_pkg}")
	fi
done

make defconfig

for pkg in "${PKG_LIST[@]}"; do
	echo "==> Compiling package/${pkg}"
	make "package/${pkg}/compile" -j"$(nproc)" V=s
done

rm -rf /out/*
mkdir -p /out

# Collect only our feed's packages
for epkg in "${EXPECTED_PKGS[@]}"; do
	found=0
	while IFS= read -r -d '' f; do
		cp -v "${f}" /out/
		found=1
	done < <(find bin/packages -type f \( -name "${epkg}_*.${PKG_FORMAT}" -o -name "${epkg}-*.${PKG_FORMAT}" \) -print0)
	if [ "${found}" -eq 0 ]; then
		echo "ERROR: expected artifact for '${epkg}' (.${PKG_FORMAT}) not found under bin/packages" >&2
		find bin/packages -type f -name "*.${PKG_FORMAT}" >&2 || true
		exit 1
	fi
done

cd /out
HOST_BIN="/builder/staging_dir/host/bin"

if [ "${PKG_FORMAT}" = "ipk" ]; then
	echo "==> Generating & signing OpenWrt 24.10 opkg index"
	MKHASH="${HOST_BIN}/mkhash" PATH="${HOST_BIN}:${PATH}" /builder/scripts/ipkg-make-index.sh . > Packages.manifest
	grep -vE '^(Maintainer|LicenseFiles|Source|SourceName|Require|SourceDateEpoch)' Packages.manifest > Packages

	# OpenWrt SHA-512 block-boundary workaround (see openwrt/package/Makefile)
	case "$(((64 + $(stat -L -c%s Packages)) % 128))" in
		110|111)
			{ echo ""; echo ""; } >> Packages
			;;
	esac

	gzip -9nc Packages > Packages.gz
	"${HOST_BIN}/usign" -S -m Packages -s "${SIGN_KEY_FILE}" -x Packages.sig

	echo "==> Verifying opkg usign signature against public key ${USIGN_FP}"
	VERIFY_DIR="$(mktemp -d)"
	trap 'rm -rf "${VERIFY_DIR}"' EXIT
	cp "/src/keys/${USIGN_FP}" "${VERIFY_DIR}/${USIGN_FP}"
	"${HOST_BIN}/usign" -V -m Packages -P "${VERIFY_DIR}"
	gzip -dc Packages.gz | cmp -s - Packages

	echo "==> Verifying indexed package entries"
	for epkg in "${EXPECTED_PKGS[@]}"; do
		if ! grep -qx "Package: ${epkg}" Packages; then
			echo "ERROR: Package '${epkg}' missing from Packages index" >&2
			exit 1
		fi
	done
	cat Packages

elif [ "${PKG_FORMAT}" = "apk" ]; then
	echo "==> Generating & signing OpenWrt 25.12+ apk index (packages.adb)"
	"${HOST_BIN}/apk" mkndx \
		--root /builder \
		--keys-dir /src/keys \
		--allow-untrusted \
		--sign "${SIGN_KEY_FILE}" \
		--output packages.adb \
		*.apk

	echo "==> Verifying packages.adb signature strictly against /src/keys/${APK_KEY_FILE}"
	VERIFY_DIR="$(mktemp -d)"
	VERIFY_ROOT="$(mktemp -d)"
	trap 'rm -rf "${VERIFY_DIR}" "${VERIFY_ROOT}"' EXIT
	cp "/src/keys/${APK_KEY_FILE}" "${VERIFY_DIR}/${APK_KEY_FILE}"
	"${HOST_BIN}/apk" verify --root "${VERIFY_ROOT}" --keys-dir "${VERIFY_DIR}" packages.adb

	echo "==> Verifying indexed package entries in packages.adb"
	ADB_DUMP="$("${HOST_BIN}/apk" adbdump packages.adb)"
	for epkg in "${EXPECTED_PKGS[@]}"; do
		if ! printf '%s\n' "${ADB_DUMP}" | grep -Fq "name: ${epkg}"; then
			echo "ERROR: Package '${epkg}' missing from packages.adb" >&2
			printf '%s\n' "${ADB_DUMP}" >&2
			exit 1
		fi
	done
	printf '%s\n' "${ADB_DUMP}" | grep -E '^(  - name:|    version:|    arch:|    description:)' || true

else
	echo "ERROR: unsupported PKG_FORMAT=${PKG_FORMAT}" >&2
	exit 1
fi

sha256sum *.${PKG_FORMAT} $([ "${PKG_FORMAT}" = "ipk" ] && echo "Packages Packages.gz Packages.sig" || echo "packages.adb") > SHA256SUMS
echo "==> Done building ${PKG_FORMAT} feed:"
ls -la /out
