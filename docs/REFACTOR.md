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
| R4 · Kalan dosya işleri store'larda | Kabul edildi |
| R5 · "Mel şu an ne yapıyor" için tek değer | Kabul edildi |
| R6 · `run(…)`'ı üçe bölmek | Kabul edildi |
| R7 · Hatalar yerine göre | Kabul edildi |
| R8 · Task durumu yalnızca `MelSpec`'ten değişsin | Kabul edildi |
| R9 · `Spec`'in build alanlarını gruplamak | Beklemede, yapılmayacak |
| R10 · `SpecSession`'ı dosyalara bölmek | Kabul edildi |

### Sıra

Her satır bir oturum ya da bir commit grubu; sonraki satır öncekinin üstüne kurulur.

1. **R1** (sadece doküman).
2. **R2, R3, R4, R8** birlikte: küçük ve mekanik. Sonunda tüm testler bir kez.
3. **R5**, sonra **R6**, sonra **R7**: session'ın çekirdeği. Her biri ayrı commit; testler her birinin sonunda.
4. **R10**: en son, R2–R8 kodu kısalttıktan sonra.

R9 beklemede, sıraya girmiyor.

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

## R4 · Dosya işleri tek kapıdan

### Sorun

Dosya işlerinin kapısı `SpecStore` ve `ProjectStore`. Spec dosyaları bu yoldan arka planda yazılıyor, ama bazı yerler store'u atlıyor ya da store'u ana aktörde senkron çağırıyor. Bulunanlar, önemliden aza:

| Yer | Ne oluyor |
| --- | --- |
| `ProjectSettingsSheet.swift:52, 108–118` → `AppState.projectSpecAreas` (`:272`), `allowedRules` (`:499`) | View her çizildiğinde `specs/current/`'ı ve `.mel/allowed.txt`'yi diskten okuyup parse ediyor |
| `SpecSession.swift:345` (`ask`) ve `:1315` (`run`) | Build'deki her izin sorusunda `ProjectStore.readAllowed` yeniden okunuyor |
| `SpecSession.swift:1307–1308` | Task'ın check script'i ana aktörde yazılıyor (`FileManager.createDirectory`, `Data.write`) |
| `SpecSession.swift:1654–1663` (`writeAgentsMD`) | `AGENTS.md` ana aktörde okunup yazılıyor |
| `SpecSession.swift:1384–1389` (`updateProjectSpec`) | `projectSpec` (`:1696`, her erişimde disk okur) ve değişecek dosyaların eski hali ana aktörde okunuyor |
| `AppState.swift:261–268` | Kural ekle / sil ve ardından `readContext` ana aktörde |
| `AppState.swift:324, 337` (`rename`) | Klasör taşıma (`moveItem`) ana aktörde |
| `AppState.swift:501–511` | İzinli komut ekle / sil ana aktörde |
| `AppState.swift:192, 198` | `isEmpty`, `readProjectSpec` ana aktörde |

### Yapılacak

- Bu işler store metotları olur ve R3'teki gibi `@concurrent async` çalışır. `Mel/` içinde `FileManager` ile dosya taşıma, yazma ve `Data.write` / `String(contentsOf:)` kalmaz.
- View'ların gösterdiği disk bilgisi `AppState`'te saklanan değer olur: proje başına izinli komutlar ve `specs/current/` alan sayısı. Proje açılınca ve Mel bunları değiştirince yeniden okunur; view'lar diske hiç gitmez. `allowedChanges` sayacı bununla gereksiz kalır, silinir.
- `SpecSession` izinli komutları build run'ı başlarken bir kez okur, run boyunca onu kullanır; Mel'in kendisinin eklediği kural (Always allow) bu kopyaya da eklenir.
- `SpecSession.projectSpec` hesaplanan özellik olmaktan çıkar; gerektiğinde store'dan `await` ile okunur.

### Olduğu gibi kalan

