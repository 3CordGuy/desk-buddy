#!/bin/bash
# Makes a self-signed code-signing certificate called "Desk Buddy Local Signing" in your login keychain.
# build.sh signs the app with it when it is there. That gives the app the same identity every time it is
# built, so macOS remembers permissions you have given it (Accessibility, for Climb Inside Windows)
# instead of forgetting them at each rebuild. Without it, build.sh signs ad hoc, which works but forgets.
#
# It is only for building on your own Mac: it is not an Apple Developer ID, it does not make the app
# notarized, and other people still have to choose Open Anyway the first time. The certificate holds no
# personal details. To remove it: open Keychain Access, search for "Desk Buddy Local Signing", and delete
# the certificate and its private key.
set -euo pipefail

NAME="Desk Buddy Local Signing"
KEYCHAIN="$(security default-keychain -d user | sed -e 's/^ *"//' -e 's/"$//')"

if security find-identity -p codesigning "$KEYCHAIN" | grep -q "\"$NAME\""; then
  echo "\"$NAME\" is already in your keychain. Nothing to do."
  exit 0
fi

WORK="$(mktemp -d -t desk-buddy-cert)"
trap 'rm -rf "$WORK"' EXIT

cat > "$WORK/cert.conf" <<CONF
[req]
distinguished_name = dn
x509_extensions = ext
prompt = no
[dn]
CN = $NAME
[ext]
basicConstraints = critical, CA:false
keyUsage = critical, digitalSignature
extendedKeyUsage = critical, codeSigning
CONF

# a key and a certificate good for ten years
/usr/bin/openssl req -x509 -newkey rsa:2048 -nodes -days 3650 -config "$WORK/cert.conf" \
  -keyout "$WORK/key.pem" -out "$WORK/cert.pem" >/dev/null 2>&1

# The two travel into the keychain as one file, which has to have a password: a random one, used once
# here and thrown away with the temporary folder.
PASS="$(/usr/bin/openssl rand -hex 16)"
/usr/bin/openssl pkcs12 -export -inkey "$WORK/key.pem" -in "$WORK/cert.pem" -name "$NAME" \
  -out "$WORK/identity.p12" -passout "pass:$PASS" >/dev/null 2>&1
security import "$WORK/identity.p12" -k "$KEYCHAIN" -P "$PASS" -T /usr/bin/codesign >/dev/null

echo "Made \"$NAME\" in $KEYCHAIN."
echo "The first time build.sh signs with it, macOS may ask whether codesign may use the key:"
echo "enter your login password and choose Always Allow."
