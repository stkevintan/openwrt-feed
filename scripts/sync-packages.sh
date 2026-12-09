#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
MANIFEST="${ROOT_DIR}/packages.json"
FORCE=0
ONLY_PKG=""

while [ "$#" -gt 0 ]; do
	case "$1" in
		--force) FORCE=1 ;;
		--pkg) shift; ONLY_PKG="${1:?--pkg requires package name}" ;;
		*) echo "Usage: $0 [--force] [--pkg <name>]" >&2; exit 1 ;;
	esac
	shift
done

command -v jq >/dev/null 2>&1 || { echo "ERROR: jq is required" >&2; exit 1; }
command -v curl >/dev/null 2>&1 || { echo "ERROR: curl is required" >&2; exit 1; }
command -v git >/dev/null 2>&1 || { echo "ERROR: git is required" >&2; exit 1; }

gh_api() {
	local path="$1"
	local auth_args=()
	if [ -n "${GITHUB_TOKEN:-}" ]; then
		auth_args=(-H "Authorization: Bearer ${GITHUB_TOKEN}")
	fi
	curl -fsSL \
		-H "Accept: application/vnd.github+json" \
		-H "User-Agent: stkevintan-openwrt-feed-sync" \
		"${auth_args[@]}" \
		"https://api.github.com${path}"
}

latest_tag_for_repo() {
	local repo="$1"
	local tag=""
	tag="$(gh_api "/repos/${repo}/releases/latest" 2>/dev/null | jq -r '.tag_name // empty' || true)"
	if [ -z "${tag}" ]; then
		tag="$(gh_api "/repos/${repo}/tags?per_page=1" | jq -r '.[0].name // empty')"
	fi
	printf '%s' "${tag}"
}

ensure_makefile_version() {
	local makefile="$1"
	local ver="$2"
	local rel="$3"
	local po_ver="${ver}-r${rel}"

	awk -v ver="${ver}" -v rel="${rel}" -v pover="${po_ver}" '
		BEGIN { has_ver = 0; has_rel = 0; has_po = 0 }
		/^PKG_VERSION[[:space:]]*:?=/ {
			print "PKG_VERSION:=" ver
			has_ver = 1
			next
		}
		/^PKG_RELEASE[[:space:]]*:?=/ {
			print "PKG_RELEASE:=" rel
			has_rel = 1
			next
		}
		/^PKG_PO_VERSION[[:space:]]*:?=/ {
			print "PKG_PO_VERSION:=" pover
			has_po = 1
			next
		}
		/^include[[:space:]]+\$\(TOPDIR\)\/feeds\/luci\/luci\.mk/ {
			if (!has_ver) { print "PKG_VERSION:=" ver; has_ver = 1 }
			if (!has_rel) { print "PKG_RELEASE:=" rel; has_rel = 1 }
			if (!has_po)  { print "PKG_PO_VERSION:=" pover; has_po = 1 }
			print ""
			print
			next
		}
		{ print }
	' "${makefile}" > "${makefile}.tmp"
	mv "${makefile}.tmp" "${makefile}"
}

TMP_DIR="$(mktemp -d)"
trap 'rm -rf "${TMP_DIR}"' EXIT

CHANGED=0
CHANGES_MD=""

count="$(jq '.packages | length' "${MANIFEST}")"
for ((i = 0; i < count; i++)); do
	name="$(jq -r ".packages[$i].name" "${MANIFEST}")"
	repo="$(jq -r ".packages[$i].repo" "${MANIFEST}")"
	cur_tag="$(jq -r ".packages[$i].tag" "${MANIFEST}")"
	rel="$(jq -r ".packages[$i].release // \"1\"" "${MANIFEST}")"

	if [ -n "${ONLY_PKG}" ] && [ "${ONLY_PKG}" != "${name}" ]; then
		continue
	fi

	new_tag="$(latest_tag_for_repo "${repo}")"
	if [ -z "${new_tag}" ]; then
		echo "WARN: no tag/release found for ${repo}, skipping" >&2
		continue
	fi

	if [ "${new_tag}" = "${cur_tag}" ] && [ "${FORCE}" -eq 0 ]; then
		echo "==> ${name}: already up to date (${cur_tag})"
		continue
	fi

	ver="${new_tag#v}"
	echo "==> Syncing ${name} from ${repo}@${new_tag} (version ${ver}, release ${rel})"

	clone_dir="${TMP_DIR}/${name}"
	rm -rf "${clone_dir}"
	git clone --depth 1 --branch "${new_tag}" "https://github.com/${repo}.git" "${clone_dir}"

	dest_dir="${ROOT_DIR}/${name}"
	rm -rf "${dest_dir}"
	mkdir -p "${dest_dir}"

	for item in Makefile LICENSE README.md htdocs luasrc po root src ucode files patches; do
		if [ -e "${clone_dir}/${item}" ]; then
			cp -a "${clone_dir}/${item}" "${dest_dir}/"
		fi
	done

	ensure_makefile_version "${dest_dir}/Makefile" "${ver}" "${rel}"

	jq --argjson idx "$i" --arg tag "${new_tag}" --arg ver "${ver}" '
		.packages[$idx].tag = $tag |
		.packages[$idx].version = $ver
	' "${MANIFEST}" > "${MANIFEST}.tmp"
	mv "${MANIFEST}.tmp" "${MANIFEST}"

	CHANGED=1
	CHANGES_MD="${CHANGES_MD}- **\`${name}\`**: \`${cur_tag}\` -> \`${new_tag}\` ([${repo}](https://github.com/${repo}/releases/tag/${new_tag}))\n"
done

if [ "${CHANGED}" -eq 1 ]; then
	echo "==> Updated packages:"
	printf '%b' "${CHANGES_MD}"
	if [ -n "${GITHUB_OUTPUT:-}" ]; then
		{
			echo "changed=true"
			echo "changes_md<<EOF"
			printf '%b' "${CHANGES_MD}"
			echo "EOF"
		} >> "${GITHUB_OUTPUT}"
	fi
else
	echo "==> All packages are already up to date."
	if [ -n "${GITHUB_OUTPUT:-}" ]; then
		echo "changed=false" >> "${GITHUB_OUTPUT}"
	fi
fi