- `SpecSession.init`'te spec dosyalarının ve `DECISIONS.md`'nin bir kez okunması (küçük, açılışta bir kere).
- `AppState.init` → `load` içindeki `readContext` (açılışta bir kere; `init`'i değiştirmeyi gerektirir).
- `homeDirectoryForCurrentUser` ve `fileExists` gibi disk okumayan ya da anlık kontroller.

### Bitti sayılır

- `Mel/Views` içinde hiçbir view body'si diske gitmiyor.
- Build sırasında bir izin sorusu `.mel/allowed.txt`'yi okumuyor.
- `ProjectStoreTests`, `SpecStoreTests`, `AppStateTests`, `EndToEndTests` yeşil.

## R5 · "Mel şu an ne yapıyor" için tek değer

### Sorun

`SpecSession`'ın o an ne yaptığı ayrı alanlarda tutuluyor: `isRunning`, `draftKind`, `telling`, `tellingTask`, `rewriting`, `runningTask`, `isResolving`, `isMerging`. Hangilerinin birlikte doğru olabileceği `guard`'lara dağılmış (`SpecSession.swift:264`, `:731`, `:1117`, `:1258`, `:1532`). Sonuçları:

- Bir `guard` eksik kalabiliyor. Örnek: `tell` (`:731`) `isRunning`'e bakıyor, `isMerging`'e bakmıyor; merge sırasında Tell Mel'i kod engellemiyor (arayüzde ulaşılabilir mi, bakılmadı).
- `received` (`:238`) gelen metnin ne olduğunu alanlardan çıkarıyor (`draftKind == nil && telling != nil` → change cevabı).
- Her yeni özellik yeni bir alan ve her `guard`'a yeni bir satır demek; `preview(…)` (`:1818`) her alan için bir parametre büyüyor.

### Yapılacak

Tek bir değer, aynı anda yalnızca bir durum:

```swift
enum Work: Hashable {
    case idle
    case intake
    case drafting(DocKind)
    case changing(request: String?, task: Int?)   // Tell Mel (request) ya da kart cevapları (nil)
    case rewriting(DocKind)
    case checkingPlan
    case building(task: Int)
    case resolving
    case merging                                  // pull request merge ya da yerel merge
}
private(set) var work: Work = .idle
```

Adımlar, bu sırayla:

1. `work` eklenir ve her işin başında / sonunda ayarlanır. Eski alanlar silinmez, `work`'ten hesaplanan özelliklere döner (`isRunning`, `runningTask`, `telling`, `tellingTask`, `rewriting`, `isResolving`, `isMerging`). View'lar değişmez.
2. `guard`'lar `work`'e bakar: bir agent run'ı ya da merge yalnızca `work == .idle` iken başlar.
3. `received` metnin ne olduğunu `work`'ten okur (`drafting` → taslak, `changing` → change cevabı).
4. View'lar gerektiğinde `work`'ü doğrudan okur; kimsenin okumadığı hesaplanan alanlar silinir. `draftKind` (özel) tamamen gider.
5. `preview(…)` eski alanların parametreleri yerine tek `work:` alır.

### Ayrı kalanlar

- `checking: Set<Int>`: task'ların `Verify` komutları. Agent değil, birden fazlası aynı anda çalışabilir; bir durum değil, bir küme.
- `runsRest`: tek bir iş değil, task'ları art arda başlatan bir mod. İçindeyken `work` sırayla `building(1)`, `building(2)` … olur.
- `AppState.runningSpecID` / `isAgentBusy`: spec'ler arası "aynı anda tek agent" kilidi. Değişmez.

### Geliştirirken bak

- `runBoard` adımlar arasında (`draft` bitti, `change` başlamadı) bugün `isRunning`'i kısa bir an `false` yapıyor. `work` da arada `.idle` olur; bugünkü davranış budur, değiştirme.
- Tek davranış farkı: bugün merge sırasında Tell Mel ya da Run'ı kod engellemiyor; 2. adımdan sonra merge bitene kadar bekler. **Kullanıcı onayladı (2026-11-28)**, ayrıca sorma.

### Bitti sayılır

- "Ne yapılıyor" bilgisi yalnızca `work`'te saklanıyor; eski alanlar ya hesaplanan ya da silinmiş.
- Agent run'ı başlatan her yol aynı tek koşula bakıyor.
- `preview(…)` en az 6 parametre kaybetti.
- `BoardSessionTests`, `EndToEndTests` yeşil.

## R6 · `run(…)`'ı üçe bölmek

### Sorun

`SpecSession.run(_:step:resume:persist:tools:quick:build:)` (`SpecSession.swift:262–335`) üç farklı türde Claude Code run'ına hizmet ediyor:

| Tür | Çağıranlar | Kendine özgü |
| --- | --- | --- |
| Kısa run | intake (`:174`), plan kontrolü (`:1035`) | Konuşma saklanmaz (`persist: false`), kendi efor ayarı (`quick`), kontrolde araç yok |
| Spec konuşması | `converse` (`:376`) → taslak (`:552`), change (`:650`), rewrite | `spec.conversation` sürdürülür ve oturum id'si kaydedilir; model ve araçlar her turda aynı (OQ #36) |
| Build run'ı | task (`:1316`), merge çakışması (`:1545`, task 0) | `BuildAccess`, izin soruları (`ask`), 200 adım sınırı, oturum id'si ve token task'ın run'ına yazılır, `denied` toplanır |

Tür, parametre birleşiminden anlaşılıyor. Build bilgisi döngü içinde zorla açılıyor (`build!`, `:288`). Bir türün kuralı değişirken diğer ikisi aynı `switch`'in içinde.

### Yapılacak

- Üç adı açık fonksiyon:
  - `quickRun(_ prompt:, step:, effort:, tools:)`
  - `converse(_ prompt:, step:)` (bugünkü sarmal, artık ortak döngüyü doğrudan kullanır)
  - `buildRun(_ prompt:, task:, access:, resume:)`
- Ortak kısım tek özel fonksiyonda kalır: `isAgentBusy` / runner kontrolü, `AgentRequest` kurmak, olayları okumak (metin, adım, kullanım, bitti, hata), sonunda açık izin sorularını kapatmak ve runner'ı temizlemek. Türe özgü işler (oturum id'sini nereye yazacağı, adım sınırı, token'ın task'a yazılması) her fonksiyonun içinde ya da ortak döngüye verilen küçük bir kapanışta durur.
- `build!` ve `(task:access:)` tuple'ı kalmaz.
- R5'teki `work` bu fonksiyonlarda değil, onları çağıran işlerde (taslak, change, task …) ayarlanır.

