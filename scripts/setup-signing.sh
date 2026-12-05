#!/bin/bash
# SPDX-License-Identifier: AGPL-3.0-only
# Creates a local code-signing certificate in the login keychain. Builds signed with it keep the
# same identity, so macOS keeps SKey's Accessibility permission after every rebuild.
# Remove it later in Keychain Access (login > My Certificates > "SKey Local Signing").
set -euo pipefail

name="${SKEY_SIGN_IDENTITY:-SKey Local Signing}"
keychain="$HOME/Library/Keychains/login.keychain-db"
if security find-certificate -c "$name" "$keychain" >/dev/null 2>&1; then
    printf 'The certificate "%s" already exists.\n' "$name"
    exit 0
fi

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
cat > "$work/cert.conf" <<EOF
[req]
distinguished_name = dn
x509_extensions = ext
prompt = no
[dn]
CN = $name
[ext]
basicConstraints = critical,CA:false
keyUsage = critical,digitalSignature
extendedKeyUsage = critical,codeSigning
EOF
# The system LibreSSL writes a PKCS#12 file that the macOS keychain can import.
/usr/bin/openssl req -x509 -newkey rsa:2048 -nodes -days 3650 -config "$work/cert.conf" \
    -keyout "$work/key.pem" -out "$work/cert.pem" 2>/dev/null
password="$(/usr/bin/openssl rand -hex 16)"
/usr/bin/openssl pkcs12 -export -inkey "$work/key.pem" -in "$work/cert.pem" -name "$name" \
    -out "$work/identity.p12" -passout "pass:$password"
security import "$work/identity.p12" -k "$keychain" -P "$password" -T /usr/bin/codesign >/dev/null
printf 'Created "%s". Run ./build.sh to sign SKey with it.\n' "$name"
