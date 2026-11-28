# Yapı işi: kabul edilen plan

Kaynak: [research/TRAYCER.md](research/TRAYCER.md) › 5. Bu dosyada yalnızca kullanıcıyla tek tek konuşulup **kabul edilen** adımlar var. Geliştirme ayrı bir oturumda, bu dosyaya göre yapılır.

Her adım için geçerli:

- Davranış değişmez; sadece kodun ya da dokümanın düzeni değişir.
- Testler en sonda bir kez çalışır ve yeşil biter (`CLAUDE.md` › Commands).
- Commit'te adım adı geçer: `refactor(session): spec saves itself (R2)`.
- Burada yazmayan bir karar gerekirse kendin verme, kullanıcıya sor.

| Adım | Durum |
| --- | --- |
| R1 · ROADMAP › Status'u ayıklamak | Kabul edildi |
| R2 · `spec` kendini kaydetsin | Kabul edildi |
| R3 · `Git` ve `GitHubCLI` arka planda | Kabul edildi |
| R4 · Kalan dosya işleri store'larda | Konuşuluyor |
| R5–R10 | Konuşulmadı |

## R1 · ROADMAP › Status'u ayıklamak

### Sorun

`docs/ROADMAP.md` › Status "proje şu an nerede?" sorusuna cevap vermeli. Her iş bitince sona bir paragraf eklendiği ve hiçbiri silinmediği için v0.1'den bugüne yaklaşık 100 paragraflık (45 KB) bir günlüğe döndü, tarih sırası da karışık. `CLAUDE.md` her oturumun başında bunu okuttuğu için her oturum işe başlamadan yaklaşık 11 bin token harcıyor.

### Bu bir taşıma değil, ayıklama

Paragrafların içinde üç tür bilgi karışık. Her paragraf okunur ve hangisine ait olduğuna karar verilir. **Hiçbir şey silinmez.**

| Tür | Örnek | Nereye |
| --- | --- | --- |
| Geçmiş | "v0.2 yayınlandı, build 242", "8.3 bitti, 268 test yeşil" | `docs/HISTORY.md`, tarih sırasıyla |
| Hâlâ geçerli kural ya da ders | Agent'lar `/Applications/Mel.app`'e ve `com.kaanf.mel` ayarlarına dokunmaz; split view sütunlarında ScrollView dışında `fixedSize(vertical)` yok; izin yolları mutlak; bileşik `Verify` script ister | Kural ise `CLAUDE.md` ya da `DESIGN.md` |
| Ölçüm | Build'de Mel'in terminale göre %57 daha az token kullanması; Opus / Sonnet karşılaştırması | `docs/research/` |
| Açık iş | Dosya/klasör merge çakışmasından sonra kalan `~HEAD` kopyaları; gerçek run ile yeniden kaydedilmemiş prompt değişiklikleri; "Debug build'de bakılmadı" notları | Status'ta kalır |

### Yapılış

1. Her paragrafın hangi gruba ve hangi dosyaya gittiğini bir liste olarak kullanıcıya göster, onay al. Taşımaya ondan sonra başla.
2. "Bu hâlâ açık mı, kapandı mı?" sorusunda emin olmadığını kullanıcıya sor; koda bakarak kapandığını doğrulayabiliyorsan doğrula, tahmin etme.
3. `docs/HISTORY.md`'ye yalnızca commit mesajından ve `CHANGELOG.md`'den anlaşılmayanı yaz: neden öyle karar verildi, gerçek run'da ne ölçüldü, ne denenip vazgeçildi.

### Yeni Status

Sadece üç başlık:

- **Son sürüm:** numara, tarih, release bağlantısı.
- **`main`'de, yayınlanmamış:** kısa maddeler.
- **Açık takipler:** kısa maddeler.

### Yeniden dolmaması için `CLAUDE.md` kuralı

"Keep the Status section current" satırının yerine:

