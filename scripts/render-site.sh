#!/usr/bin/env bash
set -euo pipefail

DIST_DIR="${1:?Usage: render-site.sh <dist_dir> <site_dir>}"
SITE_DIR="${2:?Usage: render-site.sh <dist_dir> <site_dir>}"
ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
MANIFEST="${ROOT_DIR}/packages.json"

DOMAIN="$(jq -r '.feed.domain' "${MANIFEST}")"
BASE_URL="$(jq -r '.feed.base_url' "${MANIFEST}")"
FEED_NAME="$(jq -r '.feed.name' "${MANIFEST}")"
FEED_REPO="$(jq -r '.feed.repo' "${MANIFEST}")"
USIGN_FP="$(jq -r '.feed.usign_fingerprint' "${MANIFEST}")"
APK_KEY_FILE="$(jq -r '.feed.apk_key_file' "${MANIFEST}")"
BUILT_AT="$(date -u '+%Y-%m-%d %H:%M UTC')"
GIT_SHA="$(git -C "${ROOT_DIR}" rev-parse --short HEAD 2>/dev/null || echo 'unknown')"

rm -rf "${SITE_DIR}"
mkdir -p "${SITE_DIR}/keys" "${SITE_DIR}/24.10/all" "${SITE_DIR}/25.12/noarch"

# GitHub Pages custom domain + disable Jekyll
printf '%s\n' "${DOMAIN}" > "${SITE_DIR}/CNAME"
: > "${SITE_DIR}/.nojekyll"

# Public signing keys
cp -v "${ROOT_DIR}/keys/${APK_KEY_FILE}" "${SITE_DIR}/keys/${APK_KEY_FILE}"
cp -v "${ROOT_DIR}/keys/${USIGN_FP}" "${SITE_DIR}/keys/${USIGN_FP}"
cp -v "${ROOT_DIR}/keys/opkg-usign.pub" "${SITE_DIR}/keys/opkg-usign.pub"
cp -v "${ROOT_DIR}/keys/opkg-usign.fingerprint" "${SITE_DIR}/keys/opkg-usign.fingerprint"

# Binary feeds
cp -a "${DIST_DIR}/24.10/all/." "${SITE_DIR}/24.10/all/"
cp -a "${DIST_DIR}/25.12/noarch/." "${SITE_DIR}/25.12/noarch/"

# Generate one-line POSIX router setup script: https://openwrt.divcat.net/install.sh
cat > "${SITE_DIR}/install.sh" <<EOF
#!/bin/sh
set -eu

BASE_URL="${BASE_URL}"
FEED_NAME="${FEED_NAME}"
APK_KEY_NAME="${APK_KEY_FILE}"
USIGN_FP="${USIGN_FP}"

ACTION="install"
case "\${1:-}" in
	--uninstall|uninstall|remove) ACTION="uninstall" ;;
	""|--install|install) ACTION="install" ;;
	-h|--help)
		echo "Usage: wget -qO- \${BASE_URL}/install.sh | sh [-s -- --uninstall]"
		exit 0
		;;
	*)
		echo "Unknown option: \$1" >&2
		exit 1
		;;
esac

fetch_file() {
	_url="\$1"
	_dest="\$2"
	if command -v uclient-fetch >/dev/null 2>&1; then
		uclient-fetch -qO "\${_dest}" "\${_url}"
	elif command -v wget >/dev/null 2>&1; then
		wget -qO "\${_dest}" "\${_url}"
	elif command -v curl >/dev/null 2>&1; then
		curl -fsSL -o "\${_dest}" "\${_url}"
	else
		echo "ERROR: neither uclient-fetch, wget nor curl found" >&2
		exit 1
	fi
	[ -s "\${_dest}" ] || { echo "ERROR: downloaded empty file from \${_url}" >&2; exit 1; }
}

