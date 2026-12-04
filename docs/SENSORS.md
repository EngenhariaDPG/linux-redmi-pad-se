# Sensores: rotação e brilho automáticos

**Estado: implementado e não testado no aparelho.** A parte de software foi
montada e testada fora do tablet: o pacote compila com o patch, a extração
dos arquivos funciona com partições simuladas e os scripts passam no
shellcheck. A primeira execução num xun real é o teste que falta. Para isso
existe `xun-sensors diag`.

## Por que a tela não girava

No xun, o acelerômetro (MiraMEMS **mir3da**) e o sensor de luz não ficam num
barramento I²C do processador. Eles são lidos pelo **Sensor Core (SSC)**, que
roda dentro do **ADSP**, o mesmo DSP que já cuida do áudio neste port. Por
isso não existe driver IIO no kernel para eles. O caminho é o mesmo que já
funciona em aparelhos com o SoC irmão SM6115 (Lenovo TB-J606F, Galaxy Tab A7,
F(x)tec Pro1-X):

```
mir3da ── SSC (ADSP) ──QRTR/QMI── libssc ── iio-sensor-proxy ──D-Bus── GNOME
                ▲
                └── FastRPC (/dev/fastrpc-adsp) ── hexagonrpcd
                    entrega ao ADSP: libs do DSP, JSON dos sensores,
                    registro (persist), socinfo
```

| Parte | Situação |
| --- | --- |
| Kernel: `QCOM_FASTRPC`, `QCOM_PD_MAPPER` (tem o `msm/adsp/sensor_pd` do SM6225), nó `fastrpc` no ADSP | já presentes no port, nada mudou |
| `hexagonrpcd` | Alpine 0.4.0 **mais um patch** que entrega `sns_reg_version` (`build/sensors/hexagonrpcd`) |
| `libssc`, `iio-sensor-proxy` | pacotes do Alpine 3.24, sem mudanças |
| Arquivos do ADSP | tirados das partições Android do **próprio tablet** por `xun-sensors extract`, só leitura |
| Declarar o acelerômetro no SSC | `81-libssc-xiaomi-xun.rules` |
| Matriz de montagem (qual lado é "em pé") | `xun-sensors calibrate` grava `82-xun-accel-mount-matrix.rules` |
| Suspensão | `60-sensors.sh` para o sensor PD antes de dormir e o religa depois, porque no SM6115 o ADSP cai no resume com ele ativo |

O sensor de luz do xun é anunciado pela Xiaomi como "virtual". Se o SSC não
expuser um sensor de luz, o brilho automático continua indisponível, e isso
não afeta a rotação.

## Instalar num tablet que já roda o port

Não regrava nada e mantém seus dados. No tablet, como root e com Wi-Fi:

```sh
git clone https://github.com/EngenhariaDPG/redmi-pad-se-linux
cd redmi-pad-se-linux
sh build/sensors/install-on-tablet.sh
```

O script instala os pacotes e o hexagonrpcd do xun (baixado do release
`sensores` do fork), copia os arquivos e monta a árvore do ADSP em
`/usr/share/qcom/sm6225/Xiaomi/xun`. Depois liga os sensores. Na primeira vez
o ADSP pode levar até cerca de 2 minutos para reconstruir o registro.

Depois:

```sh
xun-sensors status       # tudo ok?
monitor-sensor --accel   # gire o tablet e veja a orientação mudar
xun-sensors calibrate    # acerta para que lado a tela gira (~2 min)
```

O `calibrate` pede duas posições: primeiro **em pé, em retrato**, depois
**com a borda esquerda para cima**. Ele testa as 8 matrizes possíveis e fica
com a única que lê `normal` e `left-up`. A matriz encontrada é impressa no
fim. Mande ela para eu colocar como padrão no port.

## Se der errado

| Sintoma | O que fazer |
| --- | --- |
| Som parou / `dmesg` mostra `crash detected in a400000` | O próprio `xun-sensors` detecta 2 quedas do ADSP, para tudo e cria `/var/lib/xun/sensors-disabled`. Reinicie o tablet para o áudio voltar. |
| Quer tentar de novo depois de uma queda | `xun-sensors start --force` |
| Testar com o "root PD" também | `XUN_SENSORS_ROOTPD=1` em `/etc/xun/sensors.conf`, depois `xun-sensors restart` |
| Desligar os sensores de vez | `XUN_SENSORS=0` em `/etc/xun/sensors.conf` |
| `árvore INCOMPLETA` no status | algum arquivo não foi achado nas partições; o `diag` mostra qual |
| Refazer a árvore | `xun-sensors extract --force` |

Em qualquer caso, rode `xun-sensors diag` e envie o
`/root/xun-sensors-diag-*.tar.gz`. Ele reúne `dmesg`, estado dos remoteprocs,
árvore do ADSP, serviços, `udevadm info` do FastRPC e a saída do
`monitor-sensor`.

## Arquivos

| Caminho | O que é |
| --- | --- |
| `build/sensors/hexagonrpcd/` | APKBUILD + patch `sns_reg_version` (do j606f-postmarketos, MIT) |
| `build/sensors/build-hexagonrpcd.sh` | compila os `.apk` num contêiner Alpine aarch64 |
| `build/sensors/install-on-tablet.sh` | instalação/atualização no tablet já instalado |
| `build/device/usr/bin/xun-sensors` | extract / start / stop / status / calibrate / diag |
| `build/device/etc/local.d/65-sensors.start` | sobe os sensores no boot (em segundo plano) |
| `build/device/usr/libexec/elogind/system-sleep/60-sensors.sh` | para/religa na suspensão |
| `build/device/etc/udev/rules.d/81-libssc-xiaomi-xun.rules` | declara `ssc-accel` no `/dev/fastrpc-adsp` |
| `build/device/etc/conf.d/hexagonrpcd-adsp-*` | `-R` para a árvore do tablet |
| `build/device/etc/xun/sensors.conf` | liga/desliga, root PD, caminho da árvore |
| `.github/workflows/sensors.yml` | compila e publica os `.apk` no release `sensores` |

Os pacotes de `pmaports/` ainda não foram atualizados com isto. A imagem
gerada por `make-install-image.sh` já inclui tudo.

## Referências

- Lenovo TB-J606F (SM6115): `kruzeman/j606f-postmarketos`, `docs/notes/sensors.md`. Origem do patch e do layout da árvore.
- Samsung Galaxy Tab A7 (SM6115): `limonabisi/pmaports-gta4l`. Problema do ADSP no resume.
- `linux-msm/hexagonrpc` (`hexagonrpcd/rpcd_builder.c`): caminhos virtuais que o ADSP pede.
- `iio-sensor-proxy` 3.9: `data/80-iio-sensor-proxy.rules`, `src/drv-ssc-accel.c`.
