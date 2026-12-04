# Linux no Redmi Pad SE — fork EngenhariaDPG

Fork do [port de xushengfeng](https://github.com/xushengfeng/redmi_pad_se_xun_linux)
(Alpine + GNOME 50, kernel mainline 7.2). O [README.md](README.md) original
descreve o que funciona. Este fork acrescenta:

| O quê | Estado |
| --- | --- |
| **Rotação/brilho automáticos** pelos sensores do ADSP ([docs/SENSORS.md](docs/SENSORS.md)) | implementado, **falta testar no aparelho** |
| **Firmware tirado da ROM oficial** (`build/firmware-from-rom.sh`): instalar sem root e sem dump | testado com ROM simulada |
| **Imagem pronta pelo GitHub Actions** (`.github/workflows/image.yml`) | ainda não rodou de ponta a ponta |
| **Português do Brasil**: idioma pt_BR, fuso de São Paulo, teclado ABNT2, sem o pinyin (`build/set-locale.sh`) | testado no rootfs, falta testar no aparelho |

## Instalação (uma vez só)

> ⚠️ A instalação **apaga a partição `userdata`**, ou seja, todos os dados do
> Android. O Android continua no slot A, mas **não volte para ele depois de
> instalar o Linux**: sem os próprios dados, ele pode formatar a `userdata`,
> e é lá que o Linux mora.

1. **Desbloqueie o bootloader** pelo processo oficial da Xiaomi, que tem
   tempo de espera.
2. **Veja a versão do HyperOS** em Configurações > Sobre o tablet. Pegue o
   link `.tgz` da **ROM fastboot oficial dessa mesma versão** para o `xun`.
   Guarde a ROM também: com ela você restaura o Android se precisar.
3. **Crie uma chave SSH** no PC. No PowerShell: `ssh-keygen -t ed25519`.
   Copie o conteúdo de `~/.ssh/id_ed25519.pub`.
4. No GitHub do fork, vá em **Actions > Imagem de instalação > Run
   workflow**. Cole o link da ROM e a chave pública. Leva de 2 a 4 horas.
5. Baixe o artefato `xun-imagens` (ele fica disponível só 2 dias, porque
   contém firmware da Xiaomi). Descompacte o `.xz` com 7-Zip.
6. Com o tablet em fastboot (**power + volume-baixo**):

```sh
fastboot flash boot_b boot-xun.img
fastboot flash userdata xun-install.img.sparse
fastboot --set-active=b
fastboot reboot
```

O primeiro boot leva de 60 a 70 s até o GNOME. Usuário `xun`, senha `xun`.
**Troque a senha** (`passwd`). Pelo cabo USB, o tablet responde em
`172.16.42.1`: `ssh root@172.16.42.1`.

## Atualizações (sem regravar nada)

Depois de instalado, tudo se atualiza com o Linux rodando, e seus dados
ficam preservados:

| O quê | Como |
| --- | --- |
| Sensores | no tablet: `git pull && sh build/sensors/install-on-tablet.sh` |
| Idioma/teclado (tablet instalado com a imagem chinesa) | no tablet: `sh build/set-locale.sh` e depois `./build/deploy-rootfs.sh`; reinicie |
| Pacotes do Alpine | `apk update && apk upgrade` |
| Kernel/drivers | `./build/deploy-boot.sh out/boot-xun.img`, que guarda o boot anterior para voltar ([docs/UPDATES.md](docs/UPDATES.md)) |
| Arquivos do port | `./build/deploy-rootfs.sh` no tablet |

## Para restaurar o Android

```sh
fastboot --set-active=a
fastboot reboot
```

Se o Android não iniciar por causa da `userdata`, regrave a ROM oficial com
o `flash_all.bat` (**apaga o Linux**).
