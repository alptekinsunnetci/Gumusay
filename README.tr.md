<p align="center"><img src="docs/images/icon.png" width="128" height="128" alt="Gümüşay simgesi"></p>
<h1 align="center">Gümüşay</h1>
<p align="center">macOS için açık kaynaklı müzik prodüksiyon programı (DAW). Yapay zekâsı kendi Mac'inizde çalışır.</p>
<p align="center"><a href="README.md">English</a> · <strong>Türkçe</strong></p>

<p align="center"><a href="https://github.com/alptekinsunnetci/Gumusay/releases/download/v1.0.0/Gumusay-tanitim.mp4"><img src="docs/images/tour-tr.jpg" width="800" alt="Tanıtım videosu: Gümüşay'da bir şarkı"></a></p>
<p align="center"><a href="https://github.com/alptekinsunnetci/Gumusay/releases/download/v1.0.0/Gumusay-tanitim.mp4"><strong>Tanıtım videosunu indirip izleyin</strong></a> (3 dk 20 sn, 38 MB): kurulumdan dışa aktarmaya, ekrandan çekilmiş kısa bir tur. Anlatıcının sesi yapaydır.</p>

Bugün aynı anda birden çok kanala kayıt yapıyor, sesleri çalıyor, kesip düzenliyor ve miksliyor (ses düzeyi, sol/sağ, sustur, solo, Audio Unit ve VST3 efektleri), şarkıları 6 stem'e kadar ayırıyor, Mac'inizdeki yapay zekâya şarkınıza eşlik ettiriyor veya yeni bir şarkı yazdırıyor, projeleri kaydediyor ve şarkıyı yayın platformlarına göre mastering yaparak dışa aktarıyor.

Hedef tam bir DAW: kayıt, miks, eklentiler, MIDI, stem ayrıştırma ve projenizin tonuna, temposuna uyan parça üretimi. Sesiniz Mac'inizden çıkmaz; hesap da abonelik de yok.

![Kliplere bölünmüş üç kanallı bir proje](docs/images/main-en.png)

## Şarkıyı stem'lere ayırma

Kanaldaki **Stem'lere ayır…** şarkıyı vokal, davul, bas, gitar, piyano ve diğer olarak ayrı kanallara böler. İşlem Mac'inizin grafik işlemcisinde yapılır; ses hiçbir yere gönderilmez.

Modeller uygulamayla gelmez. Gümüşay ilk kullanımdan önce modelin kaynağını, boyutunu ve lisansını gösterir, onaylarsanız indirir. Demucs ağırlıklarının lisansı belirsiz; yazarına göre 6 stem'li model büyük olasılıkla [ticari kullanıma izin vermiyor](https://github.com/adefossez/demucs#license).

