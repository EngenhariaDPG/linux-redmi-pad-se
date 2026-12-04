#!/bin/sh
# Monta build/firmware/ a partir da ROM fastboot OFICIAL da Xiaomi, sem
# precisar de root nem de dump do tablet.
#
#   ./build/firmware-from-rom.sh <rom.tgz | pasta images/ extraída>
#
# Use a ROM da MESMA versão do HyperOS que está no seu tablet (Configurações
# > Sobre o tablet). O ADSP e o modem precisam casar com o resto do Android
# que continua no slot A — inclusive para os sensores (docs/SENSORS.md).
#
# Roda num Alpine (o workflow do GitHub usa um contêiner alpine:3.24); as
# ferramentas que faltarem são instaladas com apk. Nada é montado: FAT é
# lido com mtools, ext4 com debugfs e erofs com fsck.erofs, então não precisa
# de root nem de módulos do kernel. Precisa de ~16 GB livres (super.img cru).
#
# De onde vem cada arquivo (mesma tabela do docs/BUILD.md, seção 2):
#   images/NON-HLOS.bin (FAT)  image/adsp.*, modem.*, wlanmdsp.mbn, bdwlan*, bd84*
#                              -> firmware/qcom/sm6225/xiaomi/xun/
#   images/BTFM.bin (FAT)      image/cmbtfw13.tlv, cmnv13.bin
#                              -> firmware/qca/crbtfw13.tlv, crnv13.bin
#   images/super.img           vendor_a: firmware/focaltech_ts_fw_*ft8203*.bin
#                              -> firmware/
#   firmware-xiaomi-spes       qcom/sm6225/XIAOMI/SPES/a610_zap.*, a630_sqe.fw
#   (postmarketOS, git)        -> firmware/qcom/
# O SM6225-Xun-tplg.bin não vem da ROM: é gerado pelo build/mktplg.sh.
set -eu
ROM=${1:?uso: $0 <rom.tgz | pasta images/>}
BUILD=$(cd "$(dirname "$0")" && pwd)
FW=$BUILD/firmware
XUN=$FW/qcom/sm6225/xiaomi/xun
SPES_REPO=${SPES_REPO:-https://gitlab.postmarketos.org/sm6225-mainline/firmwares/firmware-xiaomi-spes.git}
WORK=${WORK:-$BUILD/work/rom}

need() {	# instala no Alpine o que faltar
	command -v apk >/dev/null || return 0
	apk add --no-cache "$@" >/dev/null
}
need android-tools-lpunpack android-tools-simg2img \
	erofs-utils e2fsprogs e2fsprogs-extra mtools git tar gzip

mkdir -p "$WORK" "$XUN" "$FW/qca"

# fatcp <imagem FAT> <pasta na imagem> <destino> <padrão>...: copia da imagem
# FAT os arquivos cujo nome casa com algum padrão (sem montar nada)
fatcp() {
	img=$1 dir=$2 dst=$3
	shift 3
	for name in $(mdir -b -i "$img" "::$dir" 2>/dev/null | sed 's|.*/||'); do
		for pat in "$@"; do
			# shellcheck disable=SC2254
			case "$name" in $pat)
				mcopy -n -o -i "$img" "::$dir/$name" "$dst/" ;;
			esac
		done
	done
}

# --- 1. só as imagens necessárias, sem extrair a ROM inteira -------------
if [ -d "$ROM" ]; then
	# pasta images/ já extraída: usa direto, sem copiar
	IMG=$(cd "$ROM" && pwd)
else
	IMG=$WORK/images
	mkdir -p "$IMG"
	echo "extraindo NON-HLOS.bin, BTFM.bin e super.img de $ROM"
	tar -xzf "$ROM" -C "$IMG" --strip-components=2 --wildcards \
		'*/images/NON-HLOS.bin' '*/images/BTFM.bin' '*/images/super.img'
fi
for f in NON-HLOS.bin BTFM.bin super.img; do
	[ -s "$IMG/$f" ] || { echo "faltou images/$f na ROM" >&2; exit 1; }
done

# --- 2. modem / ADSP / Wi-Fi ---------------------------------------------
fatcp "$IMG/NON-HLOS.bin" image "$XUN" 'adsp.*' 'modem.*' wlanmdsp.mbn \
	'bdwlan*' 'bd84*'
ls "$XUN"/adsp.mdt "$XUN"/modem.mdt "$XUN"/wlanmdsp.mbn >/dev/null

# --- 3. Bluetooth (nomes "cr" que o driver mainline pede) -----------------
mcopy -n -o -i "$IMG/BTFM.bin" ::image/cmbtfw13.tlv "$FW/qca/crbtfw13.tlv"
mcopy -n -o -i "$IMG/BTFM.bin" ::image/cmnv13.bin "$FW/qca/crnv13.bin"

# --- 4. touch, do vendor_a dentro do super --------------------------------
SUPER=$IMG/super.img
# a ROM traz o super "sparse"; o lpunpack quer a imagem crua
if [ "$(od -An -tx1 -N4 "$SUPER" | tr -d ' \n')" = "3aff26ed" ]; then
	echo "convertendo super.img sparse -> raw"
	simg2img "$SUPER" "$WORK/super.raw"
	SUPER=$WORK/super.raw
fi
lpunpack -p vendor_a "$SUPER" "$WORK"
[ "$SUPER" = "$WORK/super.raw" ] && rm -f "$WORK/super.raw"
VENDOR=$WORK/vendor_a.img
OUTV=$WORK/vendor
rm -rf "$OUTV" && mkdir -p "$OUTV"
# ext4 (magic 0xEF53 no offset 1080) -> debugfs; senão erofs -> fsck.erofs
if [ "$(od -An -tx1 -j1080 -N2 "$VENDOR" | tr -d ' \n')" = "53ef" ]; then
	debugfs -R "rdump /firmware $OUTV" "$VENDOR" >/dev/null 2>&1
else
	fsck.erofs --extract="$OUTV" "$VENDOR" >/dev/null
fi
n=0
for f in $(find "$OUTV" -name 'focaltech_ts_fw_*ft8203*.bin' 2>/dev/null); do
	cp "$f" "$FW/"
	n=$((n + 1))
done
rm -rf "$VENDOR" "$OUTV"
[ $n -gt 0 ] || echo "aviso: firmware do touch FT8203 não encontrado no vendor" >&2

# --- 5. GPU (Adreno 610), do pacote do irmão SM6225 ----------------------
SPES=$WORK/firmware-xiaomi-spes
[ -d "$SPES" ] || git clone -q --depth 1 "$SPES_REPO" "$SPES"
cp "$SPES"/qcom/sm6225/XIAOMI/SPES/a610_zap.mdt \
	"$SPES"/qcom/sm6225/XIAOMI/SPES/a610_zap.b0? \
	"$SPES"/qcom/sm6225/XIAOMI/SPES/a630_sqe.fw "$FW/qcom/"

echo "firmware pronto em $FW:"
find "$FW" -type f | sed "s|^$FW/|  |" | sort