- Status'a eklenmez, yeniden yazılır. İş bitince ilgili satır güncellenir ya da silinir.
- Yalnızca üç başlık vardır (yukarıda). Uymayan bir şey Status'a yazılmaz.
- Kayda değer bir iş `docs/HISTORY.md`'ye eklenir; o dosya oturum başında okunmaz.
- Kalıcı bir ders ait olduğu dokümana yazılır, günlüğe değil.
- Sürüm çıkınca "yayınlanmamış" listesi boşalır (bilgisi `CHANGELOG.md`'ye girmiştir).
- Status 30 satırı geçmez. Geçiyorsa bir şey yanlış yere yazılmıştır.

### Bitti sayılır

- Status 30 satır altında.
- Eski Status'taki her paragrafın nereye gittiği belli; hiçbiri kaybolmadı.
- `CLAUDE.md`'deki yeni kural yerinde.
- Kodda değişiklik yok.

## R2 · `spec` kendini kaydetsin

### Sorun

`SpecSession` `spec`'i her değiştirdiğinde arkasından elle `persist()` çağırıyor (60 yer). `persist()` iki iş yapar: `app?.update(spec)` ile kenar çubuğuna yeni hali verir ve `store.saveState(spec)` ile `.mel/state.json`'a yazar. Bir çağrı unutulursa hata çıkmaz: kenar çubuğu eski durumu gösterir, uygulama kapanınca değişiklik kaybolur.

### Yapılacak

- `spec` değişince bu iki iş kendiliğinden yapılır: `private(set) var spec: Spec { didSet { persist() } }`.
- 60 elle `persist()` çağrısı silinir.
- `persist()` bugünkü gibi `io` zincirinden geçer; durum dosyası, spec dosyalarının yazılmasından sonra kaydedilmeye devam eder.

### Kontrol edildi

- `SpecStore.saveState` kısa aralıktaki çağrıları zaten tek yazmaya birleştiriyor (debounce). Otomatik kayıt diske fazla yazma getirmez.
- `didSet` `init` içinde çalışmaz; açılışta gereksiz kayıt olmaz. `preview` oturumlarında `store` nil, kayıt zaten yapılmaz.

### Geliştirirken bak

- `spec`'in bilerek kaydedilmeden değiştirildiği bir yer varsa kullanıcıya sor. Bu planı yazarken görülmedi.

### Bitti sayılır

- `SpecSession`'da elle `persist()` çağrısı kalmadı.
- `BoardSessionTests` ve `EndToEndTests` yeşil.
- Kullanıcı için davranış değişmedi.

## R3 · `Git` ve `GitHubCLI` arka planda

### Sorun

`Git` (`MelSystem/Git.swift`) ve `GitHubCLI` (`MelSystem/GitHub.swift`) fonksiyonları senkron: bir süreç başlatıp bitmesini bekliyorlar. Ana aktörü boş tutmak için her çağıran onları `Task.detached { … }.value` ile sarıyor, öncesinde de `folder`, `branch`, `excluded` gibi değerleri yerel değişkenlere kopyalıyor. Bu kalıp `SpecSession`'da 23, `AppState`'te 7 yerde tekrar ediyor. Bir yerde sarmak unutulmuş: Run, `Git.isRepository`'yi ana aktörde çağırıyor (`SpecSession.swift:1260`); git yavaşsa pencere donar.

### Yapılacak

- Süreç başlatan her fonksiyon `async` olur ve kendisi ana aktörün dışında çalışır. `Git.run` ve `GitHubCLI.run` bunun tek yeri olur.
- Fonksiyonları `@concurrent` ile işaretle. Uygulama hedefinde `SWIFT_APPROACHABLE_CONCURRENCY = YES` ve `SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor` açık; orada `nonisolated async` bir fonksiyon çağıranın aktöründe, yani ana aktörde çalışır. `@concurrent` bunu her ayarda önler (örnek: `MarkdownBlocksView.swift:5`).
- Çağıranlar `try await Git.head(at: folder)` yazar; `Task.detached` sarmalları ve yerel kopyalar silinir.
- Birkaç git çağrısını tek `Task.detached` içinde birlikte yapan yerler (örneğin branch okuyup değiştirmek, çakışmaya bakıp merge etmek) art arda `await`'e döner. Sıra aynı kalır.

### Senkron kalanlar

Süreç başlatmayan, `.git` içinden küçük bir dosya okuyan yardımcılar senkron kalır: `Git.branch` (`.git/HEAD`), `Git.origin` (`.git/config`), `gitDirectory`, `language`, `isAvailable`. `AppState.init` → `load` bunları senkron kullanıyor; `async` yapmak `init`'i değiştirmeyi gerektirir ve okuma zaten çok kısa.

### Bu adımda yok

`Task.detached` içindeki dosya işleri (örneğin `AppState`'te `FileManager.trashItem`) R4'ün konusu. R3 yalnızca git ve `gh`.

### Bitti sayılır

- `Mel/Session` içinde git ya da `gh` için `Task.detached` kalmadı.
- `Git.isRepository` ana aktörde çağrılmıyor.
- `GitHubCLITests`, `SystemTests`, `EndToEndTests` (`featureShipsThroughGitHub` dahil) yeşil.
