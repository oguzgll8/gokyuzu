# Realsky

**Mac masaüstün için canlı gökyüzü.** Güneş bulunduğun yere, tarihe ve saate göre gerçek zamanlı ilerler. Şafak, altın saat, gün batımı ve mavi saat kendi renkleriyle gelir. Gece gerçek yıldız kataloğundan yıldızlar, evresiyle Ay, gezegenler ve Samanyolu çıkar. İstersen bulunduğun yerin anlık bulutları da gökyüzüne yansır. Ücretsiz ve açık kaynaktır, hesap ya da reklam yoktur.

[English](README.md) · [İndir](../../releases/latest)

![30 saniyelik tanıtım: günün gökyüzü, yıldızlar, menü paneli, ufuklar ve hava](docs/tour.webp)

*[Tanıtımı tam kalitede indir](../../releases/latest/download/realsky-tour.mp4) (MP4, 9 MB)*

<p align="center">
  <img src="docs/gun-batimi.jpg" width="49%"> <img src="docs/gece.jpg" width="49%">
  <img src="docs/safak-deniz.jpg" width="49%"> <img src="docs/sehir-gece.jpg" width="49%">
</p>

Eski adı *Gökyüzü*. Ayarların aynen geçer: eski uygulamadan çık, onu sil, yerine Realsky'ı koy. Oturum açılışında başlıyorduysa bu ayarı yeniden aç.

## İndir ve kur (2 dakika)

1. [Releases](../../releases/latest) sayfasından **Realsky-x.y.zip** dosyasını indir ve çift tıklayıp aç.
2. Çıkan **Realsky** uygulamasını **Uygulamalar** klasörüne sürükle.
3. **İlk açılış:** Uygulama Apple'ın ücretli geliştirici imzasını taşımadığı için macOS ilk seferde uyarı verir.
   - **Sağ tık → Aç → Aç** de.
   - macOS 15 ve üstünde bu seçenek çıkmazsa: **Sistem Ayarları → Gizlilik ve Güvenlik** sayfasının altında "Realsky engellendi" satırındaki **Yine de Aç** düğmesine bas.
   - Ya da Terminal'de bir kez şunu çalıştır: `xattr -dr com.apple.quarantine /Applications/Realsky.app`
4. Menü çubuğunda bir güneş ya da ay simgesi belirir. Masaüstün artık gökyüzü. Paneli bu simgeye tıklayarak ya da uygulamayı Launchpad'den veya Spotlight'tan yeniden açarak getirebilirsin.

Gereken: macOS 14 (Sonoma) veya üstü. Apple Silicon ve Intel Mac'lerde çalışır.

## Neler var

- **Gerçek gökyüzü:** Güneş, Ay (doğru evre, toprak ışığı), Merkür, Venüs, Mars, Jüpiter ve Satürn, 5.000'den fazla yıldız, takımyıldız çizgileri, Samanyolu, ara sıra kayan yıldız. Konumlar NASA JPL Horizons verileriyle karşılaştırılarak doğrulandı.
- **Canlı hava (isteğe bağlı):** Alçak, orta ve yüksek bulutlar, yağmur, kar ve sis bulunduğun yerin anlık verisinden gelir. Panelde o anki durum ve son güncelleme saati yazar; veri alınamazsa nedeni görünür.
- **Menü çubuğu paneli:**
  - Günün güneş eğrisi var. Güneşi sürükleyerek başka bir saati önizleyebilirsin.
  - **Şimdi** düğmesi gerçek zamana döner, **Günü oynat** bütün günü bir dakikada gösterir.
  - Takvim düğmesiyle başka bir güne geçebilir, gündönümlerine ve ekinokslara tek tıkla atlayabilirsin.
  - Sıradaki olaya kalan süre, gün uzunluğu, Ay evresi ve aydınlanma oranı görünür.
  - Kamera düğmesi o anki gökyüzünü PNG olarak kaydeder; nereye kaydedileceğini sen seçersin.
  - Simge günün evresine göre değişir; gece Ay'ın evresini gösterir.
