# pfSense'i Windows'ta VirtualBox'a Kurma Rehberi

pfSense CE (Community Edition), FreeBSD tabanlı açık kaynak bir güvenlik duvarı /
yönlendirici (router) işletim sistemidir. Bu rehber, pfSense'i Windows üzerinde
**Oracle VirtualBox**'a bir sanal makine (VM) olarak kurup temel WAN/LAN
yapılandırmasını ve web arayüzüne erişimi anlatır — bir ev laboratuvarı (home
lab) için.

> Bu, yalnızca **kendi ağında / laboratuvarında** denemen için bir öğrenme
> rehberidir. Başkasının ağına izinsiz dokunma.

---

## İçindekiler
1. [Gereksinimler](#1-gereksinimler)
2. [pfSense ISO'sunu indir](#2-pfsense-isosunu-indir)
3. [VirtualBox'ı kur](#3-virtualboxı-kur)
4. [Ağ modelini anla (WAN / LAN)](#4-ağ-modelini-anla-wan--lan)
5. [Sanal makineyi oluştur](#5-sanal-makineyi-oluştur)
6. [VM ağ adaptörlerini ayarla](#6-vm-ağ-adaptörlerini-ayarla)
7. [pfSense'i yükle](#7-pfsensei-yükle)
8. [İlk konsol yapılandırması](#8-ilk-konsol-yapılandırması)
9. [Web arayüzüne (webGUI) eriş](#9-web-arayüzüne-webgui-eriş)
10. [İlk kurulum sihirbazı](#10-ilk-kurulum-sihirbazı)
11. [Doğrulama ve test](#11-doğrulama-ve-test)
12. [Snapshot ve bakım](#12-snapshot-ve-bakım)
13. [Sık karşılaşılan sorunlar](#13-sık-karşılaşılan-sorunlar)
14. [Sonraki adımlar](#14-sonraki-adımlar)

---

## 1. Gereksinimler

| Bileşen | Minimum | Önerilen |
|---|---|---|
| RAM (host) | 4 GB | 8 GB+ |
| VM'e ayrılacak RAM | 1 GB | 2 GB |
| VM disk | 8 GB | 16 GB+ |
| CPU | 1 vCPU | 2 vCPU |
| Windows | 10/11 64-bit | 10/11 64-bit |

- Donanım sanallaştırma (Intel **VT-x** / AMD **AMD-V**) BIOS/UEFI'de açık olmalı.
- Windows'ta **Hyper-V / WSL2 / "Virtual Machine Platform"** açıksa VirtualBox
  çakışabilir → bkz. [Sorunlar](#13-sık-karşılaşılan-sorunlar).

---

## 2. pfSense ISO'sunu indir

1. Resmi sayfa: <https://www.pfsense.org/download/>
2. Seçimler:
   - **Architecture:** AMD64 (64-bit)
   - **Installer:** **ISO** (USB memstick değil)
   - En yakın mirror'ı seç ve `.iso.gz` dosyasını indir.
3. `.gz` arşivini aç (Windows'ta [7-Zip](https://www.7-zip.org/) ile) → elinde
   `pfSense-CE-<sürüm>-amd64.iso` kalsın.
4. **İndirmeyi doğrula** (önerilir): sayfadaki SHA256 ile karşılaştır:
   ```powershell
   Get-FileHash .\pfSense-CE-*-amd64.iso -Algorithm SHA256
   ```
   Çıktıyı pfSense sitesindeki hash ile birebir eşleştir.

---

## 3. VirtualBox'ı kur

1. <https://www.virtualbox.org/wiki/Downloads> → **Windows hosts** paketini indir, kur.
2. (İsteğe bağlı) **Extension Pack**'i de kur — bu rehber için şart değil.
3. Kurulum sırasında ağ arayüzleri kısa süre resetlenir; bu normaldir.

---

## 4. Ağ modelini anla (WAN / LAN)

pfSense bir router'dır: en az **iki** ağ arayüzü ister.

| Arayüz | Rol | VirtualBox modu | Ne işe yarar |
|---|---|---|---|
| **WAN** (em0) | Dış / internet tarafı | **NAT** | Host üzerinden internete çıkış |
| **LAN** (em1) | İç / korunan taraf | **Internal Network** (veya Host-Only) | Arkasındaki test VM'leri bu ağa bağlanır |

**Neden böyle:**
- **NAT (WAN):** pfSense internete host'un bağlantısı üzerinden çıkar. En kolay,
  en güvenli başlangıç.
- **Internal Network (LAN):** Sadece aynı iç ağa atanmış VM'ler birbirini görür;
  host'tan ve dışarıdan izoledir. Arkasına kuracağın "istemci" VM'leri buraya bağlarsın.
  - *Alternatif:* LAN'ı **Host-Only** yaparsan, Windows host'un da bu ağda bir IP'si
    olur ve pfSense webGUI'ye doğrudan host tarayıcısından erişebilirsin (bir istemci
    VM açmadan). Hızlı test için pratik.

> Bu rehber: **WAN = NAT**, **LAN = Host-Only** (host'tan webGUI erişimi için en kolayı).
> İzolasyon istiyorsan LAN'ı Internal Network yap ve webGUI'ye bir istemci VM'den eriş.

---

## 5. Sanal makineyi oluştur

VirtualBox Manager → **New (Yeni)**:

1. **Name:** `pfSense`
2. **Type:** BSD
3. **Version:** FreeBSD (64-bit)
4. **ISO Image:** indirdiğin pfSense ISO'sunu seç (Skip/İleri — pfSense
   unattended desteklemez, elle kuracağız).
5. **Memory:** 2048 MB
6. **Processors:** 2
7. **Hard disk:** "Create a virtual hard disk now" → **VDI**, dinamik,
   **16 GB**.
8. **Finish**.

---

## 6. VM ağ adaptörlerini ayarla

VM seçiliyken → **Settings → Network**:

**Adapter 1 (WAN):**
- ☑ Enable Network Adapter
- Attached to: **NAT**
- Advanced → Adapter Type: **Intel PRO/1000 MT Desktop (82540EM)** (pfSense `em`
  sürücüsüyle sorunsuz çalışır)

**Adapter 2 (LAN):**
- ☑ Enable Network Adapter
- Attached to: **Host-Only Adapter**
  - Host-Only ağ yoksa: VirtualBox → **Tools → Network → Host-only Networks →
    Create** ile bir tane oluştur (örn. `VirtualBox Host-Only Ethernet Adapter`,
    DHCP'si kapalı, 192.168.56.0/24 tipiktir).
- Advanced → Adapter Type: **Intel PRO/1000 MT Desktop (82540EM)**

> **Adaptör sırası önemli:** pfSense yüklerken Adapter 1 → `em0` (WAN),
> Adapter 2 → `em1` (LAN) olarak görünür. Karışırsa konsoldan yeniden atayabilirsin.

**Settings → System → Boot Order:** Optical (ISO) en üstte olsun (ilk kurulumda).

---

## 7. pfSense'i yükle

1. VM'i **Start** et. ISO'dan boot eder.
2. Açılış menüsünde varsayılanla (Boot Multi/Single user) devam — birkaç saniye bekle.
3. **Copyright/Lisans:** `Accept`.
4. **Welcome** ekranı: **Install** seçili → Enter.
5. **Disk/ZFS:** Varsayılan **Auto (ZFS)** → `OK`.
   - ZFS Configuration: **stripe** (tek disk) → seç.
   - Disk olarak `ada0` (16 GB sanal disk) → **Space** ile işaretle → `OK`.
   - "Son uyarı, disk silinecek" → **YES** (bu boş sanal disk, sorun yok).
6. Kurulum dosyaları kopyalanır (1-2 dk).
7. Bittiğinde **Reboot** seçeneğini seçme — önce **ISO'yu çıkar**:
   - VM penceresi → **Devices → Optical Drives → Remove disk from virtual drive**
     (gerekiyorsa "Force Unmount").
   - Sonra reboot. (Çıkarmazsan tekrar kuruluma boot eder.)

---

## 8. İlk konsol yapılandırması

Yeniden başlayınca pfSense konsol menüsü gelir ve arayüzleri sorabilir:

1. **Should VLANs be set up now?** → `n` (hayır).
2. **Enter the WAN interface name:** `em0`
3. **Enter the LAN interface name:** `em1`
4. Boş bırakılan diğerleri → Enter.
5. **Do you want to proceed?** → `y`.

Birkaç saniye sonra ana menü ve atanan IP'ler görünür. Tipik varsayılan:

```
WAN (em0) -> v4/DHCP4: 10.0.2.15/24   (NAT'tan DHCP ile)
LAN (em1) -> v4: 192.168.1.1/24       (pfSense varsayılan LAN IP'si)
```

> **Host-Only LAN kullanıyorsan:** Host-Only ağın 192.168.56.0/24 ise, LAN IP'si
> ile aynı subnet'te olmayabilir. İki seçenek:
> - **(a)** pfSense LAN IP'sini Host-Only subnet'ine taşı: konsol menüsü **2)
>   Set interface(s) IP address → LAN** → IP `192.168.56.1/24`, DHCP'yi aç
>   (örn. 192.168.56.100–200). Sonra Windows host'un Host-Only adaptörü bu
>   aralıktan/elle bir IP alır.
> - **(b)** Daha kolay: Windows'un "VirtualBox Host-Only" adaptörüne manuel
>   `192.168.1.10 / 255.255.255.0` ver, pfSense LAN'ı varsayılan `192.168.1.1`
>   kalsın. Böylece host `https://192.168.1.1`'e erişir.

Konsol menüsünden sık kullanılanlar:
- `2` Set interface IP / DHCP
- `8` Shell (ileri düzey)
- `5` Reboot, `6` Halt

---

## 9. Web arayüzüne (webGUI) eriş

1. LAN ağındaki bir makineden (Windows host — Host-Only ise, veya LAN'daki bir
   istemci VM) tarayıcıyı aç.
2. Adres: **`https://192.168.1.1`** (yukarıda LAN IP'sini değiştirdiysen ona göre).
3. Sertifika uyarısını geç (pfSense kendi self-signed sertifikasını kullanır — lab'da normal).
4. Giriş:
   - **Kullanıcı:** `admin`
   - **Parola:** `pfsense`

> **webGUI açılmıyorsa:** host'un LAN subnet'inde geçerli bir IP'si olduğundan ve
> pfSense LAN IP'sine `ping` attığından emin ol. Bkz. [Sorunlar](#13-sık-karşılaşılan-sorunlar).

---

## 10. İlk kurulum sihirbazı

İlk girişte **Setup Wizard** açılır:

1. **Next** → (isteğe bağlı Netgate hesabı ekranını geç).
2. **General Information:**
   - Hostname: `pfsense`, Domain: `home.lab`
   - DNS: boş bırakılabilir (WAN DHCP sağlar) veya `1.1.1.1` / `8.8.8.8`.
3. **Time Server / Timezone:** `Europe/Istanbul`.
4. **WAN interface:** Varsayılan **DHCP** (NAT ile çalışır). "Block RFC1918 /
   bogon" seçeneklerini lab'da **kapatabilirsin** (NAT arkasında WAN zaten özel IP alır).
5. **LAN interface:** LAN IP'ni onayla (örn. `192.168.1.1/24`).
6. **Admin parolasını değiştir** — zorunlu, güçlü bir parola gir.
7. **Reload** → sihirbaz biter.

---

## 11. Doğrulama ve test

**pfSense tarafı:**
- **Status → Dashboard:** WAN'ın IP aldığını gör.
- **Diagnostics → Ping:** hedef `8.8.8.8`, kaynak WAN → yanıt geliyorsa internet var.

**LAN istemcisi tarafı** (Host veya istemci VM):
- DHCP'yi açtıysan istemci otomatik IP alır (`ipconfig`).
- İnternete çık: `ping 8.8.8.8`, sonra `ping google.com` (DNS testi).
- Tüm trafik pfSense üzerinden akar → **Status → System Logs → Firewall**'da
  kayıtları görürsün.

> Bu projedeki `detect.sh` / `detect.ps1` betiklerini LAN istemcisinden
> çalıştırarak pfSense arkasında HTTPS trafiğinin nasıl göründüğünü de
> gözlemleyebilirsin (varsayılanda inspection yok; ileride **Squid + SSL
> bump** paketini kurarsan değişir — bkz. sonraki adımlar).

---

## 12. Snapshot ve bakım

- Temiz kurulumdan hemen sonra: VM → **Snapshots → Take** → `taze-kurulum`.
  Bir ayarı bozarsan buraya dönersin.
- Güncelleme: webGUI **System → Update**.
- Yedek: **Diagnostics → Backup & Restore** ile `config.xml`'i dışa aktar.

---

## 13. Sık karşılaşılan sorunlar

**VM açılmıyor / "VT-x is not available" / çok yavaş:**
- BIOS/UEFI'de VT-x/AMD-V aç.
- Windows'ta Hyper-V katmanı VirtualBox ile çakışır. Kapatmak için (yönetici PowerShell):
  ```powershell
  bcdedit /set hypervisorlaunchtype off
  dism /online /disable-feature /featurename:Microsoft-Hyper-V-All /norestart
  # "Virtual Machine Platform" ve "Windows Hypervisor Platform"ı da kapatabilirsin:
  dism /online /disable-feature /featurename:VirtualMachinePlatform /norestart
  ```
  Ardından yeniden başlat. (WSL2 kullanıyorsan bu Hyper-V'yi gerektirir;
  VirtualBox 7+ Hyper-V ile sınırlı da olsa çalışabilir ama yavaşlar.)

**WAN IP almıyor:**
- Adapter 1'in **NAT** ve Intel PRO/1000 MT olduğundan emin ol.
- Konsol menüsü `2 → WAN → DHCP = yes`.

**webGUI'ye erişemiyorum:**
- Host'un Host-Only adaptöründe LAN ile **aynı subnet**te IP'si var mı? (`ipconfig`).
- pfSense LAN IP'sine ping atılıyor mu?
- Tarayıcıda `https://` kullan (http değil); self-signed uyarısını geç.
- Antivirüs/Windows Firewall Host-Only trafiğini engelliyor olabilir — geçici test et.

**İki arayüz karıştı (WAN↔LAN ters):**
- Konsol menüsü `1) Assign Interfaces` ile `em0`/`em1`'i yeniden ata.

**ISO'dan tekrar kuruluma giriyor:**
- Optik sürücüden ISO'yu çıkarmayı unuttun → Devices → Optical Drives → Remove.

---

## 14. Sonraki adımlar (lab fikirleri)

- **İstemci VM ekle:** ikinci bir VM (ör. bir Linux) LAN ağına (aynı Internal/Host-Only)
  bağlanıp pfSense arkasından çıkış yapsın.
- **Firewall kuralları:** LAN → WAN kurallarını daraltıp etkisini gözlemle.
- **pfBlockerNG:** reklam/izleyici engelleme.
- **Squid + SquidGuard / SSL bump:** HTTPS inspection'ın nasıl yapıldığını *kendi
  lab'ında* gör — bu reponun kök dizinindeki `detect.sh`/`detect.ps1` ile tespit et.
- **VPN:** OpenVPN / WireGuard sunucusu kur.

---

### Referanslar
- pfSense resmi dokümanı: <https://docs.netgate.com/pfsense/en/latest/>
- VirtualBox el kitabı: <https://www.virtualbox.org/manual/>
