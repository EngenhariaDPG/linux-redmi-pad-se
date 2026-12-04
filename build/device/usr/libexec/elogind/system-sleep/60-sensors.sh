#!/bin/sh
# Para os sensores antes da suspensão e os religa depois.
#
# Em tablets com o SoC irmão (SM6115) o ADSP cai ao voltar da suspensão
# quando o sensor PD está em uso, e a queda leva junto o áudio. Por isso o
# hexagonrpcd e o iio-sensor-proxy são parados no "pre" e reiniciados no
# "post" — só se estavam rodando antes de dormir.
FLAG=/run/xun-sensors.suspended
case "$1" in
pre)
	if [ -e /run/xun-sensors.running ]; then
		touch "$FLAG"
		/usr/bin/xun-sensors stop
	fi
	;;
post)
	if [ -e "$FLAG" ]; then
		rm -f "$FLAG"
		# em segundo plano: a espera pelo acelerômetro não pode segurar o resume
		( /usr/bin/xun-sensors start >/dev/null 2>&1 & )
	fi
	;;
esac
exit 0
