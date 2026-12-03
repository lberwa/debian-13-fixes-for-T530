# Debian 12 to Debian 13 upgrade fixes for T530

If you have a __Lenovo T530__ computer with __GNOME__, you may have some problems with your __Nvidia graphics card__ or with __suspend__. These patchers may fix your problems.

## Install

### All

Fixes all bugs from [Separate](#separate).

```bash
sudo bash ./install.sh
```



### Separate

If you get this output when you run `sudo apt upgrade`:

```apt-output
Building module(s).........(bad exit status: 2)
Failed command:
env NV_VERBOSE=1 make -j8 modules KERNEL_UNAME=6.12.107+deb13-amd64

Error! Bad return status for module build on kernel: 6.12.107+deb13-amd64 (x86_64)
Consult /var/lib/dkms/nvidia-legacy-390xx/390.157/build/make.log for more information.

Autoinstall on 6.12.107+deb13-amd64 succeeded for module(s) evdi.
Autoinstall on 6.12.107+deb13-amd64 failed for module(s) nvidia-legacy-390xx(10).

Error! One or more modules failed to install during autoinstall.
Refer to previous errors for more information.

run-parts: /etc/kernel/postinst.d/dkms exited with return code 1
dpkg: Fehler beim Bearbeiten des Paketes linux-image-6.12.107+deb13-amd64 (--configure):
 »installiertes post-installation-Skript des Paketes linux-image-6.12.107+deb13-amd64«-Unterprozess gab den Fehlerwert 1

python3-isoduration (20.11.0+git20211126.ae0bd61-2) wird eingerichtet ...
libpackagekit-glib2-18:amd64 (1.3.1-1+deb13u1) wird eingerichtet ...
liblxc-common (1:6.0.4-4+deb13u4) wird eingerichtet ...
Neue Version der Konfigurationsdatei /etc/apparmor.d/abstractions/lxc/container-base wird installiert.
Neue Version der Konfigurationsdatei /etc/apparmor.d/abstractions/lxc/start-container wird installiert.

Fehler traten auf beim Bearbeiten von:
 linux-image-6.12.107+deb13-amd64
 linux-image-amd64
 linux-headers-6.12.107+deb13-amd64
 linux-headers-amd64

E: Sub-process /usr/bin/dpkg returned an error code (1)
```

You can run:

```bash
sudo bash ./install.sh --nvidia-fix
```



________

If you have problems with DisplayLink, You can run:

```bash
sudo bash ./install.sh --displaylink
```



_____

If you have GPU drawing problems like this:

![./pictures/1.png](./pictures/1.png)

You can run:

```bash
sudo bash ./install.sh --cairo
```



_____________

If you have a problem with `systemctl suspend`, You can run:
~~sudo bash ./install.sh --suspend-fix~~

```bash
sudo apt install nvidia-suspend-common

sudo systemctl daemon-reload
```

## Uninstall

You can remove the GPU fix:

```bash
sudo bash ./install.sh --uninstall-cairo
```

And the suspend fix:

```bash
sudo bash ./install.sh --uninstall-suspend-fix
```



## License

See [LICENSE](./LICENSE).
