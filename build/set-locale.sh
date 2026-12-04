#!/bin/sh
# Define idioma, fuso horário e layout de teclado do sistema.
#
#   ./build/set-locale.sh [ROOT] [LOCALE] [FUSO] [LAYOUT]
#
# Padrões deste fork: pt_BR.UTF-8, America/Sao_Paulo, teclado "br" (ABNT2).
# O port original vinha em chinês (zh_CN, Asia/Shanghai, libpinyin).
#
# Usado em dois lugares, para não duplicar a lógica:
#   - install-image-inner.sh, com ROOT=<rootfs da imagem>
#   - no tablet já instalado, como root, com ROOT=/ (ou sem argumentos):
#       sh build/set-locale.sh
#     e depois reinicie a sessão (ou o tablet).
#
# Para outro idioma, ex. inglês dos EUA:
#   sh build/set-locale.sh / en_US.UTF-8 America/New_York us
set -eu
ROOT=${1:-/}
LOC=${2:-pt_BR.UTF-8}
TZ_NAME=${3:-America/Sao_Paulo}
LAYOUT=${4:-br}
ROOT=${ROOT%/}                 # "/" vira "", para os caminhos abaixo
LANG_SHORT=${LOC%%.*}          # pt_BR
LANG_BASE=${LANG_SHORT%%_*}    # pt

# Idioma do sistema: lido pelo wrapper do gnome-session (build/device/usr/bin)
# e pelos shells de login.
cat >"$ROOT/etc/locale.conf" <<EOF
LANG=$LOC
LC_ALL=$LOC
LANGUAGE=$LANG_SHORT:$LANG_BASE
EOF
cat >"$ROOT/etc/environment" <<EOF
LANG=$LOC
LC_ALL=$LOC
EOF

# Fuso horário
if [ -e "$ROOT/usr/share/zoneinfo/$TZ_NAME" ]; then
	ln -sf "/usr/share/zoneinfo/$TZ_NAME" "$ROOT/etc/localtime"
	echo "$TZ_NAME" >"$ROOT/etc/timezone"
else
	echo "aviso: fuso $TZ_NAME não encontrado (pacote tzdata?)" >&2
fi

# Teclado padrão do GNOME (banco dconf do sistema, ver 00-xun). O arquivo
# 10-locale tem prioridade sobre 00-xun por ordem alfabética.
mkdir -p "$ROOT/etc/dconf/db/local.d"
cat >"$ROOT/etc/dconf/db/local.d/10-locale" <<EOF
# Gerado por build/set-locale.sh: teclado padrão "$LAYOUT"
[org/gnome/desktop/input-sources]
sources=[('xkb', '$LAYOUT')]
mru-sources=[('xkb', '$LAYOUT')]
EOF

# Idioma do usuário xun no AccountsService (o GDM usa isso no login)
ACC=$ROOT/var/lib/AccountsService/users/xun
if [ -f "$ACC" ]; then
	if grep -q '^Language=' "$ACC"; then
		sed -i "s/^Language=.*/Language=$LOC/" "$ACC"
	else
		sed -i "/^\[User\]/a Language=$LOC" "$ACC"
	fi
fi

# No sistema rodando: recompila o dconf e acerta o teclado da sessão atual
if [ -z "$ROOT" ]; then
	command -v dconf >/dev/null && dconf update
	# As configurações do usuário vencem as do sistema; troca só se ainda
	# estiver com o padrão antigo (pinyin), para não desfazer escolha sua.
	if id xun >/dev/null 2>&1 && command -v gsettings >/dev/null; then
		su xun -s /bin/sh -c "
			cur=\$(dbus-run-session gsettings get org.gnome.desktop.input-sources sources 2>/dev/null)
			case \"\$cur\" in *libpinyin*|'')
				dbus-run-session gsettings set org.gnome.desktop.input-sources sources \"[('xkb', '$LAYOUT')]\"
				dbus-run-session gsettings set org.gnome.desktop.input-sources mru-sources \"[('xkb', '$LAYOUT')]\" ;;
			esac" 2>/dev/null || true
	fi
	echo "idioma $LOC, fuso $TZ_NAME, teclado $LAYOUT. Reinicie para aplicar."
fi
