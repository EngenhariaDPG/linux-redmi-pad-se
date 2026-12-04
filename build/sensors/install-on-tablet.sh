#!/bin/sh
# Instala (ou atualiza) o suporte a sensores num Redmi Pad SE que JÁ roda o
# Linux deste port. Não regrava nenhuma partição e não mexe nos seus dados.
#
# No tablet, como root, com Wi-Fi conectado:
#
#   git clone https://github.com/EngenhariaDPG/linux-redmi-pad-se
#   cd linux-redmi-pad-se && sh build/sensors/install-on-tablet.sh
#
# Ou do PC, pelo cabo USB (o tablet responde em 172.16.42.1):
#
#   scp -r build root@172.16.42.1:/tmp/xun-build
#   ssh root@172.16.42.1 sh /tmp/xun-build/sensors/install-on-tablet.sh
#
# O que faz:
#   1. instala libssc, iio-sensor-proxy, lpunpack etc. do repositório Alpine
#   2. instala o hexagonrpcd com o patch do xun: usa os .apk de build/out/apk
#      se existirem; senão baixa do release "sensores" do fork no GitHub
#   3. copia os arquivos do port (xun-sensors, regras udev, conf.d, hooks)
#   4. monta a árvore de arquivos do ADSP lendo as partições do Android
#   5. liga os sensores (e da próxima vez, sozinho no boot)
set -eu
HERE=$(cd "$(dirname "$0")" && pwd)       # build/sensors
BUILD=$(dirname "$HERE")                   # build
REPO=${XUN_REPO:-EngenhariaDPG/linux-redmi-pad-se}
RELEASE_TAG=${XUN_RELEASE_TAG:-sensores}

[ "$(id -u)" = 0 ] || { echo "rode como root"; exit 1; }
grep -q "xiaomi,xun" /proc/device-tree/compatible 2>/dev/null ||
	{ echo "isto não é um Redmi Pad SE (xiaomi,xun) rodando o port"; exit 1; }

echo "== 1/5 pacotes do Alpine"
apk update
apk add libssc iio-sensor-proxy iio-sensor-proxy-openrc \
	hexagonrpcd-openrc android-tools-lpunpack glib

echo "== 2/5 hexagonrpcd do xun (com sns_reg_version)"
APKDIR=$(mktemp -d)
trap 'rm -rf "$APKDIR"' EXIT
for f in $(find "$BUILD/out/apk" -name 'hexagonrpcd-*0.4.0-r50.apk' \
	! -name '*-doc-*' 2>/dev/null); do
	cp "$f" "$APKDIR/"
done
if [ -z "$(ls -A "$APKDIR")" ]; then
	echo "baixando do release '$RELEASE_TAG' de $REPO"
	for p in hexagonrpcd hexagonrpcd-openrc hexagonrpcd-udev; do
		curl -fL -o "$APKDIR/$p-0.4.0-r50.apk" \
			"https://github.com/$REPO/releases/download/$RELEASE_TAG/$p-0.4.0-r50.apk"
	done
fi
apk add --allow-untrusted "$APKDIR"/*.apk

echo "== 3/5 arquivos do port"
# Só os arquivos dos sensores; o resto do build/device fica como está.
# sensors.conf é preservado se você já o editou.
D=$BUILD/device
install -Dm755 "$D/usr/bin/xun-sensors" /usr/bin/xun-sensors
install -Dm755 "$D/etc/local.d/65-sensors.start" /etc/local.d/65-sensors.start
install -Dm755 "$D/usr/libexec/elogind/system-sleep/60-sensors.sh" \
	/usr/libexec/elogind/system-sleep/60-sensors.sh
install -Dm644 "$D/etc/udev/rules.d/81-libssc-xiaomi-xun.rules" \
	/etc/udev/rules.d/81-libssc-xiaomi-xun.rules
install -Dm644 "$D/etc/conf.d/hexagonrpcd-adsp-sensorspd" /etc/conf.d/hexagonrpcd-adsp-sensorspd
install -Dm644 "$D/etc/conf.d/hexagonrpcd-adsp-rootpd" /etc/conf.d/hexagonrpcd-adsp-rootpd
[ -e /etc/xun/sensors.conf ] || install -Dm644 "$D/etc/xun/sensors.conf" /etc/xun/sensors.conf

# Os serviços são iniciados pelo xun-sensors; tirar dos runlevels evita que
# o OpenRC suba o hexagonrpcd antes da árvore estar pronta.
for s in hexagonrpcd-adsp-sensorspd hexagonrpcd-adsp-rootpd hexagonrpcd-sdsp iio-sensor-proxy; do
	rc-update del "$s" default 2>/dev/null || true
done

udevadm control --reload
udevadm trigger --action=add --sysname-match='fastrpc-*'
udevadm settle --timeout=10

echo "== 4/5 árvore do ADSP (lendo dsp, persist e super do Android)"
xun-sensors extract || {
	echo "faltaram arquivos; veja /var/log/xun-sensors.log e rode: xun-sensors diag"
	exit 1
}

echo "== 5/5 iniciando (pode levar até 2 min na primeira vez)"
if xun-sensors start; then
	echo
	echo "Sensores no ar. Próximo passo: xun-sensors calibrate"
	echo "(acerta para que lado a tela gira; leva uns 2 minutos)"
else
	echo
	echo "Não subiu. Rode 'xun-sensors diag' e envie o .tar.gz gerado em /root."
	exit 1
fi