### İsim notu

Kullanıcıya anlatırken kısa run için `ask` dendi; kodda `ask(_:task:)` zaten izin soruları için kullanılıyor. Karışmasın diye adı `quickRun`.

### Bitti sayılır

- `run(_:step:resume:persist:tools:quick:build:)` yok; her çağıran türünü fonksiyon adıyla söylüyor.
- `SpecSession`'da `!` ile zorla açma yok.
- `BoardSessionTests`, `EndToEndTests` (`featureBuildsInMel` dahil) yeşil.

## R7 · Hatalar ait oldukları yerde

Bu adım, "davranış değişmez" kuralının tek bilinçli istisnası: hatalar ekranda başka yerde görünecek. Kullanıcı bunu kabul etti.

### Sorun

`SpecSession.lastError` tek bir metin; `SpecSession`'da 45 yer içine yazıyor. Altı yer okuyor: `BoardInbox.swift:106`, `:261`, `BoardView.swift:275` (durma şeridi, `haltText` ile birlikte), `BoardTell.swift:236`, `BuildView.swift:62` (adımların en altı), `SendTasksSheet.swift:58`. GitHub için ayrıca `pushError` var (`BuildView.swift:55`).

- Hata nereden geldiğini taşımadığı için yanlış yerde çıkıyor: task 3'ün branch ya da check script hatası Build'in en altında görünüyor. Kullanıcının yaşadığı iki bug bu türden: Start Building'in hatası hiç görünmedi, Tell Mel'in hatası adımların altında kaldı.
- Bir yerin hatası, aynı kutuyu okuyan alakasız bir yerde de durabiliyor (Send tasks → board).
- İkinci hata birincinin üstüne yazılıyor.

### Yapılacak

```swift
enum Place: Hashable { case plan, tell, task(Int), push, merge, send }
private(set) var problems: [Place: String] = [:]
```

- `lastError` ve `pushError` silinir; her yazma `problems[place] = …` olur.
- Bir iş yeniden başlarken yalnızca kendi yerini temizler (`problems[.task(3)] = nil`); başkalarına dokunmaz.
- Her view yalnızca kendi yerini okur:

| Yer | Görünür |
| --- | --- |
| `.plan` | Board'un durma şeridi ve sorular kolonu (bugünkü `BoardView` / `BoardInbox` yerleri) |
| `.tell` | Tell Mel panelinde, gönderilen isteğin altında (board ve Build) |
| `.task(n)` | Task n'in kartında. Kartta hata yeri yoksa eklenir; mevcut kart tasarımı ve `Theme` token'larıyla |
| `.push` | Bugünkü push şeridi |
| `.merge` | Merge into main / çakışma kartında |
| `.send` | Send tasks penceresinde |

