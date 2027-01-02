# HiH OpenWrt Packages Feed

自建 OpenWrt 软件包仓库的签名软件源。

## 使用方法

OpenWrt 25.12 及以上（apk v3）：

```bash
wget -O /etc/apk/keys/hih.pub https://h-i-h.github.io/Openwrt-Packages-HiH/hih-key.pub
echo "https://h-i-h.github.io/Openwrt-Packages-HiH/x86_64/packages.adb" >> /etc/apk/repositories
apk update
apk add honk
```

## 公钥指纹

`fe376556ffbd39863d80de05d4b91f03db032b3f9a791a221d739045e44fc0c5`

## 项目主页

https://github.com/H-i-H/Openwrt-Packages-HiH