![6 stem'e ayrılmış bir şarkı](docs/images/stems-en.png)

## Yapay zekâ çalsın

**+** düğmesinin menüsündeki **Yapay zekâ çalsın…** şarkınıza bir enstrüman ekler. Yapay zekâ o an duyduğunuz kanalları dinler ve onlara yeni bir parti çalar: davul, perküsyon, bas, gitar, klavye, synth, yaylılar, bakır veya tahta üflemeliler; döngü aralığında veya tüm şarkıda. Nasıl çalacağını kendi sözlerinizle anlatabilir, üç kez deneme yaptırabilirsiniz. Yapay zekâ her deneme için birkaç kayda birden başlar ve notaları şarkınıza en iyi uyanı bitirir. Denemeler yeni bir ses kanalında, tek bir klibin [kayıtları](#kayıt) olarak gelir: ⌥↓ sonrakine geçer; klibi bölerseniz her parçada başka bir deneme duyulabilir.

Şarkı da söyler: **Vokal** veya **Geri vokal** seçip sözleri yazın; 50 dilden biri olabilir. Yalnızca o bölüme sığacak kadar satır verin. Bazen bir satırı yineler veya bir sözcüğü yuvarlar, o yüzden birkaç kez deneme yaptırın.

Bir bölümü beğenmediyseniz döngü aralığını onun üzerine getirin, klibe sağ tıklayıp **Yapay zekâ yeniden çalsın…** deyin. Yapay zekâ bu kez öbür kanalları ve kanalın bölümden önce ve sonra çaldığını dinler, araya onlara bağlanan yeni bir şey çalar. Kanalın gerisi olduğu gibi kalır; o bölümde önceden çalan da kayıt olarak durur, ⌥↑ ile geri gelir. Kendi kayıtlarınızda da işe yarar; döngü aralığı klibin sonunu aşıyorsa yapay zekâ klibi sürdürür.

### Sözden şarkı

Aynı menüdeki **Yapay zekâ şarkı yazsın…** (⌥⌘Y) yalnızca bir tarifle başlar: tarz, enstrümanlar, duygu. Söz yazarsanız yapay zekâ onları söyler, yazmazsanız şarkı enstrümantal olur. Uzunluğu (en çok dört dakika), isterseniz tempoyu ve tonu da seçersiniz. Şarkı tek bir ses kanalı olarak gelir; **Stem'lere ayır…** ve **Tempoyu ve tonu bul…** ile üzerinde çalışmaya başlayabilirsiniz. Proje boşsa Gümüşay şarkıyı hemen dinler, temposunu ve tonunu önerir.

Model [ACE-Step 1.5](https://github.com/ace-step/ACE-Step-1.5) (MIT); yapanlara göre lisanslı, telifsiz ve sentetik müzikle eğitildi. Gümüşay onu onayınızla bir kez indirir (6,7 GB) ve Mac'inizde çalıştırır; şarkınız hiçbir yere gönderilmez.

## Kayıt

Kaydedilecek kanalları **R** ile hazırlayın, her birinin girişini seçin ve kırmızı düğmeye (veya R tuşuna) basın. Hazır kanal yoksa Gümüşay yeni bir kanala kaydeder. Şarkı çalarken de kayda başlayabilirsiniz; kulaklık düğmesi girişi kanalın efektleriyle duymanızı sağlar; ayarlardaki **ses arabelleği** ne kadar küçükse o kadar erken duyarsınız. macOS ilk seferde mikrofon izni sorar; giriş yalnızca hazır bir kanal varken veya akort aleti açıkken açıktır. Uygulama kayıt sırasında beklenmedik biçimde kapanırsa o kayıt da kurtarılabilir.

Çalma menüsündeki **Akort aleti** (⇧⌘A), çaldığınız telin hangi notada olduğunu ve ondan ne kadar uzak kaldığını gösterir. Kayda hazır kanalın giriş menüsünden de açılır. Gitar, bas, bağlama, keman ve aynı anda tek ses çalan her enstrüman içindir. La sesini 430 ile 450 Hz arasında seçebilirsiniz.

Bir bölümü olana kadar söylemek veya çalmak için döngü aralığını üzerine getirip kayda başlayın: şarkı başa döne döne çalar, her tur ayrı bir kayıt olur. Klip hangisini duyduğunuzu gösterir (2/5 gibi); başka birini oradan veya ⌥↑ ve ⌥↓ ile seçersiniz. Klibi bölerseniz (⌘T) her parçasında başka bir kayıt duyulabilir, böylece her turun en iyi satırı tek kanalda birleşir. İki kaydın buluştuğu yerde ses çıtırtısız geçer. Aynı döngüde yeniden kaydederseniz yeni kayıtlar eskilerine eklenir. Seste de notalarda da çalışır.

Tek bir satırı düzeltip çevresini olduğu gibi bırakmak için döngü aralığını satırın üzerine getirin ve **Yalnızca döngünün içini kaydet**'i açın (⇧R; kırmızı düğmeye sağ tıklayınca da var). Kayıt artık iki ölçü önceden başlar, siz de kendinizle birlikte söyleyerek girersiniz. Döngünün başında kanalınız susar, siz söylersiniz, sonunda Gümüşay kendiliğinden durur. Kanala yalnızca döngünün içinde söylediğiniz girer; önceden orada olan, yeni klibin ilk kaydı olarak kalır. Yeniden denemek için R'ye basın.

En iyi fikir çoğu zaman kayıt kapalıyken gelir. Tuşlarda az önce güzel bir şey çaldıysanız **Çalma > Az önce çaldığımı yakala**'yı seçin (⌘R): Gümüşay, kayda hazır bir enstrüman kanalında son on dakikada çalınanı hatırlar ve ondan bir klip yapar. Şarkı çalıyorduysa notalar duyduğunuz yere gelir, döngüde her tur ayrı bir kayıt olur. Orada önceden olan, ilk kayıt olarak kalır. Şarkı duruyorduysa dört saniyelik son aradan beri çaldığınız, çalma çizgisindeki ölçünün başına gelir. Ondan önce çaldığınız için yeniden ⌘R'ye basın. Bu notalar içindir; mikrofondan gelen ses yalnızca kaydederseniz saklanır.

![Şarkıyla çalınıp sonradan yakalanan notalar](docs/images/capture-en.png)

### Doğru perdeden söylemek

Klip menüsündeki **Perdeyi düzelt…** (⌥⌘U) ne söylendiğini ve her notanın yerini gösterir. Vokaller ve aynı anda tek nota çalan enstrümanlar içindir. Tonu seçerseniz her nota o tonun en yakın notasına, seçmezseniz on iki notanın en yakınına gider. Ne kadar düzeltileceğine, vibrato ve kaymaların söylendiği gibi kalıp kalmayacağına siz karar verirsiniz. Başka bir nota olması gerekeni oraya sürükleyin.

Düzeltilen sesin rengi, süresi ve nefesleri değişmez. Sonuç klibin yeni bir kaydı olur; ⌥↑ ve ⌥↓ onunla söylenen arasında geçer. Bir kayıttaki iki ses veya akorlar düzeltilemez, birkaç yarım tondan fazla taşınan nota da belli olur.

![Söylenen notalar ve gidecekleri yer](docs/images/tune-en.png)

### İkinci sesler

**İkinci ses ekle…** (⇧⌘H) kendi sesinizi kendinize eşlik ettirir: üst üçlü veya beşli, alt üçlü veya altılı, ya da aynı ezgiyi bir kez daha söyleyen çift ses. Sesler tonda kalır; projede akorlar varsa onlara da uyar: ezgi akorun bir notasındaysa ikinci ses de akorun bir notasını söyler. Her biri kendi kanalında, ana sesten kısık, yana açılmış ve onun efektleriyle gelir; başka her kanal gibi karıştırır, keser, susturursunuz. Nefesler ve “s” sesleri onlarda daha hafiftir, böylece üst üste duyulmazlar. Yalnızca nakaratta ikinci ses istiyorsanız yalnızca onun kliplerini seçin.

![İkinci seslerin seçildiği pencere](docs/images/harmony-tr.png)

### Zamanında çalmak

Klip menüsündeki **Zamanlamayı düzelt…** (⇧⌥⌘U) davulun, gitarın veya piyanonun vuruşlarını ızgaraya oturtur. Gümüşay her vuruşun yerini duyar ve onlara uyan ızgarayı önerir (dörtlükten onaltılık üçlemeye kadar); ne kadar yaklaşacaklarına siz karar verirsiniz. Güçlü bir vuruşun hemen önündeki hafif vuruşlar ve iki çizgi arasında kalanlar yanlarındakilerle birlikte kayar. Her vuruşun başı kaydedildiği gibi kalır; özgün kayıt burada da klipte bir kayıt olarak durur.

Birlikte çalınmış birkaç mikrofonun veya enstrümanın kliplerini seçerseniz hepsi birlikte kayar, mikrofonların fazı bozulmaz. Kayıt projenin temposunda olmalıdır; metronomsuz çaldıysanız önce ızgaranın şarkıyı izlemesini sağlayın. Yaylılar gibi belirgin vuruşu olmayan sesler için değildir.

### Daha az gürültü

Klip menüsündeki **Gürültüyü azalt…** (⌥⌘G) kaydın tamamında süren hışırtıyı, fan sesini veya şebeke uğultusunu azaltır. Gümüşay gürültüyü en sessiz anlardan öğrenir, ne kadar yüksek olduğunu söyler; ne kadar azalacağını 6 ile 30 dB arasında siz seçersiniz. İlk notadan önce bir saniye sessizlik kaydedildiyse gürültü en iyi öyle öğrenilir. Özgün kayıt klipte bir kayıt olarak durur.

Hep aynı kalan gürültü içindir. Kapı sesi, öksürük, komşunun köpeği ve odanın yankısı kalır. Ne kadar çok azaltırsanız sesin kendisi de o kadar değişebilir; iki kaydı da dinleyip karşılaştırın.

**Ses yüksekliğini eşitle…** (⌥⇧⌘Y), mikrofondan uzaklaşan bir solist veya kısık sesle konuşan bir konuk içindir. Gümüşay her cümlenin kulağa ne kadar gür geldiğini ölçer ve kanalın faderini bir ses mühendisi gibi cümleden cümleye oynatır. Ne kadar olacağını siz seçersiniz: hiç değişmemesinden, bütün cümlelerin aynı olmasına kadar. Cümlenin içi değişmez, yani ifadesi kalır; nefesler de yanlarındaki sesten fazla yükselmez. Faderin yolu kanalın üstünde otomasyon olarak durur, her noktasını değiştirebilirsiniz.

**Sessizlikleri çıkar…** (⇧⌘X) klibi, bir şey söylenen veya çalınan parçalara böler. Pencere neyin kalacağını gösterir; hafif bir söz gidecekse sınırı siz kaydırırsınız. Hiçbir şey yerinden oynamaz, bir parçanın ucunu sürükleyerek çıkanı geri getirebilirsiniz. **Ters çevir** (⇧⌘R) klibi sondan başa çalar, örneğin nakarata doğru kabaran bir zil için; özgün kayıt klipte bir kayıt olarak durur.

## Tempo ve döngü

Boş bir projeye şarkı ekleyince Gümüşay onu dinler: ne kadar hızlı, ölçüleri nerede başlıyor, hangi tonda. **Projede kullan…** bunları alır ve şarkıyı ölçüleri ızgaraya oturacak kadar kaydırır. Başka bir klip için menüsünden **Tempoyu ve tonu bul…** komutunu seçin. Bir şarkının 70 mi 140 vuruşlu mu olduğu çoğu zaman yoruma bağlıdır; yarısı ve iki katı bir tık uzaktadır. Ölçüler yanlış vuruşta başlıyorsa tempo penceresindeki oklar şarkıyı bir vuruş kaydırır. Eşlik eden yapay zekâ da artık tempoyu ve tonu bilir.

Metronomsuz çalanlar yer yer hızlanır, yavaşlar. Gümüşay bunu duyarsa **ızgaranın şarkıyı izlemesini** önerir: projenin her ölçüsü müzikte başladığı yerde başlar, böylece metronom, yeni notalar ve ızgara kayıtla birlikte gider; kaydın kendisi değişmez. En iyi sonucu davul gibi belirgin bir vuruş verir.

İsterseniz tempoya tıklayıp sayıyı yazın veya şarkıya eşlik ederek bulun; metronom (K) ve ön sayım ona uyar. Klipler, çalma çizgisi ve döngü seçtiğiniz ızgaraya yaslanır, ⌘ basılıyken serbesttir. Bir bölümü yinelemek için cetvelin üstündeki şeritte sürükleyin; döngü C tuşuyla açılıp kapanır. Tempo değişince sesler olduğu gibi kalır; temponun peşinden giden klipler hariç.

Şarkının temposu ve ölçüsü yolda değişebilir. Çalma çizgisini yeni bölümün başına koyun, **Çalma > Buradan sonra başka tempo…** (⌥⇧⌘T) komutunu seçin ve tempoyu yazın. Tempo penceresi bütün değişiklikleri, cetvel de yerlerini gösterir; metronom, ızgara ve notalar onlara uyar. Bölümleri taşır veya çoğaltırsanız tempoları da birlikte gider. Değişiklikler MIDI ve DAWproject dosyalarıyla başka programlara gider, oradan da gelir.

5/8, 7/8, 9/8, 10/8 gibi ölçülerde metronom vuruş gruplarını vurgulayabilir, örneğin 2 + 2 + 2 + 3: tempo penceresinden seçin. Hızlı usullerde yalnız grup başlarını çaldırabilirsiniz. Aksak gibi bir ritimle başlarsanız grupları kendiliğinden seçilir.

### Hız ve perde

Bir klip perdesi değişmeden hızlanıp yavaşlayabilir, hızı değişmeden de incelip kalınlaşabilir: klibin menüsündeki **Hız ve perde…** (⌥⌘E) ikisini de ayarlar. ⌥ basılıyken klibin sağ kenarını sürüklerseniz ses yeni uzunluğa yayılır. Projenin temposuna uyan bir klibin vuruşları, tempoyu değiştirdiğinizde de ızgarada kalır.

Bir şarkıyı veya döngüyü elinizdeki projeye uydurmak için klibin menüsünden **Tempoyu ve tonu bul…** komutunu, sonra **Şarkı projeye uysun** seçeneğini seçin: klip projenin temposunu alır, ölçüleri ızgaraya oturur; iki ton da biliniyorsa projenin tonuna da geçebilir. Özgün dosya hiç değişmez.

**Çalma > Tonu değiştir…** (⌥⇧⌘K) bütün şarkıyı başka tona taşır; söyleyenin sesine ya da her tonda çalamayan bir enstrümana göre. Kayıtlar esnetilir, notalar taşınır; akorlar, ton ve [makam](#makamlar) da uyar. Davullar ve hız aynı kalır. Yalnız bazı kanalları da taşıyabilirsiniz, örneğin yaylıları bir oktav yukarı.

### Yavaş çalışma

Çal düğmesinin yanındaki kaplumbağa bütün şarkıyı yavaşlatır: yarı hıza kadar iner, perde aynı kalır; daha hızlı çalmak da olur. ⌥⌘− ve ⌥⌘+ bir adım değiştirir. Metronom, notalar ve döngü de uyar, böylece zor bir yeri tekrar tekrar çalışabilirsiniz: şarkıyı stem'lere ayırın, kendi enstrümanınızı susturun, akorları buldurun, dört ölçüyü döngüye alın ve %70 hızda birlikte çalın. Projeniz değişmez. Kayıt ve dışa aktarma şarkının kendi hızına döner; yanınıza alacağınız bir dosya için dışa aktarma penceresinde çalışma hızını seçebilirsiniz.

Döngü kendiliğinden de hızlanabilir: aynı yerdeki **Döngüyü hızlanarak çal…** ilk ve son hızı, her seferinde ne kadar ve kaç turda bir hızlanacağını sorar. Kaplumbağanın yanındaki sayı nerede olduğunuzu gösterir.

### Kanallar

Her kanalın, çaldığına göre bir rengi vardır: vokaller pembe, davullar turuncu, baslar kırmızı gibi. Kanal menüsündeki **Renk** ile başka bir renk verebilirsiniz. Kanalı adından sürükleyerek yerini değiştirin, ⇧⌘N ile çoğaltın: kopyada aynı klipler, efektler, gönderimler ve otomasyon olur. **Klipsiz çoğalt** aynı sese sahip boş bir kanal açar; ikinci bir vokal veya gitar için uygundur.

### Kopyalama

⌘C, ⌘X ve ⌘V kliplerde, piano roll'da da notalarda çalışır. Yapıştırılan, çalma çizgisinden başlar; seçili klibin kanalına, yoksa geldiği kanala gider. Çizgi sonuna ilerlediği için yeniden ⌘V bir sonraki kopyayı hemen arkasına koyar. Klipler başka bir projeye de gidebilir: seslerini ve enstrümanlarını yanlarında götürür. Finder'da kopyaladığınız ses dosyaları da yapıştırılabilir.

### Akorlar

**Akor > Akorları bul** (⇧⌘K) şarkıyı dinler veya seçtiğiniz notaları okur, akorları cetvelin üstüne yazar. Çoğunlukla doğrudur ama her zaman değil: başka bir akor yazmak için çift tıklayın, yanlış yerde başlıyorsa sürükleyin. **Akorları çalan kanal ekle** onları istediğiniz enstrümana çaldırır.

### Eşlik eden orkestra

**Akor > Eşlik eden orkestra…** (⌥⇧⌘B) akorları üzerine çalıp söyleyebileceğiniz bir altyapıya çevirir: davul, bas, akorlar, arpej ve zemin, her biri kendi kanalında. İstediğiniz tonda hazır bir yürüyüş seçin (I – V – vi – IV, 12 ölçülük blues, Endülüs inişi…), kendi akorlarınızı yazın (`Am | F G | C`) veya orkestra şarkınızda zaten yazılı olan akorları çalsın. 24 tarz var: pop, rock, funk, bossa nova, caz ve başkaları; Türk müziği için düyek, sofyan, semai, aksak ve diğerleri. Seçerken dinleyin, orkestra çalarken değişir. Hepsi yapay zekâ olmadan, kurallarla ve nota olarak yazılır; her birini değiştirebilir, başka bir enstrüman seçebilirsiniz.

![Eşlik eden orkestrayı seçmek](docs/images/band-en.png)

**Akoru yok, yalnızca ezgi mi var?** Söyleyin, ıslıkla çalın veya bir enstrümanla çalın, klibini seçin ve **Klip > Ezgiye akor bul…** (⌥⇧⌘C) deyin. Gümüşay tonu bulur; sade, hareketli, daha hüzünlü ve caz gibi akorlar önerir, siz seçerken orkestra bunları ezginizle çalar. Her akoru değiştirebilirsiniz. Bunlar başlangıç noktasıdır: bir ezginin birden çok doğru cevabı vardır. Kaydın ölçülere oturması için metronomla söyleyin.

### Sözler

**Kanal > Sözleri dinle ve yaz…** projenizde söylenenleri dinler ve sözleri, her kelimenin söylendiği anla birlikte yazar. **Görünüm > Sözler** (⇧⌘Y) onları şarkı çalarken büyük harflerle gösterir, o an söylenen kelime parlar; bir satıra tıklamak sizi oraya götürür. **Düzenle** metni düzeltir, dokunmadığınız kelimelerin zamanı korunur; hazır sözleri kendiniz de yazabilir veya yapıştırabilirsiniz. Sözler oynatıcılar için LRC, videolar için SRT veya düz metin olarak kaydedilir.

![Sözler şarkıyı izliyor](docs/images/lyrics-tr.png)

Model OpenAI'ın [Whisper](https://github.com/openai/whisper)'ıdır (MIT) ve yaklaşık 100 dil bilir. Gümüşay onu onayınızla bir kez indirir (1,6 GB) ve Mac'inizde çalıştırır; şarkınız hiçbir yere gönderilmez. Şarkıyı anlamak konuşmayı anlamaktan zordur: temiz bir seste hemen her kelime doğrudur, bağırılan veya gürültülü bir grupla söylenen şarkıda çoğu yanlış olabilir. [Ne kadarı doğru](docs/ARCHITECTURE.md#lyrics) ölçüldü. Kullanmadan önce satırları okuyun.

### Konuşmayı sözcüklerinden düzenleme

Podcast, röportaj veya seslendirmede sesi değil metni kesin. Sözler penceresindeki **Sözcük kes** her sözcüğü gösterir: birine tıklayın veya ⇧ ile birkaçını seçin ve ⌫ tuşuna basın. O sırada duyulan ses de çıkar, gerisi öne kayar. Gümüşay kesimi iki sözcüğün arasındaki sessiz ana koyar ve iki ucu çıtırtısız birleştirir.

**Kanal > Konuşmayı temizle…** bunu bütün konuşma için yapar: “ııı” gibi sesleri ve iki kez söylenen sözcükleri, her birini dinleyebileceğiniz bir düğmeyle listeler, uzun sessizlikleri de seçtiğiniz süreye indirir. Başka kanaldaki müzik olduğu gibi sürebilir. Whisper sözleri yazarken birçok “ııı”yı atlar; Gümüşay yalnızca metinde olanları bulabilir.

### Bir videonun sesi

**Dosya > Video ekle…** (⇧⌘I) veya pencereye bıraktığınız bir video, sesini bir kanala koyar, görüntüsünü de çalma çizgisini izleyen bir pencerede gösterir. Gürültüyü azaltın, müzik ekleyip konuşma sırasında geri çekin veya sözcükleri kesin: görüntü sesle birlikte kesilir, yani bir röportajı metninden kurgulayabilirsiniz. **Dosya > Videoyu dışa aktar…** (⌃⌘E) yeni sesli bir MP4 dosyası yazar; sesi yayın platformlarının istediği yüksekliktedir. Videonuzun kendisi değişmez.

Gümüşay'ın yazdığı sözler görüntüye altyazı olarak işlenebilir: birkaç sözcük birden, isterseniz o an söylenen parlayarak. Shorts, Reels ve TikTok için geniş bir videoyu 9:16 veya kare olarak keser; görüntünün hangi kısmının kalacağını siz seçersiniz.

### Şarkı kâğıdı

**Dosya > Şarkı kâğıdı…** (⌘P) sözleri kâğıda döker; akorlar değiştikleri sözün üstünde, bölümlerin adları başlıklarda durur. Kapo için bir perde seçerseniz akorlar elinizin bastığı akorlara döner; Gümüşay şarkıyı gitarda en kolay yapan perdeyi de söyler. Kâğıdı yazdırabilir, PDF, tabletteki uygulamalar için ChordPro veya düz metin olarak kaydedebilirsiniz.

### Söz videosu

**Dosya > Söz videosu…** (⇧⌘E) YouTube, Instagram veya bir karaoke akşamı için MP4 dosyası yapar: sözler satır satır görünür, her söz söylenirken renkle dolar. Uzun aralardan sonra üç nokta sesin girişine kadar geri sayar. 16:9, kare veya 9:16 biçimini, arka plan için renkleri ya da kendi resminizi seçin; isterseniz akorlar da görünür. Vokal ayrı bir kanaldaysa, örneğin **Stem'lere ayır…** komutundan sonra, video vokalsiz de olabilir; söylemek başkalarına kalır. Size ait olmayan bir şarkının haklarına dikkat edin.

### Nota kâğıdı

**Dosya > Nota kâğıdı…** (⇧⌘P) kanallarınızın notalarını dizeklere yazar; akorları, sözleri ve bölüm adlarını da ekler. Tek çalgı için parti de olur, hepsi için partisyon da. Yazdırın, PDF olarak kaydedin veya MusicXML olarak kaydedip MuseScore, Sibelius, Dorico ya da Finale'de sürdürün. Klarnet, trompet, alto saksafon ve korno için onların okuduğu sesten yazar. 9/8'de nota kirişleri vuruşların nasıl gruplandığını gösterir.

Serbest çalınan notalar en yakın onaltılığa veya üçlemeye yazılır; projedeki notalarınız değişmez. Bir ses kaydı için önce kanalı notalara çevirtin. Her dizekte tek ses vardır: hareketli notaların altında uzayan bir nota kısa yazılır.

Projenin bir makamı varsa notalar Türk müziği notalarındaki işaretlerle ve makamın donanımıyla yazılır: uşşakta si bir koma, hicazda dört koma pestir. Hangi sesten çalarsanız çalın, karar okuyanların beklediği yerdedir: rast sol, hicaz la üzerinde.

### Ses bulmak

**Görünüm > Sesler** (⌘L) döngülerinizi, davul seslerinizi ve MIDI dosyalarınızı sakladığınız klasörlerde, Mac'inizde varsa Apple Loops içinde arama yapar. Dinlemek için birini seçin: döngüler şarkınızın temposunda çalar, şarkı çalıyorsa sıradaki ölçüyü bekler. Çift tıklamak sesi çalma çizgisine koyar; isterseniz istediğiniz kanala ve ana sürükleyin. Finder'daki dosyalar da oraya bırakılabilir. Bir döngünün adında temposu veya tonu yazıyorsa (`Bass 120bpm Am.wav` gibi) şarkınızınkine uyar; bunu kapatabilirsiniz.

![Ses tarayıcısı](docs/images/sounds-en.png)

### Bölümler

Kıtanın, nakaratın ve öbür bölümlerin nerede başladığını işaretleyin: ⇧⌘M çalma çizgisinde yeni bir bölüm açar, adını çift tıklayarak verirsiniz. Artık bölümlerle bir bütün olarak çalışabilirsiniz: nakaratı çoğaltın (⇧⌘D), iki bölümün yerini değiştirin veya birini silin; bütün kanalların klipleri, notaları ve otomasyonu birlikte gider. Bölüme tıklamak sizi oraya götürür. **Bölümü döngüye al** ise yapay zekânın bir sonraki partiyi yazacağı aralığı da seçmiş olur. Bölümler DAWproject ve MIDI dosyalarıyla başka programlara gider, onlardan gelir.

![Bölümleri olan bir şarkı](docs/images/sections-en.png)

### Döngüden şarkıya

Birçok şarkı, kulağa güzel gelen ama bir yere varmayan bir döngüyle başlar. Döngü aralığını üzerine getirin ve **Bölüm > Döngüden şarkı kur…**'u seçin (⌃⌘L). Gümüşay açılışı, kıtaları, nakaratları, köprüsü ve bitişiyle bütün bir şarkı önerir: pop ve rock, balad, rap, dans müziği veya kısa bir video için. Pencere her bölümde kimin çaldığını gösterir: başta yalnız akorlar, kıtada davul ve bas, nakaratta herkes. Bir kareye tıklayınca o kanal o bölümde çalar veya susar; bölümün kaç ölçü süreceğini değiştirebilir, bölümü çıkarabilirsiniz. İsterseniz davullar bölümden bölüme bir geçişle girer, herkesin çaldığı yerlerden önce de her şey bir vuruş susar.

Şarkı, klipler ve bölümler olarak kanallarınızda durur, oradan devam edersiniz. Döngünüzdekini yineler ve yer yer susturur, yeni ezgi yazmaz; onun için orkestra ve yapay zekâ var. Döngüden sonra gelen müzik şarkının arkasına kayar, ⌘Z hepsini geri alır.

![Bir döngünün olacağı şarkı](docs/images/build-en.png)

## Enstrümanlar ve notalar

**+** düğmesinin menüsündeki **Enstrüman kanalı**, nota çalan bir kanal açar. Gümüşay'ın kendi dokuz synthesizer sesi, iki davul seti ve bir el davulları seti vardır; macOS ile gelen 128 General MIDI sesi ve davulu da, sizin Audio Unit ve VST3 enstrümanlarınız da kullanılabilir.

Enstrümanın menüsündeki **Sesini ayarla…** ayarlarını açar. Bir synth'i parlaklaştırabilir, koyulaştırabilir, yumuşatabilir veya uzatabilir, chorus, delay ve reverb miktarını değiştirebilirsiniz. Davul setinde büyük davul, trampet, hi-hat, tomlar, ziller ve perküsyonun ayrı düzeyi, hepsinin de akordu, uzunluğu ve odası vardır.

Ses klibinin menüsündeki **Bu sesten enstrüman yap** klibi tuşlara yerleştirir: söylenen bir nota, bir bardak sesi, tek bir davul vuruşu olabilir. Gümüşay hangi nota olduğunu duyar, böylece enstrüman akortlu çalar; isterseniz düzeltebilir, tuş bırakılınca sesin kesilip kesilmeyeceğini seçebilirsiniz. Klibi önce duymak istediğiniz yere kadar kısaltın. Yalnız ilk dakikası kullanılır.

**Vuruşlarını tuşlara dağıt** bir davul döngüsünü vuruş yerlerinden keser, en çok 64 parçaya. Her vuruş, yeni bir kanalda C1'den başlayarak bir tuşa yerleşir. Oradaki notalar aynı ritmi çalar, klibin kendisi susturulur. Artık tek tek vuruşları taşıyabilir, çıkarabilir, döngünün sesleriyle kendi ritminizi yazabilir veya hiçbir sesi esnetmeden tempoyu değiştirebilirsiniz. Çok kısık bir vuruş kendinden öncekiyle birlikte kalabilir.

### Davul ritimleri

**+** düğmesinin menüsündeki **Davul ritmi**, hemen çalan bir davul kanalı ekler: rock, pop, funk, disko, house, hip-hop, trap, reggae, bossa nova, caz ve ötekiler; Türk müziğinden de düyek, sofyan, semai, yürük semai, Türk aksağı, devr-i hindî, aksak, aksak semai ve beledi vardır. Bunlar el davullarıyla çalınır: darbuka, bendir, asma davul, parmak zili, tef ve kaşık; yanlarında bongo ve konga da bulunur. Boş proje seçtiğiniz ritmin ölçüsünü alır.

Vuruş ızgarasının üstündeki **Geçiş** veya **Nota > Davul geçişi**, davulcunun bir sonraki bölüme geçiş çalmasını sağlar: kısa, trampetle, tomlarla, bütün ölçü boyunca yükselen, kesik, ayrıca darbuka ve bendir için iki tane. Çalma çizgisinin bulunduğu ölçünün sonunda çalınanın yerine geçer, sonraki ölçü zille başlar.

Davullar kendi ızgarasında açılır: her davul bir satır, her adım bir kutudur. Tıklayınca davul orada çalar veya susar, sürükleyince birkaç kutu birden değişir, ⌥ ile tıklamak vuruşu sert, normal veya hafif yapar. Adımı sekizlikten 1/32'ye kadar, üçlemeler dahil seçebilir, ritme swing verebilirsiniz. Izgara kendi çaldıklarınızı da gösterir ve zamanlamalarına dokunmaz. Sağdaki klavye simgesi piano roll'a geçirir.

### Ağızla ritim

**Klip > Ağızla ritmi davula çevir…** (⌥⇧⌘D), ağzınızla yaptığınız veya masaya vurduğunuz bir ritmi davul notalarına çevirir. Gümüşay vuruşları bulur, nefesleri dışarıda bırakır ve birbirine benzeyenleri bir araya toplar. Sonra her sesin hangi davul olduğunu sorar: bir tahmin hazırdır, düğme de vuruşlardan birini dinletir. Bir sesi dışarıda bırakabilir, vuruşları ölçünün adımlarına oturtabilir veya yaptığınız yerde tutabilirsiniz. Notalar, sizin yaptığınız kadar güçlü, alttaki yeni bir davul kanalına gelir ve ızgarada açılır; kaydınız susturulur.

En iyisi, her sesin belirgin ve hep aynı olması, kulaklığınızda da metronom çalmasıdır. 28 kişinin kayıtlarında Gümüşay on vuruştan dokuzunu duydu ve tahmini yaklaşık dörtte üçünde doğru davuldu. Bu yüzden onaylamadan önce dinleyin.

![Hangi ses hangi davul](docs/images/beatbox-en.png)

### Notalar

Klip için kanala, nota için alttaki piano roll'a çift tıklayın. Notaları sürükleyerek taşıyın, uçlarından sürükleyerek uzatın; en alttaki şerit ne kadar sert çalındıklarını gösterir. Q seçili notaları ızgaraya oturtur, ok tuşları onları bir adım veya yarım ses (⇧ ile bir oktav) taşır, soldaki tuşlara tıklayınca sesi duyarsınız. Seslerin aksine notalar tempoya uyar.

En alttaki şerit sustain pedalını, pitch bend'i veya modülasyon tekerleğini de gösterebilir; hangisi olacağını notaların üstünden seçin. Klavyenizde bunlarla yaptıklarınız notalarla birlikte kaydedilir. Pedala sonradan basmak için şeritte basıldığı yerden bırakıldığı yere sürükleyin; ucundan çekerek değiştirin. Tekerlekleri fareyle çizin. Çift tıklamak bırakır. MIDI ve DAWproject dosyalarıyla başka programlara gider, oradan da gelirler.

Notaların üstündeki **Şekillendir…** seçili notaların, seçim yoksa hepsinin nasıl çalındığını değiştirir: ızgaraya yakın veya serbest, swing'li, güçlü veya hafif, yumuşakla sert arasındaki fark az veya çok, uzun, kısa veya legato, gitar gibi tıngırdatılmış ya da bir tona oturtulmuş. Her sürgüyü şarkı çalarken duyarsınız, tek bir ⌘Z hepsini geri alır. **Nota > Akorları arpeje çevir** seçili akorların notalarını art arda çalar.

**Şunun gibi çal** notalara başka bir klibin hissini verir: bir davul döngüsünün, kaydettiğiniz gitarın veya başka bir kanalın notalarının. Gümüşay, orada ölçünün her on altılığının ne kadar geç veya erken geldiğini ve ne kadar güçlü çalındığını ölçer; notalarınız istediğiniz ölçüde aynı yerlere gider. Böylece makine gibi duran bir bas, vuruşun biraz gerisinden çalan davulcuyla birlikte yürür.

![Bir davul döngüsünün hissiyle çalınan notalar](docs/images/feel-en.png)

Yeni bir enstrüman kanalı kayda hazır gelir, hemen çalabilirsiniz: bağlı bir MIDI klavyeyle veya ⌘K ile Mac'in kendi tuşlarıyla. A'dan L'ye beyaz tuşlardır, Z ve X oktavı değiştirir. Ses gibi R ile kaydedilir ve mikrofonu açmaz. Bir ses kanalındaki **Notalara çevir…** o kanalı dinler ve duyduğu notaları yeni bir enstrüman kanalına yazar: bas partisi, vokal veya piyano olabilir, en iyisi tek bir enstrümandır. Bu da Mac'inizde, onayınızla indirilen 270 KB'lık bir modelle çalışır.

**Nota > Kolay çalma** ile tuşlar yalnızca şarkıya uyanı çalar; hem MIDI klavyede hem Mac'in tuşlarında: şarkının tonunda olmayan tuş yanındaki notayı çalar, ya da beyaz tuşlar şarkının gamını (istenirse pentatonik veya blues gamını), ya da her tuş o an çalan akorun bir notasını çalar. Tek bir tuş tondaki bir akoru, bir power chord'u veya yedili akoru, altında bas sesiyle birlikte de çalabilir. Alttaki çubuk hangi tuşun ne çaldığını gösterir. Notalar duyduğunuz gibi kaydedilir, sonradan öbürleri gibi düzenlenir. Bunun için şarkının tonu bilinmelidir: **Akor > Akorları bul** bulur, bilinmiyorsa do majör sayılır.

Aynı menüdeki **Basılı tutulan notalar**, bastığınız notaları art arda çalar: yukarı, aşağı, ikisi birden veya hepsini birlikte tekrar tekrar; dörtlükten otuz ikiliğe kadar, şarkıyla aynı tempoda. **Tuşlar bırakılınca da sürsün** açıksa başka tuşlara basana veya şarkıyı durdurana kadar kendiliğinden sürer. Davul takımında bununla tremololar çalınır.

![Şarkının akorları tek tuşlarda](docs/images/easy-keys-en.png)

MIDI dosyalarını pencereye bırakabilir, **Dosya > MIDI olarak dışa aktar…** ile MIDI dosyası yazabilirsiniz. MuseScore, Sibelius, Dorico ve Finale'nin yazdığı MusicXML notalarını da (.musicxml, .mxl) pencereye bırakabilirsiniz: her parti bir kanal olur; proje boşsa tempo, ton, akorlar, sözler ve bölüm işaretleri de gelir. Tekrarlar yazıldığı gibi çalınır. Donanım bir makamınsa çalgılar o makama göre akortlanır. Gümüşay'ın yazdığı dosyalarda enstrümanlar da yazılıdır; org, öbür programda da org olarak açılır.

![Piano roll'da elektrikli piyano notaları](docs/images/notes-en.png)

### Makamlar

**Çalma > Makam ve perdeler…** (⌥⇧⌘M) projeye bir makamın, piyanonun tuşları arasında kalan perdelerini verir: rast, uşşak, hüseyni, hicaz, hicazkâr, kürdi, nihavent, segâh, hüzzam, saba, karcığar, nikriz veya mahur; karar sesini siz seçersiniz. Synthesizer'lar, bir sesten yapılan enstrümanlar ve macOS'un General MIDI sesleri o perdelerle çalar, **Perdeyi düzelt…** sesi piyanonun değil makamın perdelerine taşır, akort aleti de telin onlardan ne kadar uzak olduğunu gösterir. İcra nazariyattan, icracılar da birbirinden ayrılır: bir perdeyi nerede basıyorsanız çubuğunu oraya sürükleyin.

Eklentiler bu perdeleri bilmez; MIDI ve DAWproject dosyalarına da yazılmaz.

## Mikser

Mikser X tuşuyla açılır: her kanalın efektleri, sağ-solu, ses sürgüsü ve göstergesi, bir de bütün şarkının ana çıkışı. Birkaç kanalı aynı efektten, örneğin tek bir reverb'den geçirmek için bus ekleyin ve kanaldaki bus adını sürükleyerek miktarı seçin. Efektler kapatılabilir ve sıraları değiştirilebilir.

Gümüşay on dört efektle gelir: eğrisi sürüklenen bir ekolayzer, kompresör, gate, reverb, şarkının temposunu izleyen bir delay, chorus, drive, vokaldeki sert “s” seslerini kısıp notalara dokunmayan bir de-esser ve bir ducker. Ducker, başka bir kanal duyulurken kanalı kısar: vokal girince müzik geri çekilir veya bas her kick vuruşuna yer açar. Bir de **gitar amfisi** var: temizden metale uzanır, üç hoparlörden birini seçersiniz, elektro gitar için bir ses kartı yeter. Limiter hiçbir tepeyi tavanın üstüne bırakmaz; tremolo tempoyu izleyebilir veya sesi sağa sola gezdirir; phaser ve basları ortada tutabilen stereo genişliği de listededir. Her birinin vokal veya davul gibi hazır ayarları vardır ve ayarlarındaki her değişiklik geri alınabilir. Audio Unit ve VST3 eklentileriniz de aynı menüdedir.

Ana çıkışın altındaki **Ölç** (⇧⌘L), şarkıyı çalarken ölçen bir pencere açar: şu anki, son üç saniyedeki ve çalmaya bastığınızdan beri ses yüksekliği (LUFS), en yüksek gerçek tepe, frekansların dağılımı ve sol ile sağın tek hoparlörlü bir telefonda birbirini götürüp götürmeyeceği. Bir çizgi −14 LUFS'u gösterir; müzik platformlarının çoğu şarkıları bu düzeyde çalar.

**Kanal > Kanalları dengele…** (⌥⌘L) ilk miksi yapar. Gümüşay duyduğunuz her kanalı dinler; vokali, davulu, bası ve eşliği adından, enstrümanından ve sesinden ayırt eder, faderleri nereye koyacağını gösterir. Bir kanalın ne çaldığını düzeltirseniz düzeyler ona uyar. İsterseniz eşlik kanalları sağa ve sola yayılır. Davul kanalları kendi aralarındaki dengeyi korur, düzey otomasyonu olan kanallar olduğu gibi kalır. Bu bir başlangıçtır; ⌘Z eski miksi geri getirir.

**Kanal > Kanalı dondur** (⇧⌘F) çok eklentili projelerde Mac'inizi rahatlatır. Gümüşay kanalın enstrümanından ve efektlerinden çıkan sesi kaydeder, onu çalar ve eklentileri bırakır. Ses düzeyi, pan, gönderimler ve susturma çalışmaya devam eder. Kanalda bir kar tanesi görünür; tıklayınca kanal çözülür. Bir notayı, klibi veya efekti değiştirirseniz kanal kendiliğinden çözülür, yani gördüğünüz ile duyduğunuz hep aynıdır.

**Kanal > Efektleriyle sese çevir** (⇧⌘B) seçili klibin kanalını, enstrümanı ve efektleriyle birlikte tek bir ses kaydına çevirir. Kayıt hemen altta kendi kanalında, aynı fader, yön ve gönderilerle durur; ilk kanal susturulur, şarkı aynı duyulur. Sonra onu kesebilir, ilk kanalın sesini açıp geri dönebilir veya projeyi eklentileriniz olmayan birine verebilirsiniz.

**Kanal > Referans şarkıyla karşılaştır…** şarkı çalarken B tuşuyla miksiniz ve bitmiş bir şarkı arasında geçmenizi sağlar. İki sesten yüksek olanı hep daha iyi gelir; bu yüzden Gümüşay ikisini de ölçer ve şarkıyı miksiniz kadar yüksek çalar. Oynatma çizgisinde şarkının neresinin duyulacağını dalga biçimine tıklayarak seçin, örneğin onun nakaratı sizinkinin üzerine gelsin. Şarkı ana çıkışınızdaki efektlerden geçmez; projenize de dışa aktardıklarınıza da girmez.

**Kanal > Tınıyı bir şarkıya yaklaştır…** miksinizi beğendiğiniz bir şarkıyla karşılaştırır ve bas ile tiz arasındaki dengeyi ona yaklaştırır. Pencere ikisini ve sonucu gösterir; ne kadar yaklaşacağını siz seçersiniz. Ortaya çıkan, ana çıkışta her zamanki gibi değiştirebileceğiniz bir ekolayzerdir. Benzer enstrümanlarla çalınmış bir şarkı seçin: konu tınıdır, düzenleme veya ses yüksekliği değil.

Otomasyon A tuşuyla açılır: ses düzeyinin, sağ-solun veya bir efekt ayarının şarkı boyunca nasıl değişeceğini çizersiniz. Nokta eklemek için tıklayın, taşımak için sürükleyin, silmek için çift tıklayın. Elinizle de yazabilirsiniz: W tuşuna basın, şarkıyı çalın, bir faderi veya ayarı oynatın; ilk hareketten bırakana kadar yaptığınız otomasyon olur. Klibin üst köşelerindeki noktalar yumuşak giriş ve bitiş içindir; klibin ses düzeyi Klip menüsündedir.

### Düğmeler ve kaydırıcılar

MIDI klavyeniz veya denetleyiciniz varsa ellerinizle miks yapabilirsiniz. Mikserde bir kanala veya efekt penceresinde bir ayara sağ tıklayın, **MIDI düğmesine bağla…** deyin ve düğmeyi çevirin. **Çalma > MIDI denetleyici…** bir sıra kaydırıcıyı her projenin kanallarına, düğmeleri de çalmaya, kayda ve döngüye verir. Başka bir yerde duran düğme sesi sıçratmaz: ayarın değerine gelene kadar bekler.

### Hazır zincirler

Kanalın **Efekt** menüsü **Hazır zincirler** ile başlar: birlikte tek bir ses kuran birkaç efekt. Açık ve net bir vokal, bir rock solosu, ezilmiş davullar veya sıcak ve yüksek bir şarkı gibi. Kanalın adına ve enstrümanına göre uygun olanlar hemen en üsttedir. Zincir, kanaldaki efektlerin yerine geçer; her ayarını değiştirebilir, ⌘Z ile eskilere dönebilirsiniz. Neredeyse hepsi kanalın önceki hâli kadar yüksektir; böylece ses yüksekliğini değil sesin kendisini karşılaştırırsınız.

**Bu efektleri sakla…** bir kanalın zincirini, kendi eklentilerinizle birlikte, bütün projeleriniz için saklar. **Efektleri kopyala** ve **Efektleri yapıştır** onu başka bir kanala taşır.

### Kanal klasörleri

**Kanal > Klasöre koy…** (⇧⌘G) seçili kliplerin kanallarını bir klasöre koyar. Okuna basıp kapatınca on kanal tek bir dar satıra iner; nerede çaldıkları yine görünür. Klasördeki M ve S, içindeki bütün kanallar için geçerlidir. Kanalları adlarından sürükleyerek klasöre alıp çıkarabilir, klasörün tamamını da başka yere taşıyabilirsiniz; aynısı kanalın menüsündeki **Klasör** altında da vardır. Bir şarkının stem'leri kendi klasörüyle gelir. Klasör sesi değiştirmez; ortak bir efekt için bus kullanın.

**Görünüm > Kanalları yükselt** (⌃⌘+) ve **Görünüm > Kanalları alçalt** (⌃⌘−) bütün kanalların yüksekliğini değiştirir: alçakken bütün grubu bir arada görür, yüksekken bir kaydı tam yerinden kesersiniz. Alçak kanalda adı, düğmeleri ve faderi durur; efektleri mikserdedir (X).

## Ne yapacağını söyleme

**Kanal > Asistana söyle…** (⌘J) isteğinizi kendi sözlerinizle alır: “nakaratı bir kez daha çal, bası biraz kıs”, “vokal hariç her şeyi sustur”, “şarkının sonunu 8 ölçüde kısarak bitir”. Asistan düzeyi ve yönü ayarlar, susturur, solo yapar, efekt ekler ve kaldırır, bir kanalı öbürüne yer açtırır (“vokal girince piyano geri çekilsin”), kanalların adını değiştirir, kanalı çoğaltır veya siler, tempoyu ve tonu değiştirir (“üç yarım ses indir”), bölümleri tekrarlar, taşır ve siler, döngüyü kurar. Notaların nasıl çalındığını değiştirir (“piyano robot gibi, insan çalmış gibi olsun”), enstrümanları bir makama göre akortlar, çalışmanız için şarkıyı yavaş çalar, projenin o anki hâlini adıyla saklar. İlk miksi, yeni bir partiyi, ikinci sesleri, perde, zamanlama ve gürültü düzeltmesini de başlatır (“gitarda uğultu var, temizle”), sessizlikleri çıkarır, tınıyı bir şarkıya yaklaştırır; onlar için alıştığınız pencere açılır. Size bir orkestra eşlik ettirir (“arkaya rock grubu ekle”), Mac'iniz zorlanınca kanalları dondurur ve aradığınız pencereyi açar: notalar, şarkı kâğıdı, sözlü video, ses ölçeri, akort aleti, sesleriniz, referans şarkı veya dışa aktarma.

Bir şeyin nasıl duyulmasını istediğinizi söyleyin, oraya hazır bir efekt zinciri koyar (“Zeynep sıcak ve yakından duyulsun”, “davullar eski kaset gibi olsun”). Kanalları bir klasöre toplar, klasörü kaldırır. Video eklemeyi, altyazılı dışa aktarmayı ve konuşma temizlemeyi de açar. Döngünüzden şarkı kurar (“bundan bir rap parçası yap”), davula nakarattan önce geçiş çaldırır, ağzınızla yaptığınız ritmi davula çevirir, kayıtta değilken çaldığınızı yakalar ve şarkıya not düşer (“7. ölçüye not al: piyano çok yoğun”). Bir şeyin nasıl yapıldığını sorarsanız (“metronom nerede?”) yardımın o sayfasını açar.

![Asistan bir şeyi değiştirmeden önce ne anladığını gösteriyor](docs/images/assistant-tr.png)

Önce ne anladığını satır satır gösterir. Siz onaylamadan bir şey değişmez, tek ⌘Z hepsini geri alır. Yanlış anladığı olur, o yüzden satırları okuyun: [ne sıklıkta olduğu](docs/ARCHITECTURE.md#assistant) ölçüldü.

Model [Qwen3 4B](https://huggingface.co/Qwen/Qwen3-4B) (Apache-2.0). Gümüşay onu onayınızla bir kez indirir (2,3 GB) ve Mac'inizde çalıştırır; isteğiniz hiçbir yere gönderilmez.

## Dışa aktarma ve mastering

**Dosya > Dışa aktar…** (⌘E) şarkıyı 24 bit WAV veya FLAC, CD için WAV (16 bit, 44,1 kHz) ya da M4A olarak yazar. Nerede çalınacağını seçerseniz Gümüşay yol üstünde mastering yapar: yayın platformları için −14, kulüp için −9, radyo ve televizyon için −23 LUFS. Duyulmayan en alt sesleri keser, miksi o yüksekliğe getirir, −1 dB'yi aşacak tepeleri kısar. Bitince dosyanın ses yüksekliğini ve tepelerin ne kadar kısıldığını gösterir. Hedef için miksin duyulur biçimde ezilmesi gerekecekse şarkı daha sessiz kalır ve Gümüşay bunu söyler.

Bu penceredeki **Şarkı bilgileri** dosyanın içine yazılır: başlık, sanatçı, albüm, yıl, tür ve kapak resmi. Müzik çalarlar bunları gösterir, şarkıyı gönderdiğiniz kişinin telefonu da. Gümüşay projenin tonunu ve temposunu, isterseniz sözleri de ekler. Proje hepsini saklar, sanatçı adı bir sonraki şarkınızda hazır gelir.

![Dışa aktarma penceresinde başlık, sanatçı ve kapak](docs/images/export-en.png)

Aynı penceredeki **Her kanal ayrı dosya**, duyduğunuz her kanalı efektleri, düzeyi ve bus gönderimleriyle ayrı bir dosyaya yazar; başka bir stüdyoda miks için. Hepsi aynı yerden başlar, böylece üst üste oturur.

Projenizde döngü varsa **Yalnızca döngü** sadece o bölümü dışa aktarır; ister şarkı olarak, ister her kanalı ayrı dosya olarak. Dosya tam döngü kadar uzundur, bu yüzden bir sampler'da veya başka bir programda boşluksuz tekrarlanır.

**Dosya > DAWproject olarak dışa aktar…** projenin tamamını başka programlar için yazar: Cubase, Studio One ve Bitwig bu biçimi kanallar, klipler, yumuşak geçişler, notalar, düzeyler, gönderimler ve otomasyonla açar. Öbür program yükleyebiliyorsa VST3 ve Audio Unit eklentileriniz de ayarlarıyla birlikte gider. Gümüşay'ın ekolayzeri, kompresörü ve gate'i, öbür programın kendi efektini aynı ayarlarla kullanabileceği biçimde yazılır; tersi de geçerlidir. **Dosya > Aç…** başka programlardan gelen DAWproject dosyalarını aynı biçimde açar: tempoya uydurulmuş döngüler tempoda kalır, sizde olan eklentiler ayarlarıyla gelir. Gümüşay bulamadıklarını adıyla söyler.

## Projeler

Proje, Finder'da tek dosya olarak görünür: `Ad.gumusay`. Bütün sesler içindedir; olduğu gibi başka bir Mac'e taşıyabilir veya yedekleyebilirsiniz. Kanal, klip ve efekt değişiklikleri geri alınabilir. Uygulama beklenmedik biçimde kapanırsa bir sonraki açılışta kaydedilmemiş işinizi kurtarmayı önerir.

**Şablonla başlamak.** Boş bir proje beş hazır düzen sunar: vokal ve gitarlı bir şarkı, bütün bir grup, bir beat, düyek usulüyle hicaz makamında Türk müziği ve biri konuşurken müziği kısılan bir podcast. Her birinin kanalları, girişleri, efektleri ve ortak yankısı hazırdır; hepsinin ayarını değiştirebilirsiniz. **Dosya > Şablon olarak sakla…** kendi projenizi de böyle saklar: kanallar, efektler, enstrümanlar ve tempo kalır, müzik gitmez. Şablonunuz ötekilerin yanında ve **Dosya > Şablondan yeni proje** menüsünde durur.

**Dosya > Eski hâlleri…** (⌥⌘S) projenin önceki hâllerini gösterir. Her kaydettiğinizde Gümüşay oradaki hâli saklar: son günün hepsini, sonra her günün ve her ayın son hâlini. Birine “Müzisyenlere giden” gibi bir ad verirseniz siz silene kadar kalır. Geri dönmek açık projedeki herhangi bir değişiklik gibidir, ⌘Z sizi yeniden ileri götürür. Hâller aynı ses dosyalarını paylaştığı için az yer tutar.

### Emeğiniz güvende

Siz çalışırken Gümüşay projenin bir kopyasını tutar. Uygulama veya Mac beklenmedik biçimde kapanırsa sonraki açılışta o kopyayı, süren kaydıyla birlikte önünüze getirir. Bir proje açılırken bir eklenti uygulamayı kapatırsa projeyi eklentisiz açabilirsiniz; eklentilerin ayarları sonrası için durur.

Projeyi açıkken Finder'da taşıyabilir veya adını değiştirebilirsiniz. Bir ses dosyası kaybolduysa kalan her şey yine kaydedilir ve Gümüşay dosyanın adını söyler: eski yerine koyup yeniden kaydedin. USB bellekten eklediğiniz sesler hemen kopyalanır. Uzun süren her iş, ilerlemesinin yanındaki düğmeyle durdurulabilir.

### Bir şarkıda birlikte çalışmak

**Dosya > Başka projeden kanal ekle…** (⌃⌘I) başka bir projeden kanal alır: klipleri, enstrümanı, efektleri, klasörü ve gönderdiği bus'larla, tempo farklı olsa da aynı ölçülere.

İki kişi böylece sunucu olmadan aynı şarkıda çalışabilir. Projenin bir kopyasını AirDrop'la veya ortak bir klasörle arkadaşınıza verin, ikiniz de devam edin. Kopya geri gelince burada seçin: Gümüşay kanalları tanır, hangilerinin yeni olduğunu, ötekilerde neyin farklı olduğunu “klipler, ses düzeyi” diye söyler ve bunları işaretler. Kanallar sizinkilerin altına gelir, böylece ikisini de dinleyebilirsiniz; isterseniz sizinkilerin yerine geçer. ⌘Z sizinkileri geri getirir. Bölümler, akorlar ve sözler de gelebilir; master ve bus'larınız olduğu gibi kalır.

![Arkadaşınızın kopyasında ne farklı](docs/images/tracks-from-en.png)

**Görünüm > Notlar** (⌃⌘N) unutmak istemediğinizi veya ötekine söyleyeceğinizi saklar: şarkının bir yerine “bas burada çok yüksek giriyor” ya da bütününe bir not. Cetveldeki küçük balon notun yerini gösterir, tıklayınca oraya gidersiniz. Biteni işaretleyin. Notlar projeyle birlikte gider, bir bölümü taşıdığınızda müzikle birlikte taşınır; arkadaşınızın kopyasındaki notlar sizinkilere eklenir, ikisinde de olanın yenisi kalır.

![Şarkıdaki notlar](docs/images/comments-en.png)

### Yardım ve kısayollar

**Yeni misiniz?** Boş pencerede **Önce bir örnek şarkı dinleyin**'e tıklayın veya **Yardım > Örnek şarkıyı aç**'ı seçin. Bu uygulamanın araçlarıyla yapılmış bütün bir şarkıdır: orkestra, ezgi, bölümler ve davul geçişleri. Üstündeki notlar neleri deneyebileceğinizi söyler; ne değiştirirseniz değiştirin, aslı hep burada durur.

![Açıklama notlarıyla örnek şarkı](docs/images/example-en.png)

**Yardım > Gümüşay Yardım** (⌘?) bu metni internet olmadan da uygulamanın içinde açar. Konuyu bulmak için “gürültü” veya “makam” gibi bir söz yazın; anlatılan komutları altındaki düğmelerle açın. Yardım menüsündeki arama alanı da konuları bulur. **Yardım > Klavye kısayolları** (⌘/) bütün tuşları listeler.

Ok tuşları klipten klibe gider: aynı kanalda, üsttekine ve alttakine; ⇧ ile öncekiler de seçili kalır. **M** seçili kliplerin kanallarını susturur, **S** yalnız onları çalar. Bir kanalın adına tıklamak onu Kanal menüsündeki komutlar için seçer.

Vuruş ızgarasında oklar kutudan kutuya gider, Return oraya bir vuruş koyar veya kaldırır, ⌥Return ne kadar sert çalınacağını değiştirir. Piano roll'da ← ve → bir nota bulur, ⌥← ve ⌥→ sonrakine gider; ardından oklar notayı taşır. VoiceOver denetimleri, klipleri, notaları ve kutuları okur ve onlara basabilir.

**Yardım > Sorun bildir…** sizin için bir rapor hazırlar: sizin sözlerinizle ne olduğu, sürümler ve Gümüşay beklenmedik biçimde kapandıysa macOS'un tuttuğu kayıt. Her sözcüğünü görürsünüz ve kendiliğinden hiçbir şey gönderilmez: raporu kopyalayın veya GitHub'da açıp kendi hesabınızla gönderin. Projelerinizin, kanallarınızın ve dosyalarınızın adları raporda yoktur.

![Göndermeden önce gördüğünüz rapor](docs/images/problem-en.png)

**Gümüşay > Gümüşay Hakkında** sürümü ve fazlasını gösterir: her sürümün getirdikleri, internet yokken de (**Yardım > Yenilikler** aynı yeri açar), uygulamanın verilerinizle ne yaptığı ve internete ne zaman bağlandığı, üzerine kurulduğu projeler ve lisansları.

![Uygulama hakkındaki pencere](docs/images/about-en.png)

## Kurulum

Apple silicon işlemcili bir Mac ve macOS 15 Sequoia veya üstü gerekir.

```bash
brew tap alptekinsunnetci/gumusay https://github.com/alptekinsunnetci/Gumusay
brew install --cask alptekinsunnetci/gumusay/gumusay
```

Disk görüntüsünü [sürümler sayfasından](https://github.com/alptekinsunnetci/Gumusay/releases/latest) da indirebilirsiniz. Uygulama henüz Apple onaylı (notarized) olmadığı için macOS indirilen kopyanın ilk açılışını engeller; **Sistem Ayarları > Gizlilik ve Güvenlik > Yine de Aç** ile izin verin. Homebrew ile kurulumda bu adım gerekmez.

## Güncelleme

**Gümüşay > Güncellemeleri denetle…** yenilikleri gösterir ve yeni sürümü kurar. Uygulama kendini değiştirmeden önce indirilen dosyayı yayımlanan SHA-256 sağlamasıyla karşılaştırır; yeni kopyanın kimliğini, sürümünü ve kod imzasını denetler, sonra yeniden açılır. Yeni sürüm var mı diye günde bir kez kendisi de bakar; bunu Ayarlar'dan kapatabilirsiniz. `brew upgrade --cask gumusay` da çalışır.

## Durum

Gümüşay 1.0 ile kararlı oldu: onunla kaydettiğiniz her projeyi sonraki sürümler de açar. 1.0 sonrası için planlananlar: kullanma hakkınız olan bir modelle ses dönüştürme ve bir şarkı üzerinde aynı anda çalışma. Bir şey yanlış veya eksikse **Yardım > Sorun bildir…** ile ya da bir [issue](https://github.com/alptekinsunnetci/Gumusay/issues) açarak bildirin.

| Sürüm | İçerik | Durum |
| --- | --- | --- |
| 0.0.1 | Kurulum ve güncelleme | Yayımlandı |
| 0.0.2 | Ses motoru: ses dosyalarını çalma ve miksleme, Audio Unit efektleri, WAV dışa aktarma | Yayımlandı |
| 0.0.3 | MLX ile 6 stem'e kadar ayrıştırma, ayrı süreçte | Yayımlandı |
| 0.0.4 | Proje dosyası, klip düzenleme, geri alma, çökme sonrası kurtarma | Yayımlandı |
| 0.0.5 | Çok kanallı kayıt ve dinleme, ses aygıtı seçimi | Yayımlandı |
| 0.1 | Tempo, metronom, ön sayım, döngü ve ızgara | Yayımlandı |
| 0.2 | Bus, gönderim ve ana çıkışlı mikser, yumuşak geçişler, otomasyon, VST3 efektleri | Yayımlandı |
| 0.3 | Piano roll ve enstrümanlar | Yayımlandı |
| 0.3.1 | MIDI klavyeden ve Mac'in tuşlarından kayıt, MIDI dosyaları | Yayımlandı |
| 0.3.2 | Sesten MIDI'ye | Yayımlandı |
| 0.4 | Projeyi dinleyen yapay zekânın yazdığı partiler | Yayımlandı |
| 0.5 | Hedef ses yüksekliğine göre mastering, M4A dışa aktarma | Yayımlandı |
| 0.6 | DAWproject ile başka programlarla proje alışverişi | Yayımlandı |
| 0.7 | Şarkının temposunu, ölçülerini ve tonunu bulma | Yayımlandı |
| 0.8 | Başka hız ve perdeler; tempoya uyan klipler | Yayımlandı |
| 0.9 | Kes, kopyala, yapıştır; her kanal için ayrı dosya | Yayımlandı |
| 0.10 | Yapay zekânın tariften ve sözlerden yazdığı şarkılar | Yayımlandı |
| 0.11 | Yapay zekâ birkaç deneme başlatır, şarkıya en uygun olanı sürdürür | Yayımlandı |
| 0.12 | Çoğaltılabilen, taşınabilen ve silinebilen şarkı bölümleri | Yayımlandı |
| 0.13 | Müziğinizin üstüne yapay zekânın söylediği sözler | Yayımlandı |
| 0.14 | DAWproject dosyalarında ayarlarıyla eklentiler ve tempoya uydurulmuş döngüler | Yayımlandı |
| 0.15 | Döngüde üst üste kayıt ve her satırın en iyisini seçme | Yayımlandı |
| 0.16 | Yapay zekânın denemeleri kayıt olarak, çıtırtısız geçişler | Yayımlandı |
| 0.17 | Şarkının akorları: bulma, düzeltme, çaldırma | Yayımlandı |
| 0.18 | Yolda temposu ve ölçüsü değişen şarkılar | Yayımlandı |
| 0.19 | Metronomsuz çalınan şarkıları izleyen ızgara | Yayımlandı |
| 0.20 | Kendi efektleri: ekolayzer, kompresör, gate, reverb, delay, chorus ve drive | Yayımlandı |
| 0.21 | Enstrümanların sesini ayarlama; davul setinde her grup için ayrı düzey | Yayımlandı |
| 0.22 | Her sesten enstrüman yapma | Yayımlandı |
| 0.23 | DAWproject dosyalarında ekolayzer, kompresör ve gate | Yayımlandı |
| 0.24 | Davul döngüsünün vuruşlarını tuşlara dağıtma | Yayımlandı |
| 0.25 | İlk miks: kanalların çaldığına göre düzey ve yön | Yayımlandı |
| 0.26 | Söylediğinizi projede yapan asistan | Yayımlandı |
| 0.27 | Vokaller doğru perdede | Yayımlandı |
| 0.28 | Davullar ve gitarlar zamanında | Yayımlandı |
| 0.29 | Kendi sesinizden ikinci sesler | Yayımlandı |
| 0.30 | Asistan perdeyi ve zamanlamayı düzeltir, ikinci ses ekler | Yayımlandı |
| 0.31 | Kayıtlarda daha az gürültü | Yayımlandı |
| 0.32 | Kanalı efektleriyle sese çevirme | Yayımlandı |
| 0.33 | Sessizlikleri çıkarma ve ters çalan klipler | Yayımlandı |
| 0.34 | Beğendiğiniz bir şarkının tınısı | Yayımlandı |
| 0.35 | Asistan gürültüyü azaltır, sessizlikleri çıkarır, kanalı sese çevirir, tınıyı yaklaştırır | Yayımlandı |
| 0.36 | Sert “s” sesleri için de-esser | Yayımlandı |
| 0.37 | Davullar için vuruş ızgarası ve hazır ritimler | Yayımlandı |
| 0.38 | Darbuka, bendir ve öbür el davulları, yeni usuller | Yayımlandı |
| 0.39 | Notaların çalınışını şekillendirme: ızgara, swing, dinamik, legato, tıngırdatma, arpej | Yayımlandı |
| 0.40 | Projenin eski hâlleri | Yayımlandı |
| 0.41 | FLAC, CD için WAV ve yalnızca döngüyü dışa aktarma | Yayımlandı |
| 0.42 | Ducker: bir kanal öbürüne yer açar | Yayımlandı |
| 0.43 | Çalışma hızı: perdesi değişmeden yavaş çalma | Yayımlandı |
| 0.44 | Çalarken ses yüksekliği, frekans ve mono ölçeri | Yayımlandı |
| 0.45 | Sustain pedalı, pitch bend ve modülasyon: kayıt, çizim, aktarım | Yayımlandı |
| 0.46 | Kanallara renk, çoğaltma ve fareyle taşıma | Yayımlandı |
| 0.47 | Gitar, bas, bağlama ve başka enstrümanlar için akort aleti | Yayımlandı |
| 0.48 | Makamlar: enstrümanlarda, perde düzeltmede ve akort aletinde komalı perdeler | Yayımlandı |
| 0.49 | Büyük projelerde takılmayan pencere | Yayımlandı |
| 0.50 | Gitar amfisi, limiter, tremolo, phaser ve stereo genişliği | Yayımlandı |
| 0.51 | Başka tonda şarkılar ve daha çok şey bilen asistan | Yayımlandı |
| 0.52 | Şarkı sözleri: sesten yazılır, kelime kelime gösterilir | Yayımlandı |
| 0.53 | Şarkı kâğıdı: sözler, akorlar ve kapo kâğıtta | Yayımlandı |
| 0.54 | MIDI denetleyicilerin düğme ve kaydırıcıları | Yayımlandı |
| 0.55 | Fader ve düğmeleri oynatarak yazılan otomasyon | Yayımlandı |
| 0.56 | Bütün klavye kısayolları bir pencerede | Yayımlandı |
| 0.57 | Hazır akor yürüyüşleri ve 24 tarzda eşlik eden orkestra | Yayımlandı |
| 0.58 | Döngü ve sesler için, onları şarkıya uyduran bir tarayıcı | Yayımlandı |
| 0.59 | 9/8 ve başka usuller için metronom, hızlanan döngü | Yayımlandı |
| 0.60 | Nota kâğıdı: yazdırılacak partisyon ve partiler, MusicXML | Yayımlandı |
| 0.61 | Nota kâğıdında makamlar, koma işaretleriyle | Yayımlandı |
| 0.62 | Başka programların notalarını açma (MusicXML) | Yayımlandı |
| 0.63 | Söz ve karaoke videoları | Yayımlandı |
| 0.64 | Yeni projeler için şablonlar | Yayımlandı |
| 0.65 | Bir yerin üzerine kayıt (punch in/out) | Yayımlandı |
| 0.66 | Miksi bir referans şarkıyla karşılaştırma | Yayımlandı |
| 0.67 | Kanal dondurma | Yayımlandı |
| 0.68 | Orkestra ekleyen, kanal donduran ve pencere açan asistan | Yayımlandı |
| 0.69 | Konuşmayı sözcüklerinden düzenleme, “ııı”sız ve uzun sessizliksiz | Yayımlandı |
| 0.70 | Bir videonun sesi, görüntüsüyle birlikte | Yayımlandı |
| 0.71 | Görüntüye işlenen altyazılar, dikey ve kare videolar | Yayımlandı |
| 0.72 | Uygulamanın içinde, aranabilen ve komutları açan yardım | Yayımlandı |
| 0.73 | Kanal klasörleri | Yayımlandı |
| 0.74 | Hazır efekt zincirleri ve kendi zincirleriniz | Yayımlandı |
| 0.75 | Tınıları, klasörleri, videoları ve yardımı bilen asistan | Yayımlandı |
| 0.76 | Alçak ve yüksek kanallar; notalarda ve MIDI dosyalarında enstrümanlar | Yayımlandı |
| 0.77 | Ok tuşlarıyla klipten klibe, M ve S tuşları, VoiceOver için adlar | Yayımlandı |
| 0.78 | Kolay çalma: yalnız şarkıya uyan notalar, tek tuşla akorlar | Yayımlandı |
| 0.79 | Çalarken arpej, şarkıyla aynı tempoda | Yayımlandı |
| 0.80 | Ağızla yapılan ritim davul notası olur | Yayımlandı |
| 0.81 | Başka projeden kanal alma ve bir şarkıda birlikte çalışma | Yayımlandı |
| 0.82 | Şarkıya not düşme | Yayımlandı |
| 0.83 | Kayıt kapalıyken çalınanı yakalama | Yayımlandı |
| 0.84 | Döngüden bütün bir şarkı | Yayımlandı |
| 0.85 | Davul geçişleri | Yayımlandı |
| 0.86 | Şarkı kuran, davula geçiş çaldıran ve not alan asistan | Yayımlandı |
| 0.87 | Dışa aktarılan dosyada başlık, sanatçı, kapak ve sözler | Yayımlandı |
| 0.88 | Başka bir klibin hissiyle çalınan notalar | Yayımlandı |
| 0.89 | Sorun bildirme | Yayımlandı |
| 0.90 | Başlamak için örnek bir şarkı | Yayımlandı |
| 0.91 | Bir sesin gür ve hafif cümlelerini eşitleme | Yayımlandı |
| 0.92 | Ezginize uyan akorlar | Yayımlandı |
| 0.93 | Uygulama hakkında pencere: yenilikler, gizlilik, teşekkürler ve lisanslar | Yayımlandı |
| 0.94 | macOS'un sıkılaştırılmış çalışma ortamı | Yayımlandı |
| 0.95 | Taşınan projeler, eksik dosyalar ve çöken eklentiler iş kaybettirmez; uzun işler durdurulabilir | Yayımlandı |
| 0.96 | Klavye ve VoiceOver ile daha fazlası, menülerde daha çok komut, daha açık mesajlar | Yayımlandı |
| 1.0 | İlk kararlı sürüm | Yayımlandı |

Derleme, mimari ve katkı bilgileri: [README.md](README.md#building), [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md), [docs/REFERENCES.md](docs/REFERENCES.md), [CONTRIBUTING.md](CONTRIBUTING.md). Lisans: [AGPL-3.0](LICENSE).