- `preview(…)`'deki `lastError:` ve `pushError:` parametreleri `problems:` olur.

### Geliştirirken bak

- **Kullanıcı onayladı (2026-11-28):** hataların ekrandaki yerinin değişmesi ve task kartına hata yeri eklenmesi. Bunlar için ayrıca sorma.
- 45 yazmanın her birinin hangi yere gittiğini çıkar. Yeri açık olmayanlar (örneğin `run` içindeki "Another spec is running", "Claude Code isn't ready") işi başlatan yere gider: `.plan`, `.tell` ya da `.task(n)`.
- Task kartındaki hata yeri çizimde yok; `docs/design/v2/`'de benzer bir hata durumu varsa onu kullan, yoksa kartın mevcut tasarımı ve `Theme` token'larıyla kur (Build'deki diğer hata şeritleri gibi).
- `CHANGELOG.md` › Unreleased'a kullanıcı diliyle bir satır: hatalar artık ilgili kartta ya da panelde görünüyor.

### Bitti sayılır

- `lastError` ve `pushError` yok.
- Her hata ait olduğu kartta ya da panelde görünüyor; iki yerin hatası birbirini silmiyor.
- Debug build'de `-screen buildNoCommit`, `buildStopped`, `boardChanged` ve bir hata gösteren yeni bir preview ile bakıldı.
- `BoardSessionTests`, `EndToEndTests` yeşil.

## R8 · Task durumu yalnızca `MelSpec`'ten değişsin

### Sorun

Bir task'ın kaydı (`Spec.runs[n]`, `TaskRun`) iki yoldan değişiyor. Testli yol `MelSpec/Build.swift`'teki `Spec` metotları: `started`, `finished`, `retasked`, `based`, `reopen`, `startOver` (`BuildTests.swift`). Öteki yol `SpecSession`'ın kaydın içine doğrudan yazması; 10 yer:

| Yer | Değişiklik | Yeni metot |
| --- | --- | --- |
| `SpecSession.swift:288` | oturum id'si | `opened(_ task:, session:)` |
| `:310–311` | token ekle | `spent(_ tokens:, on task:)` |
| `:1180` | done task'lar push edildi | `pushedDone()` |
| `:1290–1291` | durdurulan task devam ediyor, soru silinir | `resumed(_ task:)` |
| `:1321` | task soru sordu | `asked(_ task:, _ question:)` |
| `:1327` | rapor geldi | `reported(_ task:, _ report:)` |
| `:1334` | task durdu | `stopped(_ task:)` |
| `:1338` (run reddedildi), `:1603` (Undo) | kayıt silinir | `reopen(_:)` ya da `forget(_:)`, aşağıya bak |

Kalan 5 kullanım (`:1100`, `:1183`, `:1184`, `:1266` …) sadece okuma; dokunulmaz.

### Yapılacak

- Tablodaki her değişiklik `Spec`'in `mutating` metodu olur, `MelSpec/Build.swift`'te mevcut metotların yanında.
- Her yeni metoda `BuildTests.swift`'te bir test: metodun etkisini kontrol eder (örneğin `stopped` durumu `.stopped` yapar ve oturum id'sini, token'ı, raporu korur).
- `SpecSession` yalnızca bu metotları çağırır.

### Geliştirirken bak

- Kayıt silinen iki yer bugün yalnızca `runs[n] = nil` yapıyor. Var olan `reopen` aynısını yapıp ek olarak `build`'i `.done`'dan `.building`'e alıyor. Bu iki yerde `build` zaten `.done` olamıyorsa `reopen`'ı kullan, yeni metot ekleme. Olabiliyorsa davranış değişmesin diye `forget` ekle.
- `token` eklemesi bir build run'ında sık gelir; metot sadece toplar, başka iş yapmaz.

### Bitti sayılır

- `Mel/` içinde `spec.runs?[…] =` ya da `spec.runs?[…]?.… =` ile yazma yok.
- Her yeni metodun `BuildTests.swift`'te testi var.
- `BuildTests`, `BoardSessionTests`, `EndToEndTests` yeşil.

## R9 · `Spec`'in build alanlarını gruplamak (beklemede)

**Yapılmayacak.** Kullanıcı plandan silinmesini değil, beklemesini istedi. İleride `Spec`'e başka bir sebeple dokunulursa yeniden konuşulur.

### Fikir

`Spec`'in (`MelSpec/Models.swift:3–48`, 28 alan) build'e ait sekiz alanını tek bir `Building` yapısında toplamak: `build`, `runs`, `taskCount`, `base`, `mergedInto`, `pullRequest`, `issues`, `projectSpec`.

### Neden beklemede

- **Maliyet:** `Spec`'in `Codable`'ı Swift'in kendiliğinden ürettiği. Alanlar iç içe yapıya taşınırsa `.mel/state.json`'ın biçimi değişir; kullanıcıların Mac'indeki eski dosyaların açılması için 28 alanın hepsini okuyan / yazan `init(from:)` ve `encode(to:)` elle yazılmalı. Bir hata, kullanıcının spec'lerinin açılmaması demek.
- **Fayda küçük:** Bu alanların boş olması çoğunlukla sürecin sırası (pull request son task'a, `mergedInto` merge'e kadar yok); gerçek bir yarım durum değil.
- **Asıl sorunu R8 çözüyor:** build alanlarını değiştiren kodun dağınıklığı.

## R10 · `SpecSession`'ı dosyalara bölmek

### Sorun

`Mel/Session/SpecSession.swift` 1.839 satır, 114 fonksiyon, 17 bölüm (`// MARK:`). Bir konuyu okumak ya da değiştirmek için dosyanın tamamında gezinmek gerekiyor; bir agent oturumu için bu, her değişiklikte dosyanın tamamını okumak demek.

### Yapılacak

Kod değişmez, yeri değişir. Sınıf ve tüm saklanan alanları `SpecSession.swift`'te kalır (Swift'te extension saklanan alan tutamaz); fonksiyonlar bölümlerine göre aynı sınıfın extension'ları olarak ayrı dosyalara taşınır:

