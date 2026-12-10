#!/usr/bin/env bash
# Install the Ghidra release REA's bridge is verified against into the
# persistent /opt/ghidra volume. Skips the download when it is already present.
set -euo pipefail

version=12.2
asset="ghidra_${version}_PUBLIC_20261016.zip"
sha256=2c2cd776db3c1f6a097ba418922378ac3649cadd5e844a6f5f088ae628a7be67
url="https://github.com/NationalSecurityAgency/ghidra/releases/download/Ghidra_${version}_build/${asset}"
root=/opt/ghidra
install_dir="${root}/ghidra_${version}_PUBLIC"

if [[ -f "${install_dir}/Ghidra/application.properties" ]]; then
  echo "Ghidra ${version} already installed at ${install_dir}"
  exit 0
fi

# A new named volume is root-owned; hand it to the container user.
sudo chown "$(id -u):$(id -g)" "${root}"

work="$(mktemp -d "${root}/.install.XXXXXX")"
trap 'rm -rf "${work}"' EXIT

echo "Downloading ${asset}"
curl -fL --retry 3 -o "${work}/${asset}" "${url}"
echo "${sha256}  ${work}/${asset}" | sha256sum --check --strict
unzip -q "${work}/${asset}" -d "${work}"
mv "${work}/ghidra_${version}_PUBLIC" "${install_dir}"
echo "Installed Ghidra ${version} at ${install_dir}"

# The volume outlives rebuilds; drop releases this script installed earlier.
for old in "${root}"/ghidra_*_PUBLIC; do
  if [[ "${old}" != "${install_dir}" && -f "${old}/Ghidra/application.properties" ]]; then
    rm -rf "${old}"
    echo "Removed superseded ${old}"
  fi
done