if command -v apk >/dev/null 2>&1; then
	KEY_DST="/etc/apk/keys/\${APK_KEY_NAME}"
	REPO_FILE="/etc/apk/repositories.d/customfeeds.list"
	REPO_LINE="\${BASE_URL}/25.12/noarch/packages.adb"

	if [ "\${ACTION}" = "uninstall" ]; then
		rm -f "\${KEY_DST}"
		if [ -f "\${REPO_FILE}" ]; then
			grep -Fv "\${REPO_LINE}" "\${REPO_FILE}" > "\${REPO_FILE}.tmp" || true
			mv -f "\${REPO_FILE}.tmp" "\${REPO_FILE}"
		fi
		echo "Removed \${FEED_NAME} apk feed and signing key."
		exit 0
	fi

	echo "==> Detected OpenWrt 25.12+ (apk)"
	mkdir -p /etc/apk/keys /etc/apk/repositories.d
	TMP_KEY="\${KEY_DST}.tmp"
	fetch_file "\${BASE_URL}/keys/\${APK_KEY_NAME}" "\${TMP_KEY}"
	mv -f "\${TMP_KEY}" "\${KEY_DST}"
	chmod 644 "\${KEY_DST}"

	touch "\${REPO_FILE}"
	if ! grep -Fqx "\${REPO_LINE}" "\${REPO_FILE}"; then
		printf '%s\n' "\${REPO_LINE}" >> "\${REPO_FILE}"
	fi

	echo "==> Running apk update (signature verified)"
	apk update
	echo ""
	echo "Done! Install packages with:"
	echo "  apk add luci-app-homepage luci-i18n-homepage-zh-cn"
	echo "  apk add luci-app-ss-home luci-i18n-ss-home-zh-cn"
	echo "  apk add luci-app-dothub-sync luci-i18n-dothub-sync-zh-cn"

elif command -v opkg >/dev/null 2>&1; then
	KEY_DST="/etc/opkg/keys/\${USIGN_FP}"
	REPO_FILE="/etc/opkg/customfeeds.conf"
	REPO_LINE="src/gz \${FEED_NAME} \${BASE_URL}/24.10/all"

	if [ "\${ACTION}" = "uninstall" ]; then
		rm -f "\${KEY_DST}"
		if [ -f "\${REPO_FILE}" ]; then
			grep -Fv "\${BASE_URL}/24.10/all" "\${REPO_FILE}" > "\${REPO_FILE}.tmp" || true
			mv -f "\${REPO_FILE}.tmp" "\${REPO_FILE}"
		fi
		echo "Removed \${FEED_NAME} opkg feed and signing key."
		exit 0
	fi

	echo "==> Detected OpenWrt 24.10 (opkg)"
	mkdir -p /etc/opkg/keys /etc/opkg
	TMP_KEY="\${KEY_DST}.tmp"
	fetch_file "\${BASE_URL}/keys/\${USIGN_FP}" "\${TMP_KEY}"
	mv -f "\${TMP_KEY}" "\${KEY_DST}"
	chmod 644 "\${KEY_DST}"

	touch "\${REPO_FILE}"
	if ! grep -Fqx "\${REPO_LINE}" "\${REPO_FILE}"; then
		grep -Fv "\${BASE_URL}/24.10/all" "\${REPO_FILE}" > "\${REPO_FILE}.tmp" || true
		mv -f "\${REPO_FILE}.tmp" "\${REPO_FILE}"
		printf '%s\n' "\${REPO_LINE}" >> "\${REPO_FILE}"
	fi

	echo "==> Running opkg update (signature verified)"
	opkg update
	echo ""
	echo "Done! Install packages with:"
	echo "  opkg install luci-app-homepage luci-i18n-homepage-zh-cn"
	echo "  opkg install luci-app-ss-home luci-i18n-ss-home-zh-cn"
	echo "  opkg install luci-app-dothub-sync luci-i18n-dothub-sync-zh-cn"
else
	echo "ERROR: neither apk nor opkg found. Run this script on an OpenWrt / ImmortalWrt router." >&2
	exit 1
fi
EOF
chmod +x "${SITE_DIR}/install.sh"