| Dosya | İçerik (bugünkü `MARK` bölümleri) |
| --- | --- |
| `SpecSession.swift` | Alanlar, `init`, `preview`, Claude Code'u çalıştırma (R6'nın `quickRun` / `converse` / `buildRun` ve ortak döngüsü), `Work` (R5), `Place` (R7) |
| `SpecSession+Board.swift` | Intake, Board, Plan, "Edits by hand, stops, checks, ready" içindeki plan kontrolü |
| `SpecSession+Changes.swift` | Changes (Tell Mel, `rewriteUnplaced`, `removeStory`), Attachments |
| `SpecSession+Build.swift` | Build (V2-3), Run in Mel, izin soruları (`ask`, `answer`) |
| `SpecSession+GitHub.swift` | GitHub (GH-4), Merge into main, çakışma çözme |
| `SpecSession+Project.swift` | The project spec, Send tasks, Handoff and system actions |
| `SpecSession+Files.swift` | Edits and conflicts, Decisions, Disk, Prompt text |

Tablo bir başlangıç; bir fonksiyon iki dosyaya da uyuyorsa onu en çok çağıranın yanına koy.

### Erişim

Swift'te `private`, "yalnızca bu dosya" demek. `SpecSession`'da 65 `private` üye var. Başka bir dosyadaki extension'ın kullandığı üye `private`'tan çıkar (varsayılan `internal`); ama yalnızca gerçekten gereken üye. Aynı dosyada kalan ya da tek dosyadan kullanılanlar `private` kalır. Saklanan alanlar mümkün olduğunca `private(set)` kalır.

Bu, derleyicinin "view buna dokunamaz" güvencesini bazı üyeler için kaldırır; kabul edildi. Kendi durumu olan parçaları (izin soruları; pull request / merge) ayrı nesnelere çıkarmak kilidi geri getirir; bu `research/TRAYCER.md`'deki R11, bu planda yok.

### Bitti sayılır

- `Mel/Session` içinde 400 satırı geçen dosya yok.
- Davranış ve testler aynı: `BoardSessionTests`, `EndToEndTests`, `AppStateTests` yeşil.
- Commit yalnızca taşıma içeriyor (taşıma ile değişikliği aynı commit'e koyma; `git diff --color-moved` ile okunabilsin).
