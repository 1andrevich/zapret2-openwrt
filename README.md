# zapret2-openwrt (OpenWrt snapshot düzeltmeli fork)

Zapret bir VPN değildir; DPI atlatma aracıdır.

Bu depo, [1andrevich/zapret2-openwrt](https://github.com/1andrevich/zapret2-openwrt) deposunun bir fork'udur.
Güncel upstream sürümünü (zapret2 **1.0.8**) temel alır ve OpenWrt **snapshot / 25.12+** sürümlerinde
LuCI servis butonlarının çalışmaması sorununu düzeltir.

## Bu fork'taki değişiklikler

### 1. LuCI servis butonları (Başlat / Durdur / Yeniden başlat / Etkinleştir)

Güncel snapshot LuCI'de `luci.setInitAction` ubus metodu kaldırıldı (`ubus -v list luci` yalnızca
`getInitList` gösteriyor), bu yüzden orijinal paketteki butonlar hiçbir şey yapmıyor.

- `tools.js`: Servis eylemleri artık önce procd'nin `rc.init` metoduyla çalıştırılıyor; o başarısız olursa
  eski `luci.setInitAction` deneniyor. Böylece hem eski hem yeni OpenWrt sürümlerinde çalışıyor.
- `acl.d/luci-app-zapret2.json`: Yazma yetkisine `rc.init` eklendi.

### 2. Paket dosya sahipliği (`nobody:nogroup`)

Upstream'in `.apk` paketleri `apk mkpkg` ile `fakeroot` olmadan oluşturuluyor. Bu yüzden dosyalar routerda
`nobody:nogroup` sahipliğiyle kuruluyor. Güncel procd, root'a ait olmayan init betiklerini `rc.init` ile
çalıştırmayı reddediyor (`Permission denied`), yani doğru çağrıyla bile butonlar çalışmıyor.

- `.github/build-zapret2.sh`, `.github/build-luci-zapret2.sh`: `apk mkpkg` artık `fakeroot` altında çalışıyor.
- `.github/control/postinst`: Kurulumda `/opt/zapret2`, `/etc/init.d/zapret2` ve hotplug betiğinin sahipliği
  `root:root` yapılıyor (yanlış sahiplikle kurulmuş eski sürümleri de düzeltir).

## Donanım flow offload (PPE) hakkında

zapret2'nin `FLOWOFFLOAD=hardware` modu, PPE donanım hızlandırmalı sürümlerle ek bir ayar gerekmeden çalışır.
Zyxel NBG7815 (Armor G5, `qualcommax/ipq807x`, qca-ppe sürücüsü) üzerinde test edildi:

- Bağlantının ilk paketleri (varsayılan: TCP 20 giden / 10 gelen, UDP 5 / 3) nfqws2'ye gider,
  sonrası zapret2'nin kendi `offload` flowtable'ı üzerinden PPE'ye devredilir.
- `/proc/net/nf_conntrack` içinde bu bağlantılar `[HW_OFFLOAD]` ve `mark=0x40000000` olarak görünür.
- `/sys/kernel/debug/3a000000.ppe/offload` sayaçları (`offloaded`, `live_entries`) ile doğrulanabilir.

Öneriler:
- LuCI → Ağ → Güvenlik duvarı altındaki sistem geneli "Flow offloading" seçeneğini **kapalı** tutun;
  offload'u zapret2 yönetsin (Zapret2 ayarlarında `FLOWOFFLOAD = hardware`).
- nfqws2'nin daha fazla paket görmesi gereken stratejilerde `NFQWS2_*_PKT_OUT/IN` değerlerini artırın;
  bu sınırdan sonraki paketler donanıma geçer ve artık nfqws2'ye ulaşmaz.

## Kurulum

Paketler bu deponun [Releases](https://github.com/ozgunokan/zapret2-openwrt/releases) sayfasında yayınlanır
(Actions → **build** → *Run workflow* ile oluşturulur). Paketler imzasız olduğu için `--allow-untrusted` gerekir.

### OpenWrt 25.12+ / snapshot (APK)
```sh
wget -O /tmp/zapret2.apk "https://github.com/ozgunokan/zapret2-openwrt/releases/latest/download/zapret2_$(. /etc/os-release; echo "$OPENWRT_ARCH").apk"
wget -O /tmp/luci-app-zapret2.apk https://github.com/ozgunokan/zapret2-openwrt/releases/latest/download/luci-app-zapret2.apk
apk add --allow-untrusted /tmp/zapret2.apk /tmp/luci-app-zapret2.apk
```

### OpenWrt 23.05 / 24.10 (opkg)
```sh
wget -O /tmp/zapret2.ipk "https://github.com/ozgunokan/zapret2-openwrt/releases/latest/download/zapret2_$(. /etc/os-release; echo "$OPENWRT_ARCH").ipk"
wget -O /tmp/luci-app-zapret2.ipk https://github.com/ozgunokan/zapret2-openwrt/releases/latest/download/luci-app-zapret2.ipk
opkg update
opkg install /tmp/zapret2.ipk /tmp/luci-app-zapret2.ipk
```

Servis kurulumda ve router açılışında otomatik başlar. Ayarlar: **LuCI → Servisler → Zapret2**.

### Upstream paketleri kurulu olan routerlar için hızlı düzeltme

Upstream 1.0.8 paketleri kuruluysa ve butonlar çalışmıyorsa, sahipliği düzeltmek `rc.init` hatasını giderir:
```sh
chown -R root:root /opt/zapret2 /www/luci-static/resources/view/zapret2
chown root:root /etc/init.d/zapret2 /etc/hotplug.d/iface/90-zapret2 /usr/share/rpcd/acl.d/luci-app-zapret2.json
/etc/init.d/rpcd restart
```
Ardından bu depodaki `tools.js` ve `luci-app-zapret2.json` dosyaları da yüklenmelidir (upstream LuCI hâlâ
`luci.setInitAction` kullanır).

## Kaynaklar

- zapret2: [bol-van/zapret2](https://github.com/bol-van/zapret2)
- OpenWrt paketleri: [1andrevich/zapret2-openwrt](https://github.com/1andrevich/zapret2-openwrt)
- LuCI uygulaması: [remittor/zapret-openwrt](https://github.com/remittor/zapret-openwrt)
