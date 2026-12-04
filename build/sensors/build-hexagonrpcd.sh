#!/bin/bash
# Compila o pacote hexagonrpcd com o patch do xun (ver hexagonrpcd/APKBUILD)
# dentro de um contêiner Alpine 3.24 aarch64 e deixa os .apk em
# build/out/apk/aarch64/.
#
#   ./build/sensors/build-hexagonrpcd.sh
#
# Requisitos no host: Docker com o handler binfmt qemu-aarch64 (registrado
# automaticamente aqui, igual ao make-install-image.sh). No GitHub Actions o
# workflow .github/workflows/sensors.yml chama este mesmo script.
#
# Os pacotes saem assinados com uma chave gerada na hora (build/out/apk/keys).
# No tablet eles são instalados com `apk add --allow-untrusted`, então a
# chave não precisa ser distribuída.
set -eu
cd "$(dirname "$0")/.."          # -> build/
BASE=$PWD
OUT=$BASE/out/apk
mkdir -p "$OUT"

# qemu-aarch64 para rodar o contêiner arm64 num host x86_64
if ! docker run --rm --platform linux/arm64 alpine:3.24 uname -m 2>/dev/null |
	grep -q aarch64; then
	echo "registrando o binfmt aarch64..."
	docker run --rm --privileged multiarch/qemu-user-static --reset -p yes
fi

# DOCKER_EXTRA_ARGS: argumentos extras para o `docker run` (rede, proxy).
# EXTRA_CA: certificado de CA adicional a confiar dentro do contêiner, para
# redes com proxy que re-assina TLS. Os dois são opcionais.
CA_ARGS=""
if [ -n "${EXTRA_CA:-}" ]; then
	CA_ARGS="-v $EXTRA_CA:/extra-ca.crt:ro"
fi

# Dentro do contêiner: usuário sem root (o abuild exige), chave temporária,
# checksum atualizado (o APKBUILD vem sem sha512sums) e build.
docker run --rm --platform linux/arm64 \
	-v "$BASE/sensors/hexagonrpcd:/src:ro" -v "$OUT:/out" \
	-e HOST_UID="$(id -u)" -e HOST_GID="$(id -g)" \
	$CA_ARGS ${DOCKER_EXTRA_ARGS:-} \
	alpine:3.24 /bin/sh -euc '
		[ -f /extra-ca.crt ] && cat /extra-ca.crt >>/etc/ssl/certs/ca-certificates.crt
		apk update >/dev/null
		apk add alpine-sdk sudo >/dev/null
		adduser -D builder && addgroup builder abuild
		echo "builder ALL=(ALL) NOPASSWD: ALL" >/etc/sudoers.d/builder
		mkdir -p /home/builder/pkg && cp -a /src/. /home/builder/pkg/
		chown -R builder:builder /home/builder/pkg /out
		su builder -c "
			set -eu
			abuild-keygen -a -n >/dev/null 2>&1
			sudo cp /home/builder/.abuild/*.rsa.pub /etc/apk/keys/
			cd /home/builder/pkg
			abuild checksum
			abuild -r -P /out
			mkdir -p /out/keys && cp /home/builder/.abuild/*.rsa.pub /out/keys/
			# guarda o APKBUILD com checksum, para conferência
			cp APKBUILD /out/APKBUILD.hexagonrpcd
		"
		chown -R "$HOST_UID:$HOST_GID" /out
	'
ls -l "$OUT"/*/aarch64/*.apk 2>/dev/null || ls -lR "$OUT"