- **Hazır görünümler:** Sakin, Sinematik, Odak ve Pil dostu tek tıkla uygulanır, beğenmezsen **Geri al** var. Kendi görünümünü adıyla kaydedebilir, yeniden adlandırabilir ve silebilirsin. Hazır görünümler konuma, sese ve canlı havaya dokunmaz.
- **Görünüm:** Dört tema (Doğal, Pastel, Canlı, Sade), beş ufuk (Yok, Tepeler, Dağlar, Deniz, Şehir), güneş parıltısı, yıldız parlaklığı ve gece karartma ayarı. Her ayar tek tıkla varsayılanına döner.
- **Yaklaşan gök olayları:** Yeni ay, dolunay, meteor yağmurları, ekinokslar ve gündönümleri listelenir. Birine tıklayınca o anın gökyüzünü önizlersin. Hesap Mac'inde yapılır, internet gerekmez.
- **Gündüz koyuluğu:** Gündüz gökyüzünü koyu, derin bir maviye çeker. Tepesi daha koyudur, kenarları hafifçe kararır, güneş parlak kalır. Gün batımına doğru etkisi kendiliğinden azalır, akşam renkleri bozulmaz.
- **Süs bulutları:** Hava açıkken bile gökyüzüne ince, yavaş kayan yüksek bulutlar ekler. Gün batımında pembeleşir, gece kaybolur.
- **Karanlık mod:** Bu seçenek açıkken Mac karanlık moddaysa gündüz göğü kendiliğinden koyulaşır.
- **Ortam sesi:** Gündüz rüzgâr, gece cırcır böcekleri, deniz ufkunda dalgalar, canlı hava açıksa yağmur. Sesler uygulama içinde üretilir, ses dosyası yoktur.
- **Birden çok ekran:** Ekranlar tek bir kesintisiz panorama olarak gösterilebilir. Her ekran ayrı ayrı açılıp kapatılabilir.
- **Kilit ekranı (isteğe bağlı):** Gerçek duvar kâğıdını 10 dakikada bir gökyüzüyle eşitler. Kapatınca ya da uygulamadan çıkınca açık masaüstünde eski duvar kâğıdın geri gelir. Öteki masaüstlerinde (Spaces), uygulama açıkken oraya geçtiğinde gelir; uygulamayı silmeden önce bu ayarı kapatıp hepsini bir kez aç. Hareketli ya da dönüşümlü duvar kâğıdını Sistem Ayarları'ndan yeniden seçmen gerekir.
- **Pil dostu:**
  - Gündüz yalnızca gökyüzü değiştiğinde çizer.
  - Gece yıldızlar parıldarken bile işlemci kullanımı ~%1–2'dir.
  - Pilde ve Düşük Güç Modu'nda animasyonlar azalır.
  - Akıcılığı sen seçersin: saniyede en çok 15, 30 ya da 60 kare.
  - Ekran uyurken, oturum kilitliyken ya da masaüstü tamamen örtülüyken çizim durur.
- **Türkçe ve İngilizce:** Dil sistemden gelir ya da panelden seçilir, değişiklik hemen uygulanır.

## Gizlilik

- Hesap, reklam ve analitik yoktur.
- Hesaplamalar Mac'inde yapılır ve ayarlar yalnızca Mac'inde saklanır.
- **Konum:** İstersen otomatik konum izni verebilir, istersen şehir adıyla arayabilirsin. Varsayılan konum İstanbul'dur. Konum yalnızca Mac'inde, yaklaşık 1 km'ye yuvarlanmış olarak saklanır. Şehir adını bulmak için Apple'ın harita servisine otomatik konumda koordinatların, aramada yazdığın ad gönderilir.
- **Canlı hava** açıksa yuvarlanmış koordinatların (yaklaşık 1 km) 20 dakikada bir [Open-Meteo](https://open-meteo.com)'ya gönderilir; her internet isteğinde olduğu gibi IP adresini de görür. Kapalıyken uygulama yalnızca konum adı ve şehir araması için Apple'ın harita servisine bağlanır.

## Kaynaktan derleme

Xcode gerekmez, Command Line Tools yeterlidir (`xcode-select --install`).

```sh
git clone https://github.com/oguzgll8/realsky.git
cd realsky
scripts/build.sh      # build/Realsky.app (Apple Silicon + Intel, simge dahil, ad-hoc imzalı)
scripts/install.sh    # derler, ~/Applications'a (ev klasörü) kopyalar ve açar
scripts/package.sh    # dist/Realsky-<sürüm>.zip (paylaşmak için)
```

`build.sh` derleyiciyi doğrudan (`swiftc`) çağırır. Bazı Command Line Tools kurulumlarında varsayılan SDK derleyiciden yeni olur; MacOSX15.5 SDK'sı kuruluysa betik onu seçer.

Arayüzü açmadan tek bir kare çizmek için:

```sh
build/Realsky.app/Contents/MacOS/Realsky --render-png gok.png --date 2026-06-21T20:15:00+03:00 --width 2880 --height 1800
```

### Proje yapısı

```
Sources/Realsky/
  Shared/Contracts.swift   modüller arası ortak tipler
  Astro/                   astronomi motoru (Güneş, Ay, gezegenler) ve yıldız kataloğu
  Render/                  Metal gökyüzü çizici (atmosfer, yıldızlar, Ay, bulutlar, ufuklar)
  App/                     menü çubuğu, pencereler, ayarlar, ses, konum, hava, duvar kâğıdı
scripts/                   build.sh, install.sh, package.sh
```

## Teşekkürler

- Yıldız kataloğu ve takımyıldız çizgileri: [d3-celestial](https://github.com/ofrohn/d3-celestial), © 2015 Olaf Frohn (BSD-3). Metni [THIRD-PARTY.txt](THIRD-PARTY.txt) dosyasında ve uygulamanın içinde.
- Hava verisi: [Open-Meteo.com](https://open-meteo.com) (CC BY 4.0).

## Lisans

MIT. Ayrıntılar için [LICENSE](LICENSE) dosyasına bak.