# Generate simple HTML directory indexes for browsable folders
render_dir_index() {
	local rel_path="$1"
	local dir="${SITE_DIR}/${rel_path}"
	local out="${dir}/index.html"
	{
		cat <<HTML
<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>Index of /${rel_path}/ — ${DOMAIN}</title>
<style>
:root{color-scheme:dark light;--bg:#0d1117;--fg:#e6edf3;--muted:#8b949e;--border:#30363d;--accent:#58a6ff}
@media(prefers-color-scheme:light){:root{--bg:#ffffff;--fg:#1f2328;--muted:#656d76;--border:#d0d7de;--accent:#0969da}}
body{font-family:ui-monospace,SFMono-Regular,Menlo,Consolas,monospace;background:var(--bg);color:var(--fg);max-width:900px;margin:2rem auto;padding:0 1rem;line-height:1.6}
a{color:var(--accent);text-decoration:none}a:hover{text-decoration:underline}
table{width:100%;border-collapse:collapse;margin-top:1rem}
th,td{text-align:left;padding:.4rem .6rem;border-bottom:1px solid var(--border)}
td.sz{text-align:right;color:var(--muted)}
</style>
</head>
<body>
<h2>Index of /${rel_path}/</h2>
<p><a href="/">← Back to ${DOMAIN}</a></p>
<table>
<thead><tr><th>File</th><th style="text-align:right">Size</th></tr></thead>
<tbody>
HTML
		for f in "${dir}"/*; do
			[ -f "$f" ] || continue
			base="$(basename "$f")"
			[ "${base}" = "index.html" ] && continue
			sz="$(stat -c%s "$f")"
			printf '<tr><td><a href="%s">%s</a></td><td class="sz">%s B</td></tr>\n' "${base}" "${base}" "${sz}"
		done
		echo "</tbody></table></body></html>"
	} > "${out}"
}

render_dir_index "keys"
render_dir_index "24.10/all"
render_dir_index "25.12/noarch"

# Build package rows for landing page
PKG_ROWS=""
count="$(jq '.packages | length' "${MANIFEST}")"
for ((i = 0; i < count; i++)); do
	name="$(jq -r ".packages[$i].name" "${MANIFEST}")"
	repo="$(jq -r ".packages[$i].repo" "${MANIFEST}")"
	ver="$(jq -r ".packages[$i].version" "${MANIFEST}")"
	rel="$(jq -r ".packages[$i].release" "${MANIFEST}")"
	arch="$(jq -r ".packages[$i].arch" "${MANIFEST}")"
	summary="$(jq -r ".packages[$i].summary" "${MANIFEST}")"
	i18n_list="$(jq -r ".packages[$i].i18n | join(\", \")" "${MANIFEST}")"

	apk_file="$(find "${SITE_DIR}/25.12/noarch" -maxdepth 1 -type f -name "${name}-*.apk" -printf '%f\n' | head -n 1)"
	ipk_file="$(find "${SITE_DIR}/24.10/all" -maxdepth 1 -type f -name "${name}_*.ipk" -printf '%f\n' | head -n 1)"

	PKG_ROWS="${PKG_ROWS}<tr>
<td><strong><a href=\"https://github.com/${repo}\">${name}</a></strong><br><small class=\"muted\">${summary}</small>$([ -n "${i18n_list}" ] && echo "<br><small class=\"muted\">i18n: <code>${i18n_list}</code></small>")</td>
<td><code>${ver}-r${rel}</code></td>
<td><code>${arch} / noarch</code></td>
<td>$([ -n "${apk_file}" ] && echo "<a href=\"25.12/noarch/${apk_file}\">.apk</a>" || echo "-") · $([ -n "${ipk_file}" ] && echo "<a href=\"24.10/all/${ipk_file}\">.ipk</a>" || echo "-")</td>
</tr>"
done

cat > "${SITE_DIR}/index.html" <<HTML
<!DOCTYPE html>
<html lang="zh-CN">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>${DOMAIN} — OpenWrt / ImmortalWrt Feed</title>
<style>
:root{color-scheme:dark light;--bg:#0d1117;--card:#161b22;--fg:#e6edf3;--muted:#8b949e;--border:#30363d;--accent:#58a6ff;--code-bg:#0a0e14;--ok:#3fb950}
@media(prefers-color-scheme:light){:root{--bg:#f6f8fa;--card:#ffffff;--fg:#1f2328;--muted:#656d76;--border:#d0d7de;--accent:#0969da;--code-bg:#f3f4f6;--ok:#1a7f37}}
*{box-sizing:border-box}
body{font-family:-apple-system,BlinkMacSystemFont,"Segoe UI",Roboto,Helvetica,Arial,sans-serif;background:var(--bg);color:var(--fg);margin:0;padding:2rem 1rem 4rem;line-height:1.6}
.wrap{max-width:920px;margin:0 auto}
header{margin-bottom:2rem}
h1{margin:0 0 .4rem;font-size:1.85rem;letter-spacing:-.02em}
.sub{color:var(--muted);margin:0}
.badges{display:flex;flex-wrap:wrap;gap:.5rem;margin-top:1rem}
.badge{font-size:.8rem;padding:.2rem .6rem;border-radius:999px;border:1px solid var(--border);background:var(--card);color:var(--muted)}
.badge strong{color:var(--ok)}
.card{background:var(--card);border:1px solid var(--border);border-radius:12px;padding:1.25rem 1.4rem;margin-bottom:1.25rem}
h2{margin:0 0 .8rem;font-size:1.15rem}
pre{background:var(--code-bg);border:1px solid var(--border);border-radius:8px;padding:.85rem 1rem;overflow-x:auto;font-family:ui-monospace,SFMono-Regular,Menlo,Consolas,monospace;font-size:.86rem;margin:.5rem 0 0}
code{font-family:ui-monospace,SFMono-Regular,Menlo,Consolas,monospace;font-size:.88em}
a{color:var(--accent);text-decoration:none}a:hover{text-decoration:underline}
table{width:100%;border-collapse:collapse}
th,td{text-align:left;padding:.65rem .6rem;border-bottom:1px solid var(--border);vertical-align:top}
th{color:var(--muted);font-weight:600;font-size:.85rem;text-transform:uppercase;letter-spacing:.03em}
tr:last-child td{border-bottom:none}
.muted{color:var(--muted)}
.grid{display:grid;grid-template-columns:repeat(auto-fit,minmax(280px,1fr));gap:1rem}
footer{margin-top:2rem;color:var(--muted);font-size:.85rem;display:flex;justify-content:space-between;flex-wrap:wrap;gap:.5rem}
</style>
</head>
<body>
<div class="wrap">
  <header>
    <h1>${DOMAIN}</h1>
    <p class="sub">Signed third-party OpenWrt / ImmortalWrt package repository &amp; source feed by <a href="https://github.com/${FEED_REPO}">${FEED_REPO}</a></p>
    <div class="badges">
      <span class="badge"><strong>✓</strong> OpenWrt 25.12+ (apk · ECDSA P-256)</span>
      <span class="badge"><strong>✓</strong> OpenWrt 24.10 (opkg · usign)</span>
      <span class="badge">Arch: <code>all / noarch</code></span>
      <span class="badge">Built: ${BUILT_AT} (${GIT_SHA})</span>
    </div>
  </header>

  <section class="card">
    <h2>一键接入（自动识别 OpenWrt 25.12+ <code>apk</code> / 24.10 <code>opkg</code>）</h2>
    <pre>wget -qO- ${BASE_URL}/install.sh | sh</pre>
    <p class="muted" style="margin:.6rem 0 0;font-size:.88rem">卸载源与公钥：<code>wget -qO- ${BASE_URL}/install.sh | sh -s -- --uninstall</code></p>
  </section>

  <section class="card">
    <h2>包含软件包</h2>
    <table>
      <thead><tr><th>Package</th><th>Version</th><th>Arch</th><th>Downloads</th></tr></thead>
      <tbody>
        ${PKG_ROWS}
      </tbody>
    </table>
  </section>

  <div class="grid">
    <section class="card">
      <h2>手动配置：OpenWrt 25.12+ (<code>apk</code>)</h2>
      <pre>wget -qO /etc/apk/keys/${APK_KEY_FILE} \\
  ${BASE_URL}/keys/${APK_KEY_FILE}
echo "${BASE_URL}/25.12/noarch/packages.adb" \\
  &gt;&gt; /etc/apk/repositories.d/customfeeds.list
apk update
apk add luci-app-homepage luci-i18n-homepage-zh-cn</pre>
      <p style="margin:.7rem 0 0;font-size:.88rem"><a href="25.12/noarch/">浏览 25.12/noarch/ →</a></p>
    </section>

    <section class="card">
      <h2>手动配置：OpenWrt 24.10 (<code>opkg</code>)</h2>
      <pre>wget -qO /etc/opkg/keys/${USIGN_FP} \\
  ${BASE_URL}/keys/${USIGN_FP}
echo "src/gz ${FEED_NAME} ${BASE_URL}/24.10/all" \\
  &gt;&gt; /etc/opkg/customfeeds.conf
opkg update
opkg install luci-app-homepage luci-i18n-homepage-zh-cn</pre>
      <p style="margin:.7rem 0 0;font-size:.88rem"><a href="24.10/all/">浏览 24.10/all/ →</a></p>
    </section>
  </div>

  <section class="card">
    <h2>源码 Feed（供 OpenWrt / ImmortalWrt 固件编译）</h2>
    <pre>echo "src-git ${FEED_NAME} https://github.com/${FEED_REPO}.git" &gt;&gt; feeds.conf.default
./scripts/feeds update ${FEED_NAME}
./scripts/feeds install -a -p ${FEED_NAME}</pre>
  </section>

  <footer>
    <span>Signing keys: <a href="keys/${APK_KEY_FILE}">${APK_KEY_FILE}</a> (apk) · <a href="keys/${USIGN_FP}">${USIGN_FP}</a> (usign)</span>
    <span><a href="https://github.com/${FEED_REPO}">GitHub</a> · <a href="keys/">keys/</a></span>
  </footer>
</div>
</body>
</html>
HTML

echo "==> Rendered site to ${SITE_DIR}:"
find "${SITE_DIR}" -maxdepth 3 -type f | sort
