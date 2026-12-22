# Звуци във FocusFlow: таблица за подмяна с истински записи

Вградените звуци се генерират от кода (`src/Core/AudioSynth.swift`), освен вече заменените в раздел 7. Тази таблица казва какво трябва да се намери, за да се заменят с истински записи. За всеки ред е дадено **име на файл** (то е идентификаторът на звука в приложението), **как трябва да звучи**, **колко е дълго** и **какво да се търси** (английски ключови думи).

## 1. Звуци за известяване: 10 файла, звучат веднъж

Свирят при край на сесия (работа, кратка и дълга почивка). Всеки е кратък запис с естествено затихване.

| Име на файл | В приложението | Как трябва да звучи | Сега | Какво да търсиш |
|---|---|---|---|---|
| `classicBell` | Classic Pomodoro Bell | един ясен удар на метална камбанка с дълго отзвучаване | 3,4 s | `desk bell`, `service bell ding`, `single bell strike` |
| `digitalAlarm` | Digital Alarm | кратки електронни сигнали (2–3 бипа), като будилник | 2,6 s | `digital alarm clock beep`, `alarm beep short` |
| `softBell` | Soft Bell | мека, тиха камбанка, без остра атака | 4,5 s | `soft bell`, `gentle chime`, `handbell soft` |
| `zenBell` | Zen Bell | камбана за медитация, дълго успокояващо отзвучаване | 8 s | `zen bell`, `temple bell`, `meditation bell` |
| `tibetanBowl` | Tibetan Bowl | тибетска пееща купа, удар и дълго пеене | 10 s | `tibetan singing bowl strike` |
| `crystalChime` | Crystal Chime | светъл стъклен звън, като кристални камбанки | 4 s | `crystal chime`, `glass chime`, `glass bell ding` |
| `woodenKnock` | Wooden Knock | късо чукане по дърво, без звънене | 1,4 s | `wood block`, `wooden knock`, `woodblock hit` |
| `marimba` (**готово**) | Marimba | кратка мелодична фраза или нота на маримба | 1,3 s | `marimba note`, `marimba short phrase` |
| `minimalBeep` | Minimal Beep | много кратък, чист сигнал като интерфейсен звук | 0,6 s | `ui notification ping`, `short beep`, `soft ping` |
| `meditationGong` | Meditation Gong | дълбок гонг със силно, много дълго отзвучаване | 12 s | `gong strike`, `deep gong`, `meditation gong` |

## 2. Тиктакане: 4 файла, на цикъл

Свири тихо през работната сесия. Всеки цикъл е 2 секунди: **един „тик“ и един „так“** (второто е малко по-ниско), като точно на 1 s и 2 s идва следващият. Може и да се доставят два отделни кратки файла (`<име>-tick`, `<име>-tock`), аз ще сглобя цикъла.

| Име на файл | В приложението | Как трябва да звучи | Какво да търсиш |
|---|---|---|---|
| `mechanicalClock` | Механичен часовник | тих стенен часовник, сух и топъл тик-так | `wall clock ticking`, `mechanical clock tick tock` |
| `kitchenTimer` | Класически кухненски таймер | навиван кухненски таймер, по-метален, с лека пружинна нотка | `kitchen timer ticking`, `wind-up egg timer tick` |
| `metronome` | Метроном | дървен метроном, равен и чист | `metronome tick`, `wooden metronome` |
| `digitalTick` | Дигитално тиктакане | електронен тик (LCD часовник), кратък и сух | `digital clock tick`, `electronic tick` |

## 3. Фонови звуци: 6 файла на цикъл (+ 3 шума)

Свирят на цикъл по време на работа (по избор и на почивките). Трябва да са **равномерни**: без внезапни силни събития (лай, гръм точно в началото, затръшване на врата, ясна реч), защото ще се повтарят.

| Име на файл | В приложението | Как трябва да звучи | Какво да търсиш |
|---|---|---|---|
| `rain` (**готово**) | Дъжд | равномерен дъжд (прозорец или навън), без гръмотевици | `rain loop`, `steady rain`, `rain on window` |
| `thunderstorm` (**готово**) | Гръмотевична буря | дъжд с далечни, меки гръмотевици, не рязки | `thunderstorm distant thunder rain` |
| `fireplace` (**готово**) | Камина | пращящ огън, спокоен | `fireplace crackling`, `wood fire crackle` |
| `forest` (**готово**) | Горски звуци | птици, лек вятър, листа, без силни единични птичи викове | `forest ambience birds`, `woodland morning ambience` |
| `ocean` (**готово**) | Морски вълни | спокойни вълни на плажа, без чайки отблизо | `ocean waves calm`, `beach waves ambience` |
| `cafe` (**готово**) | Кафене | приглушен шум на кафене, **без разбираема реч** | `cafe ambience murmur`, `coffee shop background` |

**Кафявият шум (`brownNoise`) остава генериран:** вече е настроен по референтен клип. Белият и розовият шум са премахнати.

## 4. Технически изисквания към файловете

| | Известия | Тиктакане | Фон |
|---|---|---|---|
| Формат | WAV, FLAC или M4A/MP3 (предпочитам WAV или FLAC) | същото | същото |
| Честота / битове | 44,1 или 48 kHz, 16 или 24 бита | същото | същото |
| Канали | моно или стерео | **моно** | стерео е добре |
| Дължина | както в таблицата, с естествено затихване до тишина | точно 2 s цикъл (или два отделни файла) | поне 30 s, по-дълго е по-добре (60–180 s) — няма да се усеща повторението |
| Начало и край | изрязано без тишина в началото | изрязано точно | не е нужно да е безшевно: аз го правя безшевен с кръстосано преливане |
| Сила | върхът около −3 dBFS | върхът около −6 dBFS | произволна, нормализирам |
| Шум и качество | без фонов шум, без компресионни артефакти | същото | без клипове и пукания |

## 5. Лиценз на звуковете

Приложението е публично, затова звуците трябва да могат да се **разпространяват като част от приложението**. Предпочитани:

- **CC0 / Public Domain** (без изисквания), например на freesound.org с филтър „License: Creative Commons 0“.
- **CC BY** (с отбелязване на автора): става, но тогава ще добавя списък с авторите в „За приложението“ и в README. За всеки такъв звук ми дай автор, заглавие и връзка.
- **Не стават:** лицензи с „NonCommercial“ (ограничават по-нататъшното ползване), със забрана за промяна (ще ги нормализирам и ще правя цикли) и тези „само за лична употреба“. Също библиотеки, които позволяват ползване във видео, но не и препредаване на самите файлове в разпространяван софтуер. Всеки лиценз да се прочете цялостно, не само заглавието.

За всеки файл запиши: **име, автор, източник (връзка), лиценз**. Аз ще ги вкарам в `docs/SOUNDS.md` и в „За приложението“.

## 6. Как ще бъдат вкарани

1. Файловете се слагат в `Resources/Sounds/<име>.<формат>`, а кодът ги предпочита пред генерираните (ако файлът липсва, остава синтезът).
2. Размерът на DMG-а (сега 1,6 MB) ще нарасне. Колко, зависи от файловете: фоновете като M4A са по около 1–3 MB на минута запис, така че очаквам няколко до няколко десетки MB.
3. Аз правя безшевните цикли, нормализирането на силата и превръщането в M4A; ти ми даваш само изходните файлове и информацията за лиценза.

## 7. Вкарани записи

| Звук | Файл | Източник и лиценз | Добавен |
|---|---|---|---|
| Marimba | `Resources/Sounds/marimba.m4a` | [Simple Marimba Notification Sound Effect](https://www.freesoundslibrary.com/simple-marimba-notification-sound-effect/) от Free Sounds Library, лиценз [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/); променен: изрязан, сведен до моно, с изравнена сила и в M4A | 22-12-2026 |
| Дъжд | `Resources/Sounds/rain.m4a` | [Rain & Thunder on Interior Window](https://freesound.org/people/Filmscore/sounds/827224/) от Filmscore (Freesound), [CC0 1.0](https://creativecommons.org/publicdomain/zero/1.0/). Източник: публичната HQ версия (MP3) от страницата; изравнена сила, приглушени гръмотевици, безшевен цикъл от 120 s | 22-12-2026 |
| Гръмотевична буря | `Resources/Sounds/thunderstorm.m4a` | [july 1st 2009 at 03.40, moderate distant thunderstorm with heavy rain (part 2)](https://freesound.org/people/crosbychris/sounds/83988/) от crosbychris (Freesound), лиценз [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/). Източник: публичната HQ версия (MP3), откъс 2:05–4:08; променен: моно, изравнена сила, приглушени гръмотевици, безшевен цикъл от 120 s | 22-12-2026 |
| Камина | `Resources/Sounds/fireplace.m4a` | [The Fireplace 3](https://freesound.org/people/NoOneIsReal/sounds/387128/) от NoOneIsReal (Freesound), [CC0 1.0](https://creativecommons.org/publicdomain/zero/1.0/). Източник: публичната HQ версия (MP3); усилен, с ограничени пукания, безшевен цикъл от 88 s | 22-12-2026 |
| Горски звуци | `Resources/Sounds/forest.m4a` | [Fall Asleep in a Forest – Birds Singing & Gentle Nature Ambience for Deep Sleep (No music)](https://www.youtube.com/watch?v=tvf9cGKbYN8) от cozy slow life (YouTube), лиценз [Creative Commons Attribution (CC BY)](https://support.google.com/youtube/answer/2797468) (проверен на страницата на видеото). Откъс 0:25–2:28, махнат нисък тътен; променен: моно, изравнена сила, безшевен цикъл от 120 s | 22-12-2026 |
| Морски вълни | `Resources/Sounds/ocean.m4a` | [Relaxing Sea Ocean Waves Sounds \| Tropical Beach Relaxation - NO MUSIC](https://www.youtube.com/watch?v=8znJEbvsEYM) от YUGEN LK (YouTube), лиценз [Creative Commons Attribution (CC BY)](https://support.google.com/youtube/answer/2797468) (проверен на страницата на видеото). Откъс 0:05–2:08; променен: моно, изравнена сила, безшевен цикъл от 120 s | 22-12-2026 |
| Кафене | `Resources/Sounds/cafe.m4a` | [Cafe Ambience for Focus and Study \| Background Noise, White Noise](https://www.youtube.com/watch?v=RhaLJvadovc) от Winter Whale (YouTube), лиценз [Creative Commons Attribution (CC BY)](https://support.google.com/youtube/answer/2797468) (проверен на страницата на видеото). Откъс 3:20–5:23; променен: моно, изравнена сила, безшевен цикъл от 120 s | 22-12-2026 |
